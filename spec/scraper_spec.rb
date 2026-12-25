# frozen_string_literal: true

RSpec.describe Scraper do
  let(:fixture) { File.read(File.join(__dir__, "fixtures", "advertised.html")) }
  let(:saved) { [] }
  let(:requested) { [] }

  before do
    allow(ScraperWiki).to receive(:save_sqlite) { |_keys, record| saved << record }
  end

  # Runs the scraper with every request answered by html, and returns its output
  def run_with(html)
    allow_any_instance_of(Mechanize).to receive(:get) do |agent, url|
      requested << url
      Mechanize::Page.new(URI(url), { "content-type" => "text/html" }, html, 200, agent)
    end
    output = StringIO.new
    $stdout = output
    described_class.run
    output.string
  ensure
    $stdout = STDOUT
  end

  # The fixture with only the given applications, each repeated
  def page_with(applications)
    doc = Nokogiri::HTML(fixture)
    content = doc.at("div.cp-placeholder")
    # Each application is its heading and the elements up to the next heading
    originals = content.xpath("./h2").map do |heading|
      nodes = [heading]
      nodes << nodes.last.next_element while nodes.last.next_element && nodes.last.next_element.name != "h2"
      nodes
    end
    originals.flatten.each(&:remove)
    applications.each do |index, times|
      times.times { originals[index].each { |node| content.add_child(node.dup) } }
    end
    doc.to_html
  end

  def record(reference)
    saved.find { |r| r["council_reference"] == reference }
  end

  describe "a complete application" do
    it "is saved with a clean address, the variations sought and its plans" do
      run_with(fixture)
      expect(requested).to eq([Scraper::LIST_URL])
      expect(record("DA 9001")).to eq(
        "council_reference" => "DA 9001",
        "address" => "1 Example Street, Cottesloe WA",
        "description" => "Proposed additions and alterations: living, bed & deck - " \
                         "lot boundary setback (south); visual privacy (north)",
        "info_url" => "https://www.cottesloe.wa.gov.au/Profiles/cottesloe/Assets/ClientData/" \
                      "PLN_9001_-_1_Example_Street_-_Development_Approval_-_Plans_for_website_PDF.pdf",
        "date_scraped" => Date.today.to_s,
        "on_notice_to" => "2026-12-24"
      )
    end

    it "keeps a unit number, and uses just the heading's proposal when no variations are listed" do
      run_with(fixture)
      expect(record("DA 9002")).to include(
        "address" => "12/3 Sample Way, Cottesloe WA",
        "description" => "Proposed short term rental accommodation",
        "on_notice_to" => "2027-01-13"
      )
    end
  end

  describe "an application missing something PlanningAlerts can do without" do
    it "links to the list page when there is no plans link" do
      run_with(fixture)
      expect(record("DA 9003")["info_url"]).to eq(Scraper::LIST_URL)
    end

    it "leaves out on_notice_to with a warning when the closing date can't be read" do
      output = run_with(fixture)
      expect(record("DA 9004")).not_to have_key("on_notice_to")
      expect(output).to include('Warning: DA 9004 has an unreadable closing date "the end of January"')
    end
  end

  describe "an application with no reference or address" do
    it "is skipped and reported, and counted in the total" do
      output = run_with(fixture)
      expect(saved.map { |r| r["council_reference"] }).to eq(["DA 9001", "DA 9002", "DA 9003", "DA 9004"])
      expect(output).to include('Skipping bad application (5): no reference for "Lot: 5|DP: 9999 (#9) Fictional')
      expect(output).to include('Skipping bad application (6): no address in heading "Proposed outbuilding"')
      expect(output).to include("Finished advertised applications - processed 6 records")
      expect(output).to include("Finished - saved 4 records, skipped 2 bad applications")
    end

    it "is allowed up to 10 + 20% of the saved records" do
      expect { run_with(page_with([[0, 1], [5, 10]])) }.not_to raise_error
    end

    it "stops the run once there are more than 10 + 20% of the saved records" do
      expect { run_with(page_with([[0, 5], [5, 12]])) }
        .to raise_error(RuntimeError, "Too many bad applications: skipped 12, saved 5")
    end
  end

  describe "checks on the page" do
    it "stops when the page content isn't found" do
      html = fixture.sub("cp-placeholder", "something-else")
      expect { run_with(html) }.to raise_error(RuntimeError, /No page content \(div.cp-placeholder\) found/)
    end

    it "finishes normally when no applications are advertised" do
      output = run_with(page_with([]))
      expect(saved).to be_empty
      expect(output).to include("No applications advertised")
      expect(output).to include("Finished - saved 0 records")
    end
  end

  describe "MORPH_DEBUG" do
    around do |example|
      ENV["MORPH_DEBUG"] = "1"
      example.run
    ensure
      ENV.delete("MORPH_DEBUG")
    end

    it "prints each record as it is saved" do
      expect(run_with(fixture)).to include('RECORD: {"council_reference"=>"DA 9001"')
    end
  end

  describe "the Australian proxy" do
    around do |example|
      ENV["MORPH_AUSTRALIAN_PROXY"] = "http://morph:example@proxy.example.org:8888"
      example.run
    ensure
      ENV.delete("MORPH_AUSTRALIAN_PROXY")
    end

    it "is used when MORPH_AUSTRALIAN_PROXY is set" do
      proxies = []
      allow_any_instance_of(Mechanize::HTTP::Agent).to receive(:set_proxy) { |_agent, proxy| proxies << proxy }
      expect(run_with(fixture)).to include("Using Australian proxy...")
      # Mechanize.new calls set_proxy(nil) itself, so the scraper's call is the last
      expect(proxies.last).to eq("http://morph:example@proxy.example.org:8888")
    end
  end
end
