class YearInReviewRollout
  include Sidekiq::Worker

  sidekiq_options queue: "low", retry: 0

  GRACE_PERIOD = 3.days

  def perform
    today = Time.now.utc.to_date
    return unless rollout_period?(today)

    year = today.year - 1
    cohort = YearInReviewCohort.find_by(year:)
    return if cohort&.released?

    cohort&.whole_year? ? release(cohort) : GenerateYearInReviews.new.perform(year)
  end

  private

  def rollout_period?(today)
    (Date.new(today.year, 1, 2)..Date.new(today.year, 2, -1)).cover?(today)
  end

  def release(cohort)
    if cohort.generation_finished?
      cohort.release!
    elsif cohort.generated_at <= GRACE_PERIOD.ago
      cohort.release!
      notify_unfinished(cohort)
    end
  end

  def notify_unfinished(cohort)
    pending = cohort.pending_user_ids.size
    Honeybadger.notify(
      "Year in Review #{cohort.year} released with #{pending} members not generated",
      error_class: "YearInReviewUnfinished",
      fingerprint: "year_in_review_unfinished_#{cohort.year}",
      context: {
        year: cohort.year,
        pending_members: pending,
        generated_at: cohort.generated_at.utc.iso8601
      }
    )
  end
end
