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

  describe "#shared_with?" do
    let(:recap) { create(:year_in_review, cohort: create(:year_in_review_cohort, :released)) }

    it "is shared with everyone once published in a released year" do
      recap.update!(share_token: "abc")

      expect(recap.shared_with?(nil)).to be(true)
      expect(recap.shared_with?(create(:user))).to be(true)
    end

    it "is not shared without a token" do
      expect(recap.shared_with?(nil)).to be(false)
    end

    {
      "marked as spam" => {
        spam: true
      },
      "marked as a bot" => {
        bot: true
      },
      "waiting for their account to be deleted" => {
        deletion_requested_at: Time.current
      }
    }.each do |what, attributes|
      it "is not shared when the owner is #{what}" do
        recap.update!(share_token: "abc")
        recap.user.update_columns(attributes)

        expect(recap.shared_with?(nil)).to be(false)
        expect(recap.shared_with?(create(:user, :admin))).to be(false)
      end
    end

    it "is shared only with admins before the release" do
      recap.update!(share_token: "abc")
      recap.cohort.update!(released_at: nil)

      expect(recap.shared_with?(nil)).to be(false)
      expect(recap.shared_with?(create(:user))).to be(false)
      expect(recap.shared_with?(create(:user, :admin))).to be(true)
    end
  end

  describe ".find_shared!" do
    it "finds a recap by its token, with its cohort and member" do
      recap = create(:year_in_review, share_token: "abc")

      found = described_class.find_shared!("abc")

      expect(found).to eq(recap)
      expect(found.association(:cohort)).to be_loaded
      expect(found.association(:user)).to be_loaded
    end

    it "raises not found for an unknown token" do
      create(:year_in_review, share_token: "abc")

      expect { described_class.find_shared!("abd") }.to raise_error(ActiveRecord::RecordNotFound)
    end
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
end
