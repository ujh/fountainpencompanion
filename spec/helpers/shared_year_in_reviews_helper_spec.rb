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
