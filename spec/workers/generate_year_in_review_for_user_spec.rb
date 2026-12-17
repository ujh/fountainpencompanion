require "rails_helper"

describe GenerateYearInReviewForUser do
  include YearInReviewHelpers

  let(:cohort) { create(:year_in_review_cohort, year: 2026, cutoff_on: Date.new(2026, 11, 13)) }
  let(:user) { member }

  def generate(cohort_id = cohort.id, user_id = user.id)
    described_class.new.perform(cohort_id, user_id)
  end

  it "runs on the low queue" do
    expect(described_class.get_sidekiq_options).to include("queue" => "low")
  end

  it "builds and saves the member's recap for the cohort" do
    add_ink(user)

    generate

    expect(YearInReview.sole).to have_attributes(
      user:,
      cohort:,
      year: 2026,
      profile: "P5",
      share_token: nil,
      published_at: nil,
      share_options: {
        "pen" => true,
        "name" => false
      }
    )
  end

  it "builds the recap once when the job runs twice and keeps the share settings" do
    add_ink(user)
    generate
    YearInReview.sole.update!(
      share_token: "token",
      published_at: Time.utc(2026, 11, 14),
      share_options: {
        "pen" => false,
        "name" => true
      }
    )

    generate

    expect(YearInReview.sole).to have_attributes(
      share_token: "token",
      published_at: Time.utc(2026, 11, 14),
      share_options: {
        "pen" => false,
        "name" => true
      }
    )
  end

  it "does nothing when the member or the cohort no longer exists" do
    add_ink(user)

    expect { generate(cohort.id, User.maximum(:id) + 1) }.not_to raise_error
    expect { generate(YearInReviewCohort.maximum(:id) + 1, user.id) }.not_to raise_error
    expect(YearInReview.count).to eq(0)
  end

  it "deletes the year's recap of a member who is no longer eligible" do
    add_ink(user)
    generate
    other_year = create(:year_in_review, user:)
    user.update!(spam: true)

    generate

    expect(YearInReview.where(user:).sole).to eq(other_year)
  end
end
