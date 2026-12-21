require "rails_helper"

describe YearInReviewCommunitiesHelper do
  let(:grape) { { "name" => "Grape Ink", "members" => 189 } }
  let(:sky) { { "name" => "Sky Ink", "members" => 184 } }

  describe "#year_in_review_top_inks" do
    it "keeps the stored order" do
      expect(helper.year_in_review_top_inks({ "top_inks" => [grape, sky] })).to eq([grape, sky])
    end

    it "drops runners-up without a name" do
      community = { "top_inks" => [grape, "broken", { "name" => "" }, sky] }

      expect(helper.year_in_review_top_inks(community)).to eq([grape, sky])
    end

    it "has no top inks when the first one is malformed, so no runner-up becomes the ink of the year" do
      expect(helper.year_in_review_top_inks({ "top_inks" => ["broken", sky] })).to eq([])
      expect(helper.year_in_review_top_inks({ "top_inks" => [{ "name" => " " }, sky] })).to eq([])
    end

    it "has no top inks when none are stored" do
      expect(helper.year_in_review_top_inks({})).to eq([])
      expect(helper.year_in_review_top_inks(nil)).to eq([])
    end
  end

  describe "#year_in_review_breakout_ink" do
    it "names the first breakout ink with its colour, or a release line without one" do
      ink = { "name" => "Iced Coffee Ink", "hex" => "#957e73", "owners" => 204 }
      line = { "release_line" => "Advent Line 2025", "hexes" => ["#186a83"], "owners" => 96 }

      expect(helper.year_in_review_breakout_ink({ "breakout_inks" => [ink, line] })).to eq(
        "name" => "Iced Coffee Ink",
        "hex" => "#957e73"
      )
      expect(helper.year_in_review_breakout_ink({ "breakout_inks" => [line, ink] })).to eq(
        "name" => "Advent Line 2025",
        "hex" => nil
      )
    end

    it "names none without a stored, named first entry" do
      expect(helper.year_in_review_breakout_ink({})).to be_nil
      expect(helper.year_in_review_breakout_ink({ "breakout_inks" => ["broken"] })).to be_nil
      expect(
        helper.year_in_review_breakout_ink({ "breakout_inks" => [{ "name" => "" }] })
      ).to be_nil
    end
  end

  describe "#year_in_review_rising_ink" do
    let(:grape_rising) { grape.merge("macro_cluster_id" => 1) }
    let(:teal) { { "name" => "Teal Ink", "macro_cluster_id" => 2 } }

    it "picks the first named climber that is not the most filled ink" do
      community = {
        "top_inks" => [grape_rising],
        "rising_inks" => [{ "name" => "" }, grape_rising, teal]
      }

      expect(helper.year_in_review_rising_inks(community)).to eq([grape_rising, teal])
      expect(helper.year_in_review_rising_ink(community)).to eq(teal)
    end

    it "picks none when no climber is left" do
      expect(helper.year_in_review_rising_ink({})).to be_nil
      expect(
        helper.year_in_review_rising_ink(
          { "top_inks" => [grape_rising], "rising_inks" => [grape_rising] }
        )
      ).to be_nil
    end
  end

  describe "#year_in_review_card_added" do
    it "counts the inks and pens added, leaving out what was not stored or is zero" do
      numbers = { "inks_added" => { "count" => 120_147 }, "pens_added" => { "count" => 1 } }

      expect(helper.year_in_review_card_added(numbers)).to eq(["120,147 inks added", "1 pen added"])
      expect(
        helper.year_in_review_card_added({ "inks_added" => { "count" => 0 }, "pens_added" => 5 })
      ).to eq([])
      expect(helper.year_in_review_card_added(nil)).to eq([])
    end
  end

  describe "#year_in_review_ink_of_the_year" do
    it "is the first stored ink" do
      expect(helper.year_in_review_ink_of_the_year({ "top_inks" => [grape, sky] })).to eq(grape)
    end

    it "is nil when the first stored ink is malformed" do
      expect(helper.year_in_review_ink_of_the_year({ "top_inks" => ["broken", sky] })).to be_nil
    end
  end
end
