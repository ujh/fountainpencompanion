require "rails_helper"

describe YearInReviewsHelper do
  describe "#year_in_review_until" do
    it "names the end of the year when the cutoff is January 1 of the next year" do
      cohort = build(:year_in_review_cohort, year: 2026, cutoff_on: Date.new(2027))

      expect(helper.year_in_review_until(cohort)).to eq("the end of 2026")
    end

    it "names the last counted day when the year was cut off earlier" do
      cohort = build(:year_in_review_cohort, year: 2026, cutoff_on: Date.new(2026, 11, 13))

      expect(helper.year_in_review_until(cohort)).to eq("12 November 2026")
    end
  end

  describe "#year_in_review_swatch_style" do
    it "accepts six digit hex colours only" do
      expect(helper.year_in_review_swatch_style("#a1b2c3")).to eq("background-color: #a1b2c3")
      expect(helper.year_in_review_swatch_style("#abc")).to be_nil
      expect(helper.year_in_review_swatch_style("#a1b2c3; background: url(x)")).to be_nil
      expect(helper.year_in_review_swatch_style(nil)).to be_nil
    end
  end
end
