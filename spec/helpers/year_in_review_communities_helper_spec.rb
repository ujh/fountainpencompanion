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

  describe "#year_in_review_ink_of_the_year" do
    it "is the first stored ink" do
      expect(helper.year_in_review_ink_of_the_year({ "top_inks" => [grape, sky] })).to eq(grape)
    end

    it "is nil when the first stored ink is malformed" do
      expect(helper.year_in_review_ink_of_the_year({ "top_inks" => ["broken", sky] })).to be_nil
    end
  end
end
