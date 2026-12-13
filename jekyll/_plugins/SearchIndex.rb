require "date"
require "digest"
require "json"
require "nokogiri"
require "open3"

module SearchIndex
  BUILDER = File.expand_path("../../scripts/build-search-index.mjs", __dir__)
  MANIFEST_VERSION = 2
  FIELD_IDS = %w[title tags authors body comment].each_with_index.to_h.freeze
  HIDDEN_STYLE = /(?:\A|;)\s*(?:display\s*:\s*none|visibility\s*:\s*(?:hidden|collapse)|opacity\s*:\s*0)
                  \s*(?:!\s*important\s*)?(?:;|\z)/ix
  VISIBLE_TEXT = /[^[:space:][:cntrl:]\p{Default_Ignorable_Code_Point}]/
  BLOCKS = %w[
    address article aside blockquote br caption dd details div dl dt fieldset figcaption
    figure footer form h1 h2 h3 h4 h5 h6 header hr li main nav ol p pre section summary
    table tbody td tfoot th thead tr ul
  ].join(", ").freeze

  module_function

  def prepare(site)
    if site.incremental?
      raise Jekyll::Errors::FatalException, "Search requires a full build. Remove --incremental."
    end

    ids = {}
    site.collections.fetch("poetry").docs.each do |poem|
      stem = poem.basename_without_ext.encode("UTF-8")
      id = "poem-#{Digest::SHA256.hexdigest(stem)[0, 16]}"
      check_unique(ids, id, poem.relative_path)
      poem.data["poem_id"] = id
    end
  end

  def check_unique(sources, key, path)
    if sources.key?(key)
      raise Jekyll::Errors::FatalException, "Duplicate #{key} in #{sources[key]} and #{path}"
    end
    sources[key] = path
  end

  def text(html)
    fragment = Nokogiri::HTML5.fragment(html.to_s)
    fragment.css("script, style, template, [hidden]").remove
    fragment.css("[style]").each { |node| node.remove if HIDDEN_STYLE.match?(node["style"]) }
    fragment.css(BLOCKS).each do |node|
      node.before(fragment.document.create_text_node(" "))
      node.after(fragment.document.create_text_node(" "))
    end
    fragment.text.gsub(/[[:space:]]+/, " ").strip
  end

  def records(site)
    groups = {
      "post" => site.posts.docs,
      "book" => site.collections.fetch("books").docs,
      "poem" => site.collections.fetch("poetry").docs,
      "page" => site.pages.select { |page| page.relative_path == "about.markdown" }
    }
    urls = {}
    groups.flat_map do |kind, docs|
      docs.filter_map do |doc|
        body = text(doc.content)
        next if kind == "book" && !VISIBLE_TEXT.match?(body)

        record = make_record(doc, kind, body)
        check_unique(urls, record["url"], doc.relative_path)
        record
      end
    end.sort_by { |record| record["url"] }
  end

  def make_record(doc, kind, body)
    data = doc.data
    title = text(data["title"])
    title = "About" if kind == "page" && title.empty?
    raise Jekyll::Errors::FatalException, "Missing title in #{doc.relative_path}" if title.empty?

    url = kind == "poem" ? "/poetry.html##{data.fetch('poem_id')}" : doc.url
    pattern = kind == "poem" ? %r{\A/poetry\.html#poem-[a-f0-9]{16}\z} : %r{\A/(?!/)[^\\?#[:space:][:cntrl:]]*\z}
    unless url.is_a?(String) && pattern.match?(url)
      raise Jekyll::Errors::FatalException, "Invalid URL #{url.inspect} in #{doc.relative_path}"
    end

    date = case kind
           when "post", "poem" then data["date"]
           when "book" then data["date_read"]
           end
    {
      "url" => url, "kind" => kind, "title" => title, "date" => calendar_date(date, doc.relative_path),
      "categories" => kind == "post" ? Array(data["index"]) : [],
      "tags" => kind == "post" ? Array(data["tags"]).map { |tag| text(tag) } : [],
      "authors" => kind == "book" ? Array(data["authors"]).map { |author| text(author) } : [],
      "body" => body, "comment" => kind == "poem" ? text(data["comment"]) : ""
    }
  end

  def calendar_date(date, path)
    return if date.nil?
    return date.to_date.iso8601 if date.is_a?(Time) || date.is_a?(Date)

    Date.iso8601(date).iso8601
  rescue Date::Error, TypeError
    raise Jekyll::Errors::FatalException, "Invalid date #{date.inspect} in #{path}"
  end

  def build(records)
    input = JSON.generate("version" => 2, "records" => records)
    Jekyll.logger.info "Search index:", "Building #{records.length} records from #{input.bytesize} bytes."
    output, error, status = Open3.capture3("node", BUILDER, stdin_data: input, binmode: true)
    unless status.success?
      raise Jekyll::Errors::FatalException, "Search builder failed (#{status}): #{error.strip}"
    end
    output = String.new(output, encoding: "UTF-8")
    raise Jekyll::Errors::FatalException, "Invalid UTF-8 from search builder" unless output.valid_encoding?

    output
  rescue SystemCallError => e
    raise Jekyll::Errors::FatalException, "Cannot run node #{BUILDER}: #{e.message}"
  end

  def valid_lengths?(lengths, count, type)
    lengths.is_a?(Array) && lengths.size == count &&
      lengths.all? { |length| length.is_a?(type) && length.finite? && length >= 0 }
  end

  def validate(output, records)
    index = JSON.parse(output)
    unless index.is_a?(Hash) && index["serializationVersion"].eql?(2) && index["index"].is_a?(Array)
      raise Jekyll::Errors::FatalException, "Expected a MiniSearch index with serializationVersion 2"
    end
    unless index["documentCount"].eql?(records.length)
      raise Jekyll::Errors::FatalException, "Search documentCount does not match #{records.length} records"
    end

    unless index["fieldIds"].eql?(FIELD_IDS)
      raise Jekyll::Errors::FatalException, "Invalid search fieldIds"
    end
    unless valid_lengths?(index["averageFieldLength"], records.empty? ? 0 : FIELD_IDS.size, Numeric)
      raise Jekyll::Errors::FatalException, "Invalid search averageFieldLength"
    end

    ids = index["documentIds"]
    stored = index["storedFields"]
    lengths = index["fieldLength"]
    unless ids.is_a?(Hash) && ids.values.all?(Integer) && ids.values.sort == records.each_index.to_a &&
           records.each_index.all? { |id| ids.key?(id.to_s) }
      raise Jekyll::Errors::FatalException, "Invalid search documentIds keys or record IDs"
    end
    unless stored.is_a?(Hash) && stored.length == ids.length
      raise Jekyll::Errors::FatalException, "Invalid search storedFields count"
    end
    unless lengths.is_a?(Hash) && lengths.length == ids.length
      raise Jekyll::Errors::FatalException, "Invalid search fieldLength count"
    end
    ids.each do |key, id|
      unless valid_lengths?(lengths[key], FIELD_IDS.size, Integer)
        raise Jekyll::Errors::FatalException, "Invalid search fieldLength for #{records[id]['url']}"
      end
      next if stored[key] == records[id]

      raise Jekyll::Errors::FatalException, "Search storedFields mismatch for #{records[id]['url']}"
    end
  rescue JSON::ParserError => e
    raise Jekyll::Errors::FatalException, "Invalid JSON from search builder: #{e.message}"
  end

  def publish(site)
    documents = records(site)
    output = build(documents)
    validate(output, documents)
    name = "search-index.#{Digest::SHA256.hexdigest(output)}.json"
    manifest = JSON.generate("version" => MANIFEST_VERSION, "documentCount" => documents.length, "index" => name)
    { name => output, "search-manifest.json" => manifest }.each do |filename, content|
      page = Jekyll::PageWithoutAFile.new(site, site.source, "", filename)
      page.data["layout"] = nil
      page.output = content
      site.pages << page
    end
  end
end

Jekyll::Hooks.register(:site, :pre_render) { |site| SearchIndex.prepare(site) }
Jekyll::Hooks.register(:site, :post_render) { |site| SearchIndex.publish(site) }
