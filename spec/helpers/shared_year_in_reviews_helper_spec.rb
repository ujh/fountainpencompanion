require "rails_helper"

describe SharedYearInReviewsHelper do
  include YearInReviewRecapData

  def share_with(sections)
    recap = build(:year_in_review, share_data: { "sections" => sections })
    YearInReview::ShareCard.new(recap)
  end

  describe "#year_in_review_share_headline" do
    it "picks the first numbers the share card holds, worded for the count" do
      share =
        share_with(
          "your_year" => [
            recap_card("days_with_ink", "days" => 1),
            recap_card("fills", "fills" => 1234, "inks" => 2)
          ]
        )

      expect(helper.year_in_review_share_headline(share)).to eq(
        [["1", "day with ink"], %w[1,234 fills], ["2", "different inks"]]
      )
      expect(helper.year_in_review_share_headline(share, limit: 1)).to eq([["1", "day with ink"]])
    end

    it "is empty without numbers" do
      share = share_with("your_year" => [recap_card("intro", "member_since" => 2017)])

      expect(helper.year_in_review_share_headline(share)).to eq([])
      expect(helper.year_in_review_share_description(share)).to eq(
        "A #{share.year} in ink on Fountain Pen Companion."
      )
    end
  end

  describe "#year_in_review_share_rankings" do
    it "words the rankings and skips unknown metrics" do
      share =
        share_with(
          "rankings" => [
            recap_card("ranking", "metric" => "usage_days", "bucket" => 1),
            recap_card("ranking", "metric" => "mystery", "bucket" => 5)
          ]
        )

      expect(helper.year_in_review_share_rankings(share)).to eq(["Top 1% for writing days"])
    end
  end

  describe "#year_in_review_svg_text" do
    it "removes characters XML does not allow, squishes and truncates" do
      expect(helper.year_in_review_svg_text("A\u0001 \u0008B\n\tC\uFFFE", 10)).to eq("A B C")
      expect(helper.year_in_review_svg_text("x" * 30, 10)).to eq("xxxxxxx...")
      expect(helper.year_in_review_svg_text(nil, 10)).to eq("")
    end
  end

  describe "#year_in_review_svg_fit" do
    def fit(text, width: 340, max_font: 24)
      helper.year_in_review_svg_fit(text, width:, top: 452, bottom: 528, max_font:)
    end

    def words(fit) = fit[:lines].map { _1[:text] }

    it "keeps a short name on one line at the largest size" do
      expect(fit("Pilot Kon-peki")).to eq(
        font_size: 24,
        lines: [{ text: "Pilot Kon-peki", y: 471 }]
      )
    end

    it "wraps at spaces, keeping words whole while they fit" do
      result = fit("Pilot Iroshizuku Yama-Budo")

      expect(result[:font_size]).to eq(24)
      expect(words(result)).to eq(["Pilot Iroshizuku", "Yama-Budo"])
    end

    it "shrinks the name until all of it fits the box, without dropping any of it" do
      name =
        "Kyoto TAG x Asanel KIOKU NO IRO (Color of memory) MINI INK BOTTLE SET 2020 002 / " \
          "Grass that can't go anywhere"
      result = fit(name)

      expect(result[:font_size]).to be < 24
      expect(words(result).join(" ")).to eq(name)
      expect(result[:lines].last[:y] + (result[:font_size] * 0.25)).to be <= 528
    end

    it "breaks inside a word at its capitals when that keeps the name larger" do
      name = "Esterbrook TheCoffeeMonsterzCo Limited Edition Forgotten Iced Coffee"
      result = fit(name)

      expect(words(result)).to eq(
        ["Esterbrook TheCoffee", "MonsterzCo Limited Edition", "Forgotten Iced Coffee"]
      )
      expect(result[:font_size]).to be >
        fit(name.sub("TheCoffeeMonsterzCo", "Thecoffeemonsterzco"))[:font_size]
    end

    it "breaks a word wider than the box after hyphens, then between letters" do
      expect(words(fit("Aaaaaaaa-Bbbbbbbb", width: 120, max_font: 12))).to eq(
        %w[Aaaaaaaa- Bbbbbbbb]
      )
      expect(words(fit("Supercalifragilistic", width: 60, max_font: 12))).to eq(
        %w[Supercal ifragili stic]
      )
    end

    it "counts wide characters as wide" do
      expect(helper.year_in_review_svg_ems("呉須")).to eq(2.0)
      expect(helper.year_in_review_svg_ems("ab")).to eq(1.2)
    end

    it "cuts only what does not fit at the smallest size" do
      result = fit("Ink " * 200)

      expect(result[:font_size]).to eq(12)
      expect(result[:lines].last[:text]).to end_with("...")
      expect(result[:lines].last[:y] + 3).to be <= 528
    end

    it "removes characters XML does not allow and draws nothing for no name" do
      expect(words(fit("A\u0001 name"))).to eq(["A name"])
      expect(fit(nil)).to eq(font_size: 24, lines: [])
    end
  end

  describe "#year_in_review_share_tenure" do
    def tenure(values)
      helper.year_in_review_share_tenure(share_with("your_year" => [recap_card("intro", values)]))
    end

    it "says since when and in which year on FPC the member is" do
      expect(tenure("member_since" => 2017, "member_year" => 9, "new_member" => false)).to eq(
        "Member since 2017 · 9th year on FPC"
      )
      expect(tenure("member_since" => 2025, "member_year" => 1, "new_member" => true)).to eq(
        "First year on FPC"
      )
    end

    it "says nothing without a usable intro" do
      expect(helper.year_in_review_share_tenure(share_with({}))).to be_nil
      expect(tenure("member_since" => "x", "member_year" => 9)).to be_nil
    end
  end

  describe "#year_in_review_share_added" do
    it "counts the inks and pens the member added, leaving out zeros" do
      expect(
        helper.year_in_review_share_added(
          share_with("collection" => [recap_card("added", "inks" => 1, "pens" => 20)])
        )
      ).to eq(["1 ink added", "20 pens added"])
      expect(
        helper.year_in_review_share_added(
          share_with("collection" => [recap_card("added", "inks" => 3, "pens" => 0)])
        )
      ).to eq(["3 inks added"])
      expect(helper.year_in_review_share_added(share_with({}))).to eq([])
    end

    it "can be left out of the headline numbers, as the images show it beside them" do
      share =
        share_with(
          "your_year" => [recap_card("fills", "fills" => 4)],
          "collection" => [recap_card("added", "inks" => 3)]
        )

      expect(helper.year_in_review_share_headline(share)).to eq([%w[4 fills], ["3", "inks added"]])
      expect(helper.year_in_review_share_headline(share, without: %w[added])).to eq([%w[4 fills]])
    end
  end

  describe "#year_in_review_share_badges" do
    it "names the kinds of contribution the share card holds, in a fixed order" do
      share =
        share_with(
          "contributions" => [
            recap_card("contributor", "members" => 12),
            recap_card("loves_and_reports", "loves_given" => 3),
            recap_card("reviews", "added" => 2)
          ]
        )

      expect(helper.year_in_review_share_badges(share)).to eq(
        ["Reviewer", "Helping hand", "Community builder"]
      )
    end
  end

  describe "#year_in_review_svg_badges" do
    it "lays the badges out in rows of the given width and leaves out what does not fit" do
      badges =
        helper.year_in_review_svg_badges(
          %w[aaaa bbbb cccc],
          x: 10,
          y: 100,
          width: 200,
          font_size: 20,
          rows: 1
        )

      expect(badges).to eq(
        [
          { label: "aaaa", x: 10, y: 100, width: 87, height: 40 },
          { label: "bbbb", x: 117, y: 100, width: 87, height: 40 }
        ]
      )
      expect(
        helper
          .year_in_review_svg_badges(
            %w[aaaa bbbb cccc],
            x: 10,
            y: 100,
            width: 200,
            font_size: 20,
            rows: 2
          )
          .map { _1.values_at(:label, :x, :y) }
      ).to eq([["aaaa", 10, 100], ["bbbb", 117, 100], ["cccc", 10, 160]])
    end
  end

  describe "#year_in_review_svg_capybara" do
    it "reads the capybara once per process, not once per image" do
      uri = helper.year_in_review_svg_capybara
      allow(SharedYearInReviewsHelper::YEAR_IN_REVIEW_CAPYBARA).to receive(
        :binread
      ).and_call_original

      expect(helper.year_in_review_svg_capybara).to equal(uri)
      expect(SharedYearInReviewsHelper::YEAR_IN_REVIEW_CAPYBARA).not_to have_received(:binread)
    end
  end

  describe "#year_in_review_svg_hex" do
    it "accepts six digit hex colours only" do
      expect(helper.year_in_review_svg_hex("#a1B2c3")).to eq("#a1B2c3")
      expect(helper.year_in_review_svg_hex("#abc")).to be_nil
      expect(helper.year_in_review_svg_hex("#a1b2c3\" onload=\"x")).to be_nil
      expect(helper.year_in_review_svg_hex(nil)).to be_nil
    end
  end

  describe "#year_in_review_share_swatches" do
    it "samples the swatches evenly down to the limit" do
      swatches = (0..9).map { |n| { "hex" => format("#%06x", n), "collected_ink_id" => n } }
      share = share_with("collection" => [recap_card("palette", "swatches" => swatches)])
      allow(share).to receive(:card).with("palette").and_return("swatches" => swatches)

      expect(helper.year_in_review_share_swatches(share, 5)).to eq(
        %w[#000000 #000002 #000004 #000006 #000008]
      )
      expect(helper.year_in_review_share_swatches(share, 20).size).to eq(10)
    end
  end

  describe "#year_in_review_share_images" do
    it "links each size to the app's PNG download and names the file" do
      recap = build(:year_in_review, year: 2026, share_token: "Tok3n")

      expect(helper.year_in_review_share_images(recap)).to eq(
        [
          { label: "image", src: "/y/Tok3n.png", filename: "fpc-2026.png" },
          { label: "story image", src: "/y/Tok3n.png?size=story", filename: "fpc-2026-story.png" }
        ]
      )
    end
  end

  describe "#year_in_review_share_og_image_url" do
    let(:recap) { build(:year_in_review, share_token: "Tok3n") }

    before { helper.extend(YearInReviewCommunitiesHelper) }

    it "is the stored landscape image of the current link" do
      recap.share_images = {
        "landscape" => {
          "key" => "year-in-review/2026/share/Tok3n-landscape-0123456789abcdef.png",
          "url" => "https://cdn.example.com/Tok3n-landscape.png"
        }
      }

      expect(helper.year_in_review_share_og_image_url(recap)).to eq(
        "https://cdn.example.com/Tok3n-landscape.png"
      )
    end

    it "is the generic image without one" do
      expect(helper.year_in_review_share_og_image_url(recap)).to eq(
        "http://test.host/images/year_in_review/community.png"
      )
    end
  end
end
