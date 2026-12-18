class YearInReview::BuildCohort
  RULES_VERSION = 1
  RANKED_METRICS = %i[fills distinct_inks_filled usage_days].freeze
  DISTRIBUTION_MIN_PEOPLE = 50

  attr_accessor :year, :cutoff_on

  def initialize(year:, cutoff_on: Time.now.utc.to_date)
    self.year = year
    self.cutoff_on = cutoff_on
  end

  def perform
    cohort = YearInReviewCohort.find_or_initialize_by(year:)
    cohort.update!(attributes)
    cohort
  end

  def user_ids = activity.keys

  def attributes
    {
      cutoff_on: window.cutoff,
      generated_at: Time.now.utc,
      rules:,
      user_count: activity.size,
      pending_user_ids: user_ids,
      distributions:,
      community:
    }
  end

  private

  def window
    @window ||= YearInReview::Window.new(year:, cutoff_on:)
  end

  def activity
    @activity ||= YearInReview::Activity.new(window:).perform
  end

  def community
    YearInReview::Community
      .new(window:, activity:)
      .perform
      .merge(trends: YearInReview::Trends.new(window:).perform)
      .deep_stringify_keys
  end

  def distributions
    RANKED_METRICS.each_with_object({}) do |metric, all|
      values = activity.values.map { |row| row.fetch(metric) }.select(&:positive?)
      next if values.size < DISTRIBUTION_MIN_PEOPLE

      all[metric.to_s] = { "n" => values.size, "hist" => values.tally.sort }
    end
  end

  def rules
    {
      "version" => RULES_VERSION,
      "cutoff_on" => window.cutoff.iso8601,
      "population" =>
        "Not spam, not a bot, email confirmed, no deletion request, signed up before the year ended, " \
          "and at least one event in the window",
      "system" => {
        "review_submissions" =>
          "InkReviewSubmission.automatic: extra_data has the explanation key, or an admin submitted " \
            "it before #{InkReviewSubmission::EXPLANATION_KEY_ADDED_AT.utc.iso8601}",
        "catalogue_edits" => "Versions without a member's id in whodunnit",
        "suggester_runs" => "Rejected runs and runs of admins"
      },
      "community_inks" => "Named and coloured ink numbers count public inks only",
      "thresholds" =>
        YearInReview::Community::THRESHOLDS.transform_keys(&:to_s).merge(
          "distribution" => DISTRIBUTION_MIN_PEOPLE
        ),
      "ranked_metrics" => RANKED_METRICS.map(&:to_s)
    }
  end
end
