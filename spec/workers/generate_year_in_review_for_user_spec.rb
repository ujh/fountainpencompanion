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

  it "renders the share images of a published recap again from the new share data" do
    add_ink(user)
    generate
    recap = YearInReview.sole
    recap.update!(share_token: "token", published_at: Time.utc(2026, 11, 14))

    generate

    expect(RefreshYearInReviewShareImages.jobs.map { _1["args"] }).to eq([[recap.id]])
  end

  it "renders no share images for a recap that is not published" do
    add_ink(user)

    generate
    generate

    expect(RefreshYearInReviewShareImages.jobs).to be_empty
  end

  it "deletes the share images with the recap of a member who is no longer eligible" do
    add_ink(user)
    generate
    YearInReview.sole.update!(
      share_token: "token",
      share_images: {
        "landscape" => {
          "key" => "a.png",
          "url" => "https://cdn/a.png"
        },
        "story" => {
          "key" => "b.png",
          "url" => "https://cdn/b.png"
        }
      }
    )
    user.update!(spam: true)
    Sidekiq::Worker.clear_all

    generate

    expect(YearInReview.count).to eq(0)
    expect(DeleteSpacesObjects.jobs.sole["args"].sole).to contain_exactly("a.png", "b.png")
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

  describe "tracking the cohort's generation" do
    let(:cohort) do
      create(
        :year_in_review_cohort,
        year: 2026,
        cutoff_on: Date.new(2026, 11, 13),
        pending_user_ids: [user.id, other.id]
      )
    end
    let(:other) { member }

    it "marks the member generated once the recap is saved" do
      add_ink(user)

      generate

      expect(YearInReview.sole.user).to eq(user)
      expect(cohort.reload.pending_user_ids).to eq([other.id])
    end

    it "marks the member generated once the recap of a member no longer eligible is deleted" do
      add_ink(user)
      generate
      cohort.reload.update!(pending_user_ids: [user.id, other.id])
      user.update!(spam: true)

      generate

      expect(YearInReview.count).to eq(0)
      expect(cohort.reload.pending_user_ids).to eq([other.id])
    end

    it "marks a member generated whose account is gone" do
      user_id = user.id
      cohort
      user.destroy!

      generate(cohort.id, user_id)

      expect(cohort.reload.pending_user_ids).to eq([other.id])
    end

    it "keeps the member pending when the build fails, and marks them once when retried" do
      add_ink(user)
      allow(YearInReview::Build).to receive(:new).and_raise(ActiveRecord::StatementInvalid)

      expect { generate }.to raise_error(ActiveRecord::StatementInvalid)
      expect(cohort.reload.pending_user_ids).to eq([user.id, other.id])

      allow(YearInReview::Build).to receive(:new).and_call_original
      generate
      generate

      expect(cohort.reload.pending_user_ids).to eq([other.id])
    end

    it "finishes the generation with the last member" do
      add_ink(user)
      add_ink(other)

      generate
      generate(cohort.id, other.id)

      expect(cohort.reload).to be_generation_finished
    end
  end
end
