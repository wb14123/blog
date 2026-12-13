## Install the build tools

Install Ruby, [Bundler](https://bundler.io/), and [Node.js 24 LTS](https://nodejs.org/). Make sure that `node` is on your `PATH`. Jekyll 4.3.3 uses Node.js to build the search index.

Install the Ruby dependencies from the project root:

```
cd ./jekyll
bundle install
```

## Start local server

From `jekyll/`, start the local server to preview changes:

```
bundle exec jekyll serve --watch
```

The search index requires a full build. Do not use `--incremental`. Restart the server after you change a file in `jekyll/_plugins/` or `scripts/`.

## Run the search tests

These dependencies are for tests only. The site build does not require npm. If necessary, install Minitest separately.

For the browser and preview tests, install Chromium. If `chromium` is on your `PATH`, run these commands from the project root:

```sh
npm install --no-save --no-package-lock --prefix test/search playwright-core
export CHROMIUM_PATH="$(command -v chromium)"
```

Before the watch test, stop the preview server and make sure that port 4001 is free. Run these commands in order from the project root:

```
ruby test/search/data/search_index_test.rb
node --test test/search/engine/*.test.mjs test/search/ui/*.test.mjs
ruby test/search/integration/build.rb
node --test --test-concurrency=1 test/search/integration/queries.mjs test/search/integration/browser.cjs test/search/integration/preview.cjs
```

## Edit a poem

Keep the filename in `jekyll/_poetry/` when you edit a poem. Links to the poem use an ID that comes from the filename.

## Create a new blog post

This will create a file under `jekyll/_posts` and fill in basic information like date and layout. The date is set to the current date.

```
./newpost.sh <blog title>
```

## Add A Book as Read

Make sure `sbt` and Java >= 21 is installed.

Then:

```
./add-book/add-book.sh <book_goodreads_url> jekyll/_books
```

## Publish updates

```
./update.sh <commit message>
```

This command will:

* Build static site to `wb14123.github.com` folder.
* Commit changes in `wb14123.github.com`.
* Commit all the changes in both root repo and the `wb14123.github.com` repo.
* Push all changes. It will publish all changes to the blog website.
