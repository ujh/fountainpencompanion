require "rails_helper"

describe GenerateYearInReviews do
  include YearInReviewHelpers

  def generate(year = 2026, cutoff_on = "2026-11-13")
    described_class.new.perform(year, cutoff_on)
  end

  def enqueued_args
    GenerateYearInReviewForUser.jobs.map { |job| job["args"] }
  end

  it "runs on the low queue without retries" do
    expect(described_class.get_sidekiq_options).to include("queue" => "low", "retry" => 0)
  end

  it "builds the cohort and enqueues one job per eligible member on the low queue" do
    first = member
    second = member
    add_ink(first)
    fill(second, on: Date.new(2026, 3, 1))
    old_ink(member)
    add_ink(member(spam: true))

    generate

    cohort = YearInReviewCohort.find_by!(year: 2026)
    expect(cohort).to have_attributes(
      user_count: 2,
      cutoff_on: Date.new(2026, 11, 13),
      pending_user_ids: contain_exactly(first.id, second.id)
    )
    expect(enqueued_args).to contain_exactly([cohort.id, first.id], [cohort.id, second.id])
    expect(GenerateYearInReviewForUser.jobs.map { |job| job["queue"] }).to all(eq("low"))
  end

  it "pushes the jobs in batches" do
    stub_const("GenerateYearInReviews::BATCH_SIZE", 2)
    members = Array.new(3) { member.tap { |user| add_ink(user) } }
    allow(Sidekiq::Client).to receive(:push_bulk).and_call_original

    generate

    expect(Sidekiq::Client).to have_received(:push_bulk).twice
    expect(enqueued_args.map(&:last)).to match_array(members.map(&:id))
  end

  it "enqueues nothing when nobody was active" do
    old_ink(member)

    generate

    expect(YearInReviewCohort.find_by!(year: 2026).user_count).to eq(0)
    expect(GenerateYearInReviewForUser.jobs).to be_empty
  end

  it "counts up to the generation date without a cutoff" do
    early = member
    late = member
    add_ink(early, at: Time.utc(2026, 11, 12))
    add_ink(late, at: Time.utc(2026, 11, 13))

    travel_to(Time.utc(2026, 11, 13, 23)) { described_class.new.perform(2026) }

    expect(YearInReviewCohort.find_by!(year: 2026).cutoff_on).to eq(Date.new(2026, 11, 13))
    expect(enqueued_args.map(&:last)).to eq([early.id])
  end

  it "counts up to the given cutoff" do
    early = member
    add_ink(early, at: Time.utc(2026, 5, 31))
    add_ink(member, at: Time.utc(2026, 6, 1))

    generate(2026, "2026-06-01")

    expect(YearInReviewCohort.find_by!(year: 2026).cutoff_on).to eq(Date.new(2026, 6, 1))
    expect(enqueued_args.map(&:last)).to eq([early.id])
  end

  describe "recaps of a previous run" do
    let(:cohort) { create(:year_in_review_cohort, year: 2026) }

    it "deletes the year's recaps of members who are no longer eligible" do
      kept = member
      gone = member
      add_ink(kept)
      old_ink(gone)
      shared = create(:year_in_review, user: kept, cohort:, share_token: "kept-token")
      stale = create(:year_in_review, user: gone, cohort:, share_token: "stale-token")
      other_year = create(:year_in_review, user: gone)

      generate

      expect(YearInReview.exists?(stale.id)).to be(false)
      expect(shared.reload.share_token).to eq("kept-token")
      expect(YearInReview.exists?(other_year.id)).to be(true)
      expect(enqueued_args).to eq([[cohort.id, kept.id]])
    end

    it "keeps every recap when the cohort cannot be built" do
      old_ink(gone = member)
      stale = create(:year_in_review, user: gone, cohort:)
      allow(YearInReview::Trends).to receive(:new).and_raise(ActiveRecord::StatementInvalid)

      expect { generate }.to raise_error(ActiveRecord::StatementInvalid)

      expect(YearInReview.exists?(stale.id)).to be(true)
      expect(GenerateYearInReviewForUser.jobs).to be_empty
    end
  end

  describe "re-running the whole generation" do
    it "tracks the members of the new run only, from the new generation time" do
      kept = member
      gone = member
      add_ink(kept)
      add_ink(gone)
      travel_to(Time.utc(2027, 1, 2, 5)) do
        Sidekiq::Testing.inline! { generate(2026, "2027-01-02") }
      end
      expect(YearInReviewCohort.find_by!(year: 2026)).to be_generation_finished
      gone.update!(spam: true)
      add_ink(joined = member)

      travel_to(Time.utc(2027, 1, 4, 9)) { generate(2026, "2027-01-02") }

      expect(YearInReviewCohort.find_by!(year: 2026)).to have_attributes(
        generated_at: Time.utc(2027, 1, 4, 9),
        pending_user_ids: contain_exactly(kept.id, joined.id)
      )
    end

    it "keeps the cohort, its release and the members' share settings" do
      user = member
      add_ink(user)
      Sidekiq::Testing.inline! { generate }
      cohort = YearInReviewCohort.find_by!(year: 2026)
      cohort.update!(released_at: Time.utc(2026, 11, 14))
      recap = YearInReview.find_by!(user:)
      recap.update!(
        share_token: "token",
        published_at: Time.utc(2026, 11, 14),
        share_options: {
          "pen" => false,
          "name" => true
        }
      )
      add_pen(user, at: Time.utc(2026, 11, 20))

      Sidekiq::Testing.inline! { generate(2026, "2026-12-01") }

      expect(cohort.reload).to have_attributes(
        released_at: Time.utc(2026, 11, 14),
        cutoff_on: Date.new(2026, 12, 1)
      )
      expect(YearInReviewCohort.count).to eq(1)
      expect(YearInReview.sole).to have_attributes(
        id: recap.id,
        cohort:,
        share_token: "token",
        published_at: Time.utc(2026, 11, 14),
        share_options: {
          "pen" => false,
          "name" => true
        }
      )
      cards = YearInReview.sole.data["sections"].values.flatten
      expect(cards.find { |card| card["type"] == "added" }["values"]).to include("pens" => 1)
    end
  end
end
