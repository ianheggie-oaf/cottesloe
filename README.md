# Town of Cottesloe scraper

This is a scraper that runs on [Morph](https://morph.io). To get started [see the documentation](https://morph.io/documentation).

It scrapes development applications for the [Town of Cottesloe](https://www.cottesloe.wa.gov.au/) from the council's [advertised development applications](https://www.cottesloe.wa.gov.au/develop-build/planning/planning/advertised-development-applications.aspx) page and feeds [PlanningAlerts](https://www.planningalerts.org.au/).

Issues with this authority are tracked in the shared issue tracker: [planningalerts-scrapers/issues#1284](https://github.com/planningalerts-scrapers/issues/issues/1284).

## How the site is structured

- One page lists the applications open for public comment, usually a handful. The council doesn't publish a list of all applications received.
- There's no element around each application. Each starts with an `h2` heading inside `div.cp-placeholder`, such as `Lot: 46 |DP: 3332 (#224) Broome Street, Cottesloe - proposed patio`, and runs to the next `h2`. The `h2` introducing the list is inside `div.info-box`, so it isn't read as an application.
- The heading gives the address and the proposal. The scraper turns `(#224) Broome Street, Cottesloe` into `224 Broome Street, Cottesloe WA`.
- The elements after it hold a list of the variations sought (added to the description), a link to the plans (the `info_url`) and a "Have your say" paragraph with the reference and closing date (`quoting ref: DA 285 on or before 24 December 2026.`). The closing date is saved as `on_notice_to`.
- References are saved as published, such as `DA 285`, because the council asks people to quote them. They have no year.
- A page with no applications is normal. The scraper prints `No applications advertised` and carries on. PlanningAlerts flags long gaps in new applications itself.

## Running

```
bundle install
bundle exec ruby scraper.rb
```

To run the tests and style checks:

```
bundle exec rake
bundle exec rubocop scraper.rb spec Rakefile Gemfile
```

Name the files for RuboCop: `.rubocop.yml` sets its own `AllCops: Exclude`, so a plain `bundle exec rubocop` also lints gems installed under `vendor/bundle`.

The tests use a cut-down copy of the council's page in `spec/fixtures/advertised.html`, one application per case, with made-up references and addresses. They don't contact the council's site. A coverage summary is printed at the end, and the full report is written to `coverage/index.html`.

Environment variables:

- `MORPH_AUSTRALIAN_PROXY` - optional; when set (e.g. `http://morph:password@au.proxy.oaf.org.au:8888`) all requests go through the Australian proxy.
- `MORPH_DEBUG` - optional; when set, prints each record as it is saved.

Expected output is a `Storing <reference> - <address>` line for each application, a count and a final total, for example:

```
Running ruby 3.2.2

Scraping advertised development applications...
Storing DA 285 - 224 Broome Street, Cottesloe WA
Storing DA 297 - 31 Brighton Street, Cottesloe WA
...
Storing DA 299 - 113/14 McNamara Way, Cottesloe WA
Storing DA 310 - 23 Margaret Street, Cottesloe WA
Finished advertised applications - processed 5 records

Finished - saved 5 records
```

The total is usually a handful.

An application with no reference, or no address in its heading, is skipped with a `Skipping bad application` line, and the total then also says how many were skipped. Other gaps don't skip it. With no plans link it links to the list page. With an unreadable closing date, `on_notice_to` is left out and a warning is printed. The run stops with an error once more than 10 + 20% of the saved count have been skipped.

The records are saved to `data.sqlite` in the working directory.
