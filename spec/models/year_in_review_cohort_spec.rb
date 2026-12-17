require "rails_helper"

describe YearInReviewCohort do
  it "is valid with a year, generation time and cutoff" do
    expect(build(:year_in_review_cohort)).to be_valid
  end

  it "requires a year, generation time and cutoff" do
    cohort = described_class.new

    expect(cohort).not_to be_valid
    expect(cohort.errors).to include(:year, :generated_at, :cutoff_on)
  end

  it "allows one cohort per year" do
    create(:year_in_review_cohort, year: 2026)

    duplicate = build(:year_in_review_cohort, year: 2026)

    expect(duplicate).not_to be_valid
    expect(duplicate.errors).to include(:year)
  end

  it "defaults the jsonb columns to empty objects and the user count to zero" do
    cohort = create(:year_in_review_cohort).reload

    expect(cohort.rules).to eq({})
    expect(cohort.distributions).to eq({})
    expect(cohort.community).to eq({})
    expect(cohort.user_count).to eq(0)
  end

  describe ".released" do
    it "returns only cohorts with a release time" do
      released = create(:year_in_review_cohort, :released)
      create(:year_in_review_cohort)

      expect(described_class.released).to eq([released])
    end
  end

  describe "#released?" do
    it "is true once the cohort has a release time" do
      cohort = build(:year_in_review_cohort)

      expect { cohort.released_at = Time.current }.to change(cohort, :released?).from(false).to(
        true
      )
    end
  end

  it "deletes its recaps when it is destroyed" do
    cohort = create(:year_in_review_cohort)
    create(:year_in_review, cohort:)
    other = create(:year_in_review)

    cohort.destroy!

    expect(YearInReview.all).to eq([other])
  end
end
