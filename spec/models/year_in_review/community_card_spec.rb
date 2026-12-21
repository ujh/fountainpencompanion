require "rails_helper"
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

  it "shows the year, the headline numbers, what was added, the leading colour family and the most added ink, biggest climber and best newcomer" do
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
      "120,147 inks added",
      "31,869 pens added",
      "Blue, 25.6% of fills",
      "Most added Grape Ink",
      "Biggest climber Teal Ink",
      "Best newcomer Iced Coffee Ink",
      "fpc.ink"
    )
    expect(document.xpath("//*[local-name()='circle']").map { _1["fill"] }).to eq(
      %w[#9a1c76 #1f5f6b #957e73]
    )
  end

  it "shows the capybara like the share images, embedded so the PNG needs no other file" do
    capybara = svg.at_xpath("//*[local-name()='image'][@class='capybara']")

    expect(capybara["href"]).to eq(ApplicationController.helpers.year_in_review_svg_capybara)
    expect(capybara["href"]).to start_with("data:image/png;base64,")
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
    community["most_added_inks"][0]["name"] = "<Grape> & \"Ink\" 'x'\u0001\uFFFE"

    raw = described_class.new(cohort.tap { _1.update!(community:) }).svg

    expect(raw).to include("&lt;Grape&gt; &amp;")
    expect(text(Nokogiri.XML(raw, &:strict))).to include("<Grape> & \"Ink\" 'x'")
  end

  it "draws only six-digit hex colours and known colour families" do
    community = community_data
    community["most_added_inks"][0]["hex"] = "red\"/><script>alert(1)</script>"
    community["colours"]["families"] = [
      { "family" => "mauve\"<x>", "share" => 0.5 },
      { "family" => "blue", "share" => 0.3 }
    ]

    document = svg(cohort.tap { _1.update!(community:) })

    expect(document.xpath("//*[local-name()='circle']").map { _1["fill"] }).to eq(
      %w[#1f5f6b #957e73]
    )
    expect(document.xpath("//*[local-name()='script']")).to be_empty
    expect(fills(document)).to all(match(/\A#\h{6}\z/))
    expect(text(document)).to include("Most added Grape Ink", "Blue, 30% of fills")
    expect(text(document)).not_to include("mauve")
  end

  it "shows a long ink name in full, smaller and over more lines" do
    name = ("Very Long Ink Name " * 5).strip
    community = community_data
    community["most_added_inks"][0]["name"] = name

    document = svg(cohort.tap { _1.update!(community:) })

    lines =
      document.xpath(
        "//*[local-name()='text'][starts-with(., 'Very') or starts-with(., 'Long') or starts-with(., 'Ink') or starts-with(., 'Name')]"
      )
    expect(lines.map(&:text).join(" ")).to eq(name)
    expect(lines.map { _1["font-size"].to_i }.uniq.first).to be < 24
  end

  it "skips a biggest climber that is the most added ink, and leaves out a column it has nothing for" do
    community = community_data
    community["rising_inks"] = community["rising_inks"].first(1)
    community.delete("breakout_inks")

    document = svg(cohort.tap { _1.update!(community:) })

    expect(text(document)).to include("Most added Grape Ink")
    expect(text(document)).not_to include("Biggest climber", "Best newcomer")
  end

  it "shows the next most added ink when the most added one is the best newcomer" do
    community = community_data
    community["most_added_inks"] = community["most_added_inks"].reverse

    document = svg(cohort.tap { _1.update!(community:) })

    expect(text(document)).to include(
      "Most added Grape Ink",
      "Biggest climber Teal Ink",
      "Best newcomer Iced Coffee Ink"
    )
  end

  it "names a best newcomer release line without a swatch" do
    community = community_data
    community["breakout_inks"] = community["breakout_inks"].reverse

    document = svg(cohort.tap { _1.update!(community:) })

    expect(text(document)).to include("Best newcomer Advent Line 2025")
    expect(document.xpath("//*[local-name()='circle']").map { _1["fill"] }).to eq(
      %w[#9a1c76 #1f5f6b]
    )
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
