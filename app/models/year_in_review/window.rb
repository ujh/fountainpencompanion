class YearInReview::Window
  attr_accessor :year, :cutoff

  def self.for_cohort(cohort)
    new(year: cohort.year, cutoff_on: cohort.cutoff_on)
  end

  def initialize(year:, cutoff_on:)
    self.year = year
    self.cutoff = cutoff_on.to_date.clamp(year_start, year_end)
  end

  def year_start = Date.new(year)

  def year_end = Date.new(year + 1)

  def dates = year_start...cutoff

  def times = utc_time(year_start)...utc_time(cutoff)

  def year_end_time = utc_time(year_end)

  private

  def utc_time(date) = Time.utc(date.year, date.month, date.day)
end
