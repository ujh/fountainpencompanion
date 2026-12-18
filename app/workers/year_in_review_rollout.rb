class YearInReviewRollout
  include Sidekiq::Worker

  sidekiq_options queue: "low", retry: 0

  GRACE_PERIOD = 3.days
  FOLLOW_UP_DELAY = 15.minutes

  def perform(year = nil)
    year ||= scheduled_year
    return if year.nil?

    check_year_over(year)
    cohort = YearInReviewCohort.find_by(year:)
    return if cohort&.announced?

    generate_or_release(year, cohort) unless cohort&.released?
    cohort&.released? ? announce(cohort) : schedule_follow_up(year)
  end

  private

  def scheduled_year
    today = Time.now.utc.to_date
    today.year - 1 if (Date.new(today.year, 1, 2)..Date.new(today.year, 2, -1)).cover?(today)
  end

  def check_year_over(year)
    return if Date.new(year + 1) <= Time.now.utc.to_date

    raise ArgumentError, "The Year in Review #{year} can only roll out once the year is over"
  end

  def generate_or_release(year, cohort)
    cohort&.whole_year? ? release_when_ready(cohort) : GenerateYearInReviews.new.perform(year)
  end

  def announce(cohort)
    YearInReview::Announce.new(cohort).perform
  ensure
    schedule_follow_up(cohort.year) unless cohort.announced?
  end

  def release_when_ready(cohort)
    if cohort.generation_finished?
      release(cohort)
    elsif cohort.generated_at <= GRACE_PERIOD.ago
      notify_unfinished(cohort) if release(cohort)
    end
  end

  def release(cohort)
    cohort.release!
  end

  def schedule_follow_up(year)
    self.class.perform_in(FOLLOW_UP_DELAY, year) unless follow_up_scheduled?(year)
  end

  def follow_up_scheduled?(year)
    Sidekiq::ScheduledSet.new.any? { |job| job.klass == self.class.name && job.args == [year] }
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
