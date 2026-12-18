require "rails_helper"

describe YearInReviewRollout do
  include YearInReviewHelpers

  before { allow(Honeybadger).to receive(:notify) }

  def roll_out(at)
    travel_to(at) { described_class.new.perform }
  end

  def cohort_2026(**attributes)
    create(
      :year_in_review_cohort,
      year: 2026,
      cutoff_on: Date.new(2027),
      generated_at: Time.utc(2027, 1, 2, 5),
      **attributes
    )
  end

  it "runs on the low queue without retries" do
    expect(described_class.get_sidekiq_options).to include("queue" => "low", "retry" => 0)
  end

  describe "outside January 2 to the end of February" do
    [
      Time.utc(2026, 12, 18, 5),
      Time.utc(2027, 1, 1, 23, 59),
      Time.utc(2027, 3, 1, 0, 0),
      Time.utc(2027, 7, 1, 5)
    ].each do |time|
      it "does nothing on #{time.iso8601}" do
        add_ink(member)
        finished = create(:year_in_review_cohort, year: 2025, cutoff_on: Date.new(2026))

        roll_out(time)

        expect(YearInReviewCohort.sole).to eq(finished)
        expect(finished.reload).not_to be_released
        expect(GenerateYearInReviewForUser.jobs).to be_empty
      end
    end
  end

  describe "without a cohort for the previous year" do
    it "generates the whole previous year once" do
      active = member
      add_ink(active, at: Time.utc(2026, 12, 31, 23))

      roll_out(Time.utc(2027, 1, 2, 5))
      roll_out(Time.utc(2027, 1, 3, 5))

      cohort = YearInReviewCohort.sole
      expect(cohort).to have_attributes(
        year: 2026,
        cutoff_on: Date.new(2027),
        generated_at: Time.utc(2027, 1, 2, 5),
        pending_user_ids: [active.id],
        released_at: nil
      )
      expect(GenerateYearInReviewForUser.jobs.map { |job| job["args"] }).to eq(
        [[cohort.id, active.id]]
      )
    end

    it "generates on the last day of February" do
      add_ink(member)

      roll_out(Time.utc(2027, 2, 28, 5))

      expect(YearInReviewCohort.sole.year).to eq(2026)
    end

    it "generates the previous year only, whatever other years have" do
      older = create(:year_in_review_cohort, year: 2025, cutoff_on: Date.new(2026))
      add_ink(member)

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(YearInReviewCohort.find_by(year: 2026)).to be_present
      expect(older.reload).not_to be_released
    end
  end

  describe "with a cohort generated before the year ended" do
    it "generates the year again up to its end" do
      cohort = cohort_2026(cutoff_on: Date.new(2026, 12, 20), generated_at: Time.utc(2026, 12, 20))

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(cohort.reload).to have_attributes(
        cutoff_on: Date.new(2027),
        generated_at: Time.utc(2027, 1, 2, 5),
        released_at: nil
      )
    end
  end

  describe "with the previous year's cohort generated" do
    it "keeps it unreleased while members are pending" do
      cohort = cohort_2026(pending_user_ids: [1, 2])

      roll_out(Time.utc(2027, 1, 5, 4, 59))

      expect(cohort.reload).not_to be_released
      expect(Honeybadger).not_to have_received(:notify)
    end

    it "releases it once every member is generated" do
      cohort = cohort_2026(pending_user_ids: [])

      roll_out(Time.utc(2027, 1, 3, 5))

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 3, 5))
      expect(Honeybadger).not_to have_received(:notify)
      expect(GenerateYearInReviewForUser.jobs).to be_empty
    end

    it "releases it after the grace period with pending members and reports how many" do
      cohort = cohort_2026(pending_user_ids: [1, 2, 3])

      roll_out(Time.utc(2027, 1, 5, 5))

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 5, 5))
      expect(Honeybadger).to have_received(:notify).once.with(
        "Year in Review 2026 released with 3 members not generated",
        error_class: "YearInReviewUnfinished",
        fingerprint: "year_in_review_unfinished_2026",
        context: {
          year: 2026,
          pending_members: 3,
          generated_at: "2027-01-02T05:00:00Z"
        }
      )
    end

    it "leaves a released cohort alone" do
      cohort = cohort_2026(released_at: Time.utc(2027, 1, 3, 5), pending_user_ids: [1])

      roll_out(Time.utc(2027, 1, 10, 5))

      expect(cohort.reload).to have_attributes(
        released_at: Time.utc(2027, 1, 3, 5),
        generated_at: Time.utc(2027, 1, 2, 5)
      )
      expect(Honeybadger).not_to have_received(:notify)
    end

    it "leaves a released cohort of part of the year alone" do
      cohort =
        cohort_2026(
          cutoff_on: Date.new(2026, 12, 20),
          generated_at: Time.utc(2026, 12, 20),
          released_at: Time.utc(2026, 12, 21)
        )

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(cohort.reload).to have_attributes(
        cutoff_on: Date.new(2026, 12, 20),
        released_at: Time.utc(2026, 12, 21)
      )
      expect(GenerateYearInReviewForUser.jobs).to be_empty
    end
  end

  it "generates, tracks and releases the year without anyone's help" do
    first = member
    second = member
    add_ink(first)
    add_ink(second)

    roll_out(Time.utc(2027, 1, 2, 5))
    GenerateYearInReviewForUser.drain
    roll_out(Time.utc(2027, 1, 3, 5))

    cohort = YearInReviewCohort.sole
    expect(cohort.released_at).to eq(Time.utc(2027, 1, 3, 5))
    expect(YearInReview.where(cohort:).pluck(:user_id)).to contain_exactly(first.id, second.id)
    expect(Honeybadger).not_to have_received(:notify)
  end
end
