class YearInReview::Trends
  FIRST_YEAR = 2017
  NOTE = "based on data still in FPC".freeze
  SERIES = %i[
    members_active
    fills
    members_who_filled
    usage_records
    usage_writers
    brands_filled
    inks_added
    pens_added
    review_submissions
    approved_reviews
    catalogue_edits
    inks_first_on_fpc
  ].freeze

  attr_accessor :window

  def initialize(window:)
    self.window = window
  end

  def perform
    rows = windows.map { |year_window| year_row(year_window) }
    rows = rows.drop_while { |row| row[:series].values.none? }
    {
      years: rows.map { |row| row[:year] },
      series: lasting(SERIES.to_h { |name| [name, rows.map { |row| row[:series][name] }] }),
      colour_shares: colour_shares(rows),
      rising_colour: rising_colour(rows),
      note: NOTE
    }.compact
  end

  private

  def windows
    (FIRST_YEAR..window.year).map do |year|
      next window if year == window.year

      YearInReview::Window.new(year:, cutoff_on: Date.new(year + 1))
    end
  end

  def year_row(year_window)
    population = YearInReview::Population.new(window: year_window)
    events = population.events
    members_active = population.perform.size
    fills, members_who_filled = totals(events[:fills])
    usage_records, usage_writers = totals(events[:usage])
    {
      year: year_window.year,
      series: {
        members_active: shown(members_active, members_active),
        fills: shown(fills, members_who_filled),
        members_who_filled: shown(members_who_filled, members_who_filled),
        usage_records: shown(usage_records, usage_writers),
        usage_writers: shown(usage_writers, usage_writers),
        brands_filled: shown(*brands_filled(events[:fills])),
        inks_added: shown(*totals(events[:inks_added])),
        pens_added: shown(*totals(events[:pens_added])),
        review_submissions: shown(*totals(events[:review_submissions])),
        approved_reviews: shown(*approved_reviews(events[:review_submissions])),
        catalogue_edits: shown(*totals(events[:catalogue_edits])),
        inks_first_on_fpc: shown(*inks_first_on_fpc(year_window))
      },
      colours:
        YearInReview::Community
          .colour_families(
            YearInReview::Community.public_clustered_fills(events[:fills].relation),
            min_members: threshold
          )
          .to_h { |family| [family[:family], family[:share]] }
    }
  end

  def threshold = YearInReview::Community::THRESHOLDS.fetch(:aggregate)

  def shown(count, members)
    count if members >= threshold
  end

  def totals(event, relation = event.relation)
    relation.pluck(count_all, Arel::Nodes::Count.new([event.user_id], true)).first
  end

  def count_all = Arel::Nodes::Count.new([Arel.star])

  def brands_filled(fills)
    YearInReview::Community
      .public_clustered_fills(fills.relation)
      .pluck(
        Arel::Nodes::Count.new([MacroCluster.arel_table[:brand_cluster_id]], true),
        Arel::Nodes::Count.new([fills.user_id], true)
      )
      .first
  end

  def approved_reviews(submissions)
    totals(
      submissions,
      YearInReview::Activity.first_submissions_of_approved_reviews(submissions.relation)
    )
  end

  def inks_first_on_fpc(year_window)
    inks = CollectedInk.arel_table
    YearInReview::Activity
      .first_clustered_inks
      .where(created_at: year_window.times)
      .where(user_id: YearInReview::Population.base_users(year_window).select(:id))
      .pluck(count_all, Arel::Nodes::Count.new([inks[:user_id]], true))
      .first
  end

  def lasting(series)
    series.select { |_, values| lasting?(values) }
  end

  def lasting?(values) = values.count { |value| value&.positive? } > 1

  def colour_shares(rows)
    rows
      .flat_map { |row| row[:colours].keys }
      .uniq
      .sort_by { |family| [-rows.last[:colours].fetch(family, 0), family] }
      .map { |family| { family:, shares: rows.map { |row| row[:colours][family] } } }
      .select { |family| lasting?(family[:shares]) }
  end

  def rising_colour(rows)
    return if rows.size < 2

    previous, current = rows.last(2).map { |row| row[:colours] }
    changes =
      current.filter_map do |family, share|
        before = previous[family]
        next unless before

        { family:, share:, previous_share: before, change: (share - before).round(4) }
      end
    rising = changes.min_by { |change| [-change[:change], change[:family]] }
    rising if rising && rising[:change].positive?
  end
end
