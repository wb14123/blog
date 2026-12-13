import { readFileSync } from 'node:fs'
import MiniSearch from '../jekyll/static/js/vendor/minisearch/dist/es/index.js'
import { sharedOptions } from '../jekyll/static/js/search-config.js'

function hasFields(object, fields) {
  return object !== null && typeof object === 'object' &&
    Object.keys(object).length === fields.length && fields.every(key => Object.hasOwn(object, key))
}

function validDate(value) {
  if (value === null) return true
  if (typeof value !== 'string' || !/^\d{4}-\d\d-\d\d$/.test(value)) return false
  const date = new Date(value)
  return Number.isFinite(date.getTime()) && date.toISOString().startsWith(value)
}

function validate(record, id, urls) {
  function fail(message) {
    throw new Error(`Record ${id}: ${message}`)
  }

  if (!hasFields(record, sharedOptions.storeFields)) fail('Invalid record fields.')
  const { url, kind, title, date, categories, tags, authors, body, comment } = record
  const destination = kind === 'poem' ? /^\/poetry\.html#poem-[a-f0-9]{16}$/ : /^\/(?!\/)[^\\?\s\p{Cc}#]*$/u
  if (typeof url !== 'string' || !destination.test(url)) fail('Expected a site-relative URL.')
  if (urls.has(url)) fail(`Duplicate URL: ${url}`)
  urls.add(url)
  if (!['post', 'book', 'poem', 'page'].includes(kind)) fail('Invalid kind.')
  if (typeof title !== 'string' || !title.trim()) fail('Missing title.')
  if (!validDate(date)) fail('Invalid date.')
  for (const [field, values] of Object.entries({ categories, tags, authors })) {
    if (!Array.isArray(values) || values.some(value => typeof value !== 'string')) {
      fail(`Expected an array of strings for ${field}.`)
    }
  }
  if (typeof body !== 'string' || typeof comment !== 'string') fail('Invalid body or comment.')
  if (kind === 'book' && !body.trim()) fail('Missing book note.')
  if (kind !== 'post' && categories.length) fail('Only posts can have categories.')
  if (kind !== 'post' && tags.length) fail('Only posts can have tags.')
  if (kind !== 'book' && authors.length) fail('Only books can have authors.')
  if (kind !== 'poem' && comment) fail('Only poems can have comments.')
}

function build(input) {
  if (!hasFields(input, ['version', 'records']) || input.version !== 2 || !Array.isArray(input.records)) {
    throw new Error('Expected version 2 and a records array.')
  }
  const urls = new Set()
  const index = new MiniSearch(sharedOptions)
  input.records.forEach((record, id) => {
    validate(record, id, urls)
    index.add({ id, ...record })
  })
  return index
}

try {
  const text = new TextDecoder('utf-8', { fatal: true }).decode(readFileSync(0))
  process.stdout.write(JSON.stringify(build(JSON.parse(text))))
} catch (error) {
  console.error(`Search index: ${error.message}`)
  process.exitCode = 1
}
