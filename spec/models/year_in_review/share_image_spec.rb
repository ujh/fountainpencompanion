require "rails_helper"

describe YearInReview::ShareImage do
  include YearInReviewRecapData

  let(:user) { create(:user, name: "Ink Fan") }
  let(:recap) do
    create(
      :year_in_review,
      user:,
      share_token: "Tok3n",
      share_options: {
        "pen" => true,
        "name" => true
      },
      share_data: {
        "sections" => {
          "your_year" => [recap_card("fills", "fills" => 45, "inks" => 6)]
        }
      }
    )
  end
  let(:share) { YearInReview::ShareCard.new(recap) }
  let(:avatar) { "data:image/png;base64,#{Base64.strict_encode64(SpacesHelpers::PNG_SIGNATURE)}" }

  def svg(size, avatar: nil)
    Nokogiri.XML(described_class.new(share, size:, avatar:).svg, &:strict)
  end

  it "renders the share card's template of each size" do
    expect(%w[width height].map { svg("landscape").root[_1] }).to eq(%w[1200 630])
    expect(%w[width height].map { svg("story").root[_1] }).to eq(%w[1080 1920])
    expect(svg("story").xpath("//text()").map(&:text).join(" ")).to include("by Ink Fan", "45")
  end

  %w[landscape story].each do |size|
    it "puts the avatar in a circle next to the name (#{size})" do
      image = svg(size, avatar:).at_css("image.avatar")

      expect(image["href"]).to eq(avatar)
      clip = svg(size, avatar:).at_css("clipPath##{image["clip-path"][/#(\w+)/, 1]} circle")
      expect(clip["r"].to_i * 2).to eq(image["width"].to_i)
      name = svg(size, avatar:).css("text").find { _1.text.start_with?("by ") }
      expect(name["x"].to_i).to be > image["x"].to_i + image["width"].to_i
    end

    it "leaves the avatar out without the name (#{size})" do
      recap.update!(share_options: { "pen" => true, "name" => false })

      expect(svg(size, avatar:).at_css("image.avatar")).to be_nil
    end
  end

  %w[landscape story].each do |size|
    it "shows the capybara, embedded so the PNG needs no other file (#{size})" do
      capybara = svg(size).at_css("image.capybara")

      expect(capybara["href"]).to eq(
        "data:image/png;base64,#{Base64.strict_encode64(Rails.public_path.join("images/capybara/capybara_square,w_200.png").binread)}"
      )
    end
  end

  describe "a crowded story" do
    def story_with(sections)
      recap.update!(share_data: { "sections" => sections })
      texts = svg("story").css("text")
      stats =
        texts.select do |node|
          ["days with ink", "fills", "different inks", "writing days"].include?(node.text)
        end
      ink = texts.find { |node| node.text == "Most-filled ink" }
      [stats.map(&:text), stats.map { _1["y"].to_i }.max, ink["y"].to_i]
    end

    let(:your_year) do
      [
        recap_card("days_with_ink", "days" => 200),
        recap_card("fills", "fills" => 45, "inks" => 6),
        recap_card("writing_days", "days" => 150),
        recap_card(
          "favourites",
          "ink" => recap_ink("Grape Ink", "collected_ink_id" => create(:collected_ink, user:).id)
        )
      ]
    end

    it "shows all four numbers when there is room" do
      labels, = story_with("your_year" => your_year)

      expect(labels).to eq(["days with ink", "fills", "different inks", "writing days"])
    end

    it "leaves out the numbers that would run into the ink below them" do
      labels, lowest, ink =
        story_with(
          "your_year" => your_year,
          "contributions" =>
            %w[reviews catalogue first_on_fpc loves_and_reports contributor].map do |type|
              recap_card(
                type,
                "added" => 1,
                "items" => 1,
                "inks" => 1,
                "loves_given" => 1,
                "members" => 1
              )
            end,
          "rankings" =>
            %w[fills distinct_inks_filled usage_days].map do |metric|
              recap_card("ranking", "metric" => metric, "bucket" => 10)
            end
        )

      expect(labels).to eq(["days with ink", "fills", "different inks"])
      expect(lowest).to be < ink - 40
    end
  end

  it "names the file by year, token, size, a digest of what it shows and the run that stores it" do
    image = described_class.new(share, size: "story")

    expect(image.key("r1")).to eq(
      "year-in-review/#{recap.year}/share/Tok3n-story-#{Digest::SHA256.hexdigest(image.svg).first(16)}-r1.png"
    )
    expect(described_class.new(share, size: "story", avatar:).digest).not_to eq(image.digest)
  end

  it "digests the image without the avatar as its preview, which the pages compare" do
    without = described_class.new(share, size: "landscape")
    with = described_class.new(share, size: "landscape", avatar:)

    expect(with.preview_digest).to eq(without.digest)
    expect(without.preview_digest).to eq(without.digest)
  end

  %w[landscape story].each do |size|
    it "wraps a long pen name onto a second line instead of cutting it (#{size})" do
      recap.update!(
        share_data:
          recap.share_data.merge(
            "favourite_pen" =>
              recap_pen("Leonardo Officina Italiana x Figboot on Pens Momento Zero"),
            "sections" =>
              recap.share_data["sections"].merge(
                "your_year" => [
                  recap_card("fills", "fills" => 45, "inks" => 6),
                  recap_card("favourites", "ink" => recap_ink("J. Herbin Bleu Pervenche"))
                ]
              )
          )
      )
      texts = svg(size).css("text").map(&:text)

      expect(texts.join(" ")).to include(
        "Leonardo Officina Italiana x Figboot on Pens Momento Zero"
      )
      expect(texts.join(" ")).not_to include("...")
    end

    it "shows how long the member has been on FPC, under the name or in its place (#{size})" do
      intro = recap_card("intro", "member_since" => 2017, "member_year" => 9, "new_member" => false)
      recap.update!(share_data: { "sections" => { "your_year" => [intro] } })
      named = svg(size).at_css("text.tenure")

      recap.update!(share_options: { "pen" => true, "name" => false })
      unnamed = svg(size).at_css("text.tenure")

      expect([named.text, unnamed.text]).to all(eq("Member since 2017 · 9th year on FPC"))
      expect(named["y"].to_i).to be > unnamed["y"].to_i
    end

    it "shows the inks and pens added beside the rankings, not among the numbers (#{size})" do
      recap.update!(
        share_data: {
          "sections" => {
            "your_year" => [recap_card("fills", "fills" => 45, "inks" => 6)],
            "collection" => [recap_card("added", "inks" => 12, "pens" => 3)]
          }
        }
      )
      texts = svg(size).css("text").map(&:text)

      expect(texts).to include("12 inks added", "3 pens added")
      expect(texts).not_to include("inks added")
    end

    it "shows a badge for each kind of contribution, without its numbers (#{size})" do
      recap.update!(
        share_data: {
          "sections" => {
            "contributions" => [
              recap_card("reviews", "added" => 987, "inks" => 654),
              recap_card("catalogue", "items" => 321),
              recap_card("contributor", "members" => 1111)
            ]
          }
        }
      )
      badges = svg(size).css("rect + text").map(&:text)

      expect(badges).to eq(["Reviewer", "Catalogue editor", "Community builder"])
      expect(svg(size).css("path.crown").size).to eq(3)
    end
  end

  it "renders a PNG of the image's size" do
    require "vips"
    png = described_class.new(share, size: "landscape", avatar:).png

    expect(png).to start_with(SpacesHelpers::PNG_SIGNATURE)
    expect(Vips::Image.new_from_buffer(png, "").size).to eq([1200, 630])
  end

  it "knows the sizes and the download file names" do
    expect(described_class.size_for("story")).to eq("story")
    expect(described_class.size_for("landscape")).to eq("landscape")
    expect(described_class.size_for("huge")).to eq("landscape")
    expect(described_class.size_for(nil)).to eq("landscape")
    expect(described_class.filename(2026, "landscape")).to eq("fpc-2026.png")
    expect(described_class.filename(2026, "story")).to eq("fpc-2026-story.png")
  end
end
