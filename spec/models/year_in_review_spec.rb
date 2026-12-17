require "rails_helper"

describe YearInReview do
  it "is valid with a user, cohort, year and generation time" do
    expect(build(:year_in_review)).to be_valid
  end

  it "requires a user, cohort, year and generation time" do
    year_in_review = described_class.new

    expect(year_in_review).not_to be_valid
    expect(year_in_review.errors).to include(:user, :cohort, :year, :generated_at)
  end

  it "requires the year of its cohort" do
    cohort = create(:year_in_review_cohort, year: 2026)

    year_in_review = build(:year_in_review, cohort:, year: 2025)

    expect(year_in_review).not_to be_valid
    expect(year_in_review.errors).to include(:year)
  end

  it "allows one recap per user and year" do
    existing = create(:year_in_review)

    duplicate = build(:year_in_review, user: existing.user, cohort: existing.cohort)

    expect(duplicate).not_to be_valid
    expect(duplicate.errors).to include(:year)
  end

  it "enforces one recap per user and year in the database" do
    existing = create(:year_in_review)
    duplicate = build(:year_in_review, user: existing.user, cohort: existing.cohort)

    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "allows the same user to have recaps for different years" do
    existing = create(:year_in_review)

    expect(build(:year_in_review, user: existing.user)).to be_valid
  end

  it "requires share tokens to be unique but allows many recaps without one" do
    create(:year_in_review, share_token: "token")
    create(:year_in_review, share_token: nil)

    expect(build(:year_in_review, share_token: nil)).to be_valid
    expect(build(:year_in_review, share_token: "token")).not_to be_valid
  end

  it "enforces unique share tokens in the database" do
    create(:year_in_review, share_token: "token")

    duplicate = build(:year_in_review, cohort: create(:year_in_review_cohort), share_token: "token")

    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "defaults to empty data, the pen shown and the name hidden on the share card" do
    year_in_review = create(:year_in_review).reload

    expect(year_in_review.data).to eq({})
    expect(year_in_review.share_data).to eq({})
    expect(year_in_review.share_options).to eq("pen" => true, "name" => false)
    expect(year_in_review.share_token).to be_nil
    expect(year_in_review.published_at).to be_nil
  end

  describe ".released" do
    it "returns only recaps of released cohorts" do
      released = create(:year_in_review, cohort: create(:year_in_review_cohort, :released))
      create(:year_in_review)

      expect(described_class.released).to eq([released])
    end
  end

  describe ".samples" do
    it "returns the first members of each profile in each cohort by user id" do
      cohort = create(:year_in_review_cohort)
      other_cohort = create(:year_in_review_cohort)
      p1 = Array.new(4) { create(:year_in_review, cohort:, profile: "P1") }
      p2 = create(:year_in_review, cohort:, profile: "P2")
      other = create(:year_in_review, cohort: other_cohort, profile: "P1")

      samples = described_class.samples(per_profile: 3)

      expect(
        samples.map { |recap| [recap.year_in_review_cohort_id, recap.profile, recap.user_id] }
      ).to eq(
        [
          *p1.map(&:user_id).sort.first(3).map { |id| [cohort.id, "P1", id] },
          [cohort.id, "P2", p2.user_id],
          [other_cohort.id, "P1", other.user_id]
        ]
      )
    end
  end
  describe ".banner_year" do
    def recap(year:, released: true, user: member)
      cohort =
        create(:year_in_review_cohort, year:, released_at: (Time.utc(year + 1, 1, 6) if released))
      create(:year_in_review, user:, cohort:)
    end

    let(:member) { create(:user) }

    it "is a released year until March 1 of the year after it" do
      recap(year: 2025)
      recaps = member.year_in_reviews

      expect(recaps.banner_year(on: Date.new(2026, 1, 1))).to eq(2025)
      expect(recaps.banner_year(on: Date.new(2026, 2, 28))).to eq(2025)
      expect(recaps.banner_year(on: Date.new(2026, 3, 1))).to be_nil
    end

    it "is the newest released year" do
      recap(year: 2025)
      recap(year: 2026)

      expect(member.year_in_reviews.banner_year(on: Date.new(2027, 2, 1))).to eq(2026)
    end

    it "skips unreleased years and other members' recaps" do
      recap(year: 2026, released: false)
      recap(year: 2025, user: create(:user))

      expect(member.year_in_reviews.banner_year(on: Date.new(2026, 1, 10))).to be_nil
    end
  end
end
