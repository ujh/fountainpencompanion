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

  describe "#year_in_review_month_bars" do
    it "scales the months to the busiest one and keeps small months visible" do
      bars = helper.year_in_review_month_bars([50, 0, 1, *Array.new(9, 25)])

      expect(bars.first(3)).to eq(
        [
          { month: "Jan", count: 50, height: 100 },
          { month: "Feb", count: 0, height: 0 },
          { month: "Mar", count: 1, height: 4 }
        ]
      )
      expect(bars.size).to eq(12)
    end
  end

  describe "#year_in_review_firsts" do
    it "words how many of the descriptions were the first ever" do
      expect(helper.year_in_review_firsts(nil, 3)).to be_nil
      expect(helper.year_in_review_firsts(1, 3)).to eq("1 was the first ever")
      expect(helper.year_in_review_firsts(2, 3)).to eq("2 were the first ever")
      expect(helper.year_in_review_firsts(3, 3)).to eq("all of them the first ever")
      expect(helper.year_in_review_firsts(1, 1)).to eq("the first one ever")
    end
  end
end
