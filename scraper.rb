#!/usr/bin/env ruby
# frozen_string_literal: true

require "bundler/setup"
Bundler.require

require "scraperwiki"
require "mechanize"
require "date"

# Scrapes development applications for the Town of Cottesloe.
#
# The council lists the applications open for public comment on one page.
# There's no element around each application: each starts with an h2 heading
# ("Lot: 46 |DP: 3332 (#224) Broome Street, Cottesloe - proposed patio"),
# followed by loose elements up to the next h2. These hold a list of the
# variations sought, a link to the plans and a "Have your say" paragraph with
# the reference and closing date ("quoting ref: DA 285 on or before
# 24 December 2026.").
#
# See https://github.com/planningalerts-scrapers/issues/issues/1284
class Scraper
  LIST_URL = "https://www.cottesloe.wa.gov.au/develop-build/planning/planning/advertised-development-applications.aspx"

  # An application missing something PlanningAlerts needs is skipped with a
  # warning, but the run stops once there are more than 10 + 20% of good ones
  class BadApplication < StandardError; end

  def self.run
    new.run
  end

  def initialize
    @agent = Mechanize.new
    if ENV["MORPH_AUSTRALIAN_PROXY"]
      # On morph.io set the environment variable MORPH_AUSTRALIAN_PROXY to
      # http://morph:password@au.proxy.oaf.org.au:8888 replacing password with
      # the real password.
      puts "Using Australian proxy..."
      @agent.agent.set_proxy(ENV["MORPH_AUSTRALIAN_PROXY"])
    end
    @debug = !ENV["MORPH_DEBUG"].to_s.empty?
    @saved = 0
    @skipped = 0
  end

  def run
    puts "Running ruby #{RUBY_VERSION}"
    puts "", "Scraping advertised development applications..."
    page = @agent.get(LIST_URL)
    content = page.at("div.cp-placeholder")
    raise "No page content (div.cp-placeholder) found at #{LIST_URL}" unless content

    # The h2 introducing the list is inside div.info-box, so isn't included
    headings = content.xpath("./h2")
    puts "No applications advertised" if headings.empty?
    headings.each_with_index { |heading, index| save_application(heading, page.uri, index + 1) }
    puts "Finished advertised applications - processed #{headings.size} records"

    # Doesn't check which records are new, so reports them all as saved
    puts "", "Finished - saved #{@saved} records#{", skipped #{@skipped} bad applications" if @skipped.positive?}"
  end

  private

  def save_application(heading, page_uri, position)
    save(parse_application(heading, section(heading), page_uri))
  rescue BadApplication => e
    @skipped += 1
    puts "Skipping bad application (#{position}): #{e.message}"
    return if @skipped <= 10 + (@saved / 5.0)

    raise "Too many bad applications: skipped #{@skipped}, saved #{@saved}"
  end

  # The elements after the heading, up to the next application's heading
  def section(heading)
    nodes = []
    node = heading.next_element
    while node && node.name != "h2"
      nodes << node
      node = node.next_element
    end
    nodes
  end

  # Raises BadApplication when the reference or address is missing, as
  # PlanningAlerts can't use the record without them
  def parse_application(heading, nodes, page_uri)
    title = clean_text(heading.text)
    # "Lot: 46 |DP: 3332 (#224) Broome Street, Cottesloe - proposed patio"
    match = title.match(/\(#?([^)]+)\)\s*(.+?) - (.+)\z/)
    raise BadApplication, "no address in heading #{title.inspect}" unless match

    text = clean_text(nodes.map(&:text).join(" "))
    reference = text[/quoting ref: (.+?) on or before/, 1]
    raise BadApplication, "no reference for #{title.inspect}" unless reference

    {
      "council_reference" => reference,
      "address" => "#{match[1]} #{match[2]} WA",
      "description" => description(match[3], nodes),
      "info_url" => info_url(nodes, page_uri),
      "date_scraped" => Date.today.to_s,
      "on_notice_to" => parse_closing(reference, text[/on or before ([^.]+)/, 1]),
    }.compact
  end

  # The proposal from the heading, followed by the variations sought when
  # they're listed, for example "Proposed patio - lot boundary setback (south)"
  def description(proposal, nodes)
    variations = nodes.select { |node| node.name == "ul" }
                      .flat_map { |ul| ul.search("li").map { |li| clean_text(li.text) } }
    proposal = proposal.sub(/\A[a-z]/, &:upcase)
    variations.empty? ? proposal : "#{proposal} - #{variations.join('; ')}"
  end

  # The application's plans, or the list page when there's no link to them
  def info_url(nodes, page_uri)
    link = nodes.map { |node| node.at("a[href$='.pdf']") }.compact.first
    link ? URI.join(page_uri, link["href"]).to_s : LIST_URL
  end

  # Leaves on_notice_to out, with a warning, when the closing date can't be read
  def parse_closing(reference, closing)
    Date.strptime(closing.to_s, "%d %B %Y").to_s
  rescue Date::Error
    puts "Warning: #{reference} has an unreadable closing date #{closing.inspect}"
    nil
  end

  # Collapses whitespace, including non-breaking spaces
  def clean_text(text)
    text.to_s.gsub(/[[:space:]]+/, " ").strip
  end

  def save(record)
    puts "Storing #{record['council_reference']} - #{record['address']}"
    puts "RECORD: #{record.inspect}" if @debug
    ScraperWiki.save_sqlite(["council_reference"], record)
    @saved += 1
  end
end

# :nocov:
Scraper.run if __FILE__ == $PROGRAM_NAME
# :nocov:
