@AGENTS.md

## How do I test

```
bundle config set --local path vendor/bundle
bundle install
bundle exec rake
bundle exec rubocop scraper.rb spec Rakefile Gemfile
```

The specs use `spec/fixtures/advertised.html` only, with made-up references and addresses, and never contact the council's site. This repository is public: never commit a VCR cassette or a saved copy of the live page, and never put applicant names in fixtures. Name the files for RuboCop, because `.rubocop.yml` sets its own `AllCops: Exclude` and a plain run lints `vendor/bundle`.

A live run (`bundle exec ruby scraper.rb`) reaches one domain: `www.cottesloe.wa.gov.au`. It fetches the list page only, not the plans PDFs.
