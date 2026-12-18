require "rails_helper"
require "open3"
require "vips"

describe YearInReview::CommunityCard do
  include YearInReviewCommunityData

  let(:cohort) { create(:year_in_review_cohort, year: 2026, community: community_data) }

  def svg(cohort = self.cohort)
    Nokogiri.XML(described_class.new(cohort).svg, &:strict)
  end

  def text(document)
    document.xpath("//text()").map(&:text).join(" ").squish
  end

  def fills(document)
    document.xpath("//*[@fill]").map { |node| node["fill"] }
  end

  it "shows the year, the headline numbers, the ink of the year and the leading colour family" do
    document = svg

    expect(document.root.name).to eq("svg")
    expect(%w[width height viewBox].map { document.root[_1] }).to eq(
      ["1200", "630", "0 0 1200 630"]
    )
    expect(text(document)).to include(
      "FPC 2026 in ink: the community's Year in Review",
      "FPC 2026 in ink",
      "2,712 members busy with ink",
      "43,908 fills",
      "5,416 different inks filled",
      "Ink of the year Grape Ink",
      "Leading colour family Blue, 25.6% of fills",
      "fpc.ink"
    )
    expect(document.at_xpath("//*[local-name()='circle']")["fill"]).to eq("#9a1c76")
  end

  it "draws the colour families as a strip as wide as their shares" do
    strip = svg.xpath("//*[local-name()='rect'][@y='0'][@height='18']")

    expect(strip.map { |rect| rect["fill"] }).to eq(%w[#1f5fbf #7d3c98 #f1c40f])
    widths = strip.map { |rect| rect["width"].to_f - 0.5 }
    expect(widths.sum).to be_within(0.05).of(1200)
    expect(widths.first / widths.last).to be_within(0.01).of(0.256 / 0.0119)
  end

  it "names no member" do
    member = create(:user, name: "Ink Fan", email: "fan@example.com")
    create(:year_in_review, cohort:, user: member)

    expect(described_class.new(cohort).svg).not_to include("Ink Fan", "fan@example.com")
  end

  it "escapes the ink name and keeps the image well-formed XML" do
    community = community_data
    community["top_inks"][0]["name"] = "<Grape> & \"Ink\" 'x'\u0001\uFFFE"

    raw = described_class.new(cohort.tap { _1.update!(community:) }).svg

    expect(raw).to include("&lt;Grape&gt; &amp;")
    expect(text(Nokogiri.XML(raw, &:strict))).to include("<Grape> & \"Ink\" 'x'")
  end

  it "draws only six-digit hex colours and known colour families" do
    community = community_data
    community["top_inks"][0]["hex"] = "red\"/><script>alert(1)</script>"
    community["colours"]["families"] = [
      { "family" => "mauve\"<x>", "share" => 0.5 },
      { "family" => "blue", "share" => 0.3 }
    ]

    document = svg(cohort.tap { _1.update!(community:) })

    expect(document.xpath("//*[local-name()='circle']")).to be_empty
    expect(document.xpath("//*[local-name()='script']")).to be_empty
    expect(fills(document)).to all(match(/\A#\h{6}\z/))
    expect(text(document)).to include("Ink of the year Grape Ink", "Blue, 30% of fills")
    expect(text(document)).not_to include("mauve")
  end

  it "truncates a long ink name" do
    community = community_data
    community["top_inks"][0]["name"] = "Very Long Ink Name " * 5

    document = svg(cohort.tap { _1.update!(community:) })

    name = document.xpath("//*[local-name()='text']").map(&:text).find { _1.start_with?("Very") }
    expect(name.length).to eq(28)
    expect(name).to end_with("...")
  end

  it "leaves out what the community did not store" do
    empty = create(:year_in_review_cohort, year: 2027, community: {})

    document = svg(empty)

    expect(text(document)).to eq(
      "FPC 2027 in ink: the community's Year in Review FOUNTAIN PEN COMPANION FPC 2027 in ink " \
        "The community's Year in Review fpc.ink"
    )
    expect(document.xpath("//*[local-name()='rect']").size).to eq(1)
  end

  describe "#png" do
    it "loads libvips only when it draws a card, so the eager-loaded web processes do not load it" do
      output, status =
        Open3.capture2e(
          "bin/rails",
          "runner",
          "Rails.application.eager_load!; puts $LOADED_FEATURES.grep(%r{/vips\\.rb\\z}).size",
          chdir: Rails.root.to_s
        )

      expect(status).to be_success, output
      expect(output.lines.last.strip).to eq("0")
    end

    it "renders the card as a 1200×630 PNG" do
      png = described_class.new(cohort).png

      expect(png.byteslice(0, 8)).to eq("\x89PNG\r\n\x1A\n".b)
      image = Vips::Image.new_from_buffer(png, "")
      expect([image.width, image.height]).to eq([1200, 630])
    end

    it "draws the text with an installed font" do
      blank =
        Vips::Image.svgload_buffer(described_class.new(cohort).svg.gsub(%r{<text.*?</text>}m, ""))
      card = Vips::Image.new_from_buffer(described_class.new(cohort).png, "")

      expect((card.colourspace(:b_w) - blank.colourspace(:b_w)).abs.max).to be > 100
    end
  end
end
