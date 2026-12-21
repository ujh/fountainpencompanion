class YearInReview::Activity
  OTHER_KIND = "other".freeze

  module Subqueries
    private

    def exists_in(table)
      Arel::SelectManager.new(table).project(Arel.sql("1"))
    end

    def not_exists(subquery) = Arel::Nodes::Not.new(Arel::Nodes::Exists.new(subquery))

    def before(earlier, current, column)
      earlier[column].lt(current[column]).or(
        earlier[column].eq(current[column]).and(earlier[:id].lt(current[:id]))
      )
    end
  end

  include Subqueries
  extend Subqueries

  attr_accessor :window, :user_ids

  class << self
    def clustered_inks
      micro_clusters = MicroCluster.arel_table
      CollectedInk
        .joins(:micro_cluster, :user)
        .where.not(micro_clusters: { macro_cluster_id: nil })
        .where(micro_clusters[:ignored].is_distinct_from(true))
        .where(User.arel_table[:spam].is_distinct_from(true))
    end

    def first_clustered_inks
      clustered_inks.where(not_exists(earlier_clustered_ink))
    end

    def first_submissions_of_approved_reviews(submissions)
      submissions.joins(:ink_review).merge(InkReview.approved).where(not_exists(earlier_submission))
    end

    private

    def earlier_submission
      submissions = InkReviewSubmission.arel_table
      earlier = submissions.alias("earlier_submissions")
      exists_in(earlier).where(
        earlier[:ink_review_id].eq(submissions[:ink_review_id]).and(
          before(earlier, submissions, :created_at)
        )
      )
    end

    def earlier_clustered_ink
      inks = CollectedInk.arel_table
      micro_clusters = MicroCluster.arel_table
      users = User.arel_table
      earlier = inks.alias("earlier_inks")
      earlier_micro = micro_clusters.alias("earlier_micro_clusters")
      earlier_users = users.alias("earlier_users")
      exists_in(earlier)
        .join(earlier_micro)
        .on(earlier_micro[:id].eq(earlier[:micro_cluster_id]))
        .join(earlier_users)
        .on(earlier_users[:id].eq(earlier[:user_id]))
        .where(
          earlier_micro[:macro_cluster_id]
            .eq(micro_clusters[:macro_cluster_id])
            .and(earlier_micro[:ignored].is_distinct_from(true))
            .and(earlier_users[:spam].is_distinct_from(true))
            .and(before(earlier, inks, :created_at))
        )
    end
  end

  def initialize(window:, user_ids: nil)
    self.window = window
    self.user_ids = user_ids
  end

  def perform
    User
      .where(id: population.perform)
      .order(:id)
      .pluck(:id, :created_at)
      .to_h { |user_id, created_at| [user_id, row(user_id, created_at)] }
  end

  private

  def population
    @population ||= YearInReview::Population.new(window:, user_ids:)
  end

  def row(user_id, created_at)
    member_since = created_at.utc.to_date
    {
      member_since:,
      new_member: member_since >= window.year_start,
      active_days: dates_of(:all, user_id).size,
      active_days_by_month: days_by_month(dates_of(:all, user_id)),
      **fill_values(user_id),
      usage_records: usage_records.fetch(user_id, 0),
      usage_days: dates_of(:usage, user_id).size,
      longest_usage_streak: longest_streak(dates_of(:usage, user_id)),
      top_pairing: top_pairings[user_id],
      inks_added: inks_added.fetch(user_id, {}),
      pens_added: pens_added.fetch(user_id, 0),
      inks_archived: inks_archived.fetch(user_id, {}),
      pens_archived: pens_archived.fetch(user_id, 0),
      pens_cleaned: pens_cleaned.fetch(user_id, 0),
      reviews: review_values(user_id),
      catalogue_edits: catalogue_edits.fetch(user_id, empty_catalogue_edits),
      loves_given: loves_given.fetch(user_id, 0),
      error_reports: error_reports.fetch(user_id, 0),
      first_on_fpc: first_on_fpc_values(user_id),
      suggester_runs: suggester_runs.fetch(user_id, 0)
    }
  end

  def dates_of(event, user_id)
    dates = event == :all ? population.event_dates : population.dates_by_event.fetch(event)
    dates.fetch(user_id, Set.new)
  end

  def days_by_month(dates)
    counts = dates.map(&:month).tally
    (1..12).map { |month| counts.fetch(month, 0) }
  end

  def longest_streak(dates)
    dates.sort.slice_when { |previous, current| current != previous + 1 }.map(&:size).max || 0
  end

  def fill_values(user_id)
    fills, unique_pairs, distinct_inks, distinct_pens = fill_counts.fetch(user_id, [0, 0, 0, 0])
    {
      fills:,
      refills: refills.fetch(user_id, 0),
      unique_pairs:,
      distinct_inks_filled: distinct_inks,
      distinct_pens_filled: distinct_pens
    }
  end

  def fill_counts
    @fill_counts ||=
      begin
        fills = CurrentlyInked.arel_table
        macro_cluster = clustered_macro_cluster_id
        population.events[:fills]
          .relation
          .left_joins(collected_ink: :micro_cluster)
          .group(fills[:user_id])
          .pluck(
            fills[:user_id],
            Arel::Nodes::Count.new([Arel.star]),
            Arel::Nodes::Count.new(
              [row_of(fills[:collected_ink_id], fills[:collected_pen_id])],
              true
            ),
            Arel::Nodes::Addition.new(
              Arel::Nodes::Count.new([macro_cluster], true),
              Arel::Nodes::Count.new([fills[:collected_ink_id]], true).filter(macro_cluster.eq(nil))
            ),
            Arel::Nodes::Count.new([fills[:collected_pen_id]], true)
          )
          .to_h { |user_id, *counts| [user_id, counts] }
      end
  end

  def refills
    @refills ||=
      begin
        fills = CurrentlyInked.arel_table
        earlier = fills.alias("earlier_fills")
        earlier_fill =
          exists_in(earlier).where(
            earlier[:collected_ink_id]
              .eq(fills[:collected_ink_id])
              .and(earlier[:collected_pen_id].eq(fills[:collected_pen_id]))
              .and(before(earlier, fills, :inked_on))
          )
        population.events[:fills]
          .relation
          .where(Arel::Nodes::Exists.new(earlier_fill))
          .group(fills[:user_id])
          .count
      end
  end

  def usage_records
    @usage_records ||= grouped_count(:usage)
  end

  def top_pairings
    @top_pairings ||=
      begin
        fills = CurrentlyInked.arel_table
        inks = CollectedInk.arel_table
        days = Arel::Nodes::Count.new([UsageRecord.arel_table[:used_on]], true)
        population.events[:usage]
          .relation
          .joins(currently_inked: :collected_ink)
          .group(
            fills[:user_id],
            fills[:collected_ink_id],
            fills[:collected_pen_id],
            inks[:private]
          )
          .pluck(
            fills[:user_id],
            fills[:collected_ink_id],
            fills[:collected_pen_id],
            inks[:private],
            days
          )
          .group_by(&:first)
          .transform_values do |pairs|
            _, ink_id, pen_id, private, pair_days =
              pairs.min_by { |_, ink, pen, _, count| [-count, ink, pen] }
            {
              collected_ink_id: ink_id,
              collected_pen_id: pen_id,
              ink_private: private == true,
              days: pair_days
            }
          end
      end
  end

  def inks_added
    @inks_added ||= counts_by_kind(:inks_added)
  end

  def pens_added
    @pens_added ||= grouped_count(:pens_added)
  end

  def inks_archived
    @inks_archived ||= counts_by_kind(:inks_archived)
  end

  def pens_archived
    @pens_archived ||= grouped_count(:pens_archived)
  end

  def pens_cleaned
    @pens_cleaned ||=
      begin
        event = population.events.fetch(:pens_cleaned)
        event.relation.where(not_exists(same_day_refill)).group(event.user_id).count
      end
  end

  def same_day_refill
    fills = CurrentlyInked.arel_table
    refill = fills.alias("refills")
    exists_in(refill).where(
      refill[:collected_pen_id]
        .eq(fills[:collected_pen_id])
        .and(refill[:collected_ink_id].eq(fills[:collected_ink_id]))
        .and(refill[:inked_on].eq(fills[:archived_on]))
        .and(refill[:id].not_eq(fills[:id]))
    )
  end

  def loves_given
    @loves_given ||= grouped_count(:loves_given)
  end

  def error_reports
    @error_reports ||= grouped_count(:error_reports)
  end

  def suggester_runs
    @suggester_runs ||= grouped_count(:suggester_runs)
  end

  def grouped_count(name)
    event = population.events.fetch(name)
    event.relation.group(event.user_id).count
  end

  def counts_by_kind(name)
    event = population.events.fetch(name)
    event
      .relation
      .group(event.user_id, CollectedInk.arel_table[:kind])
      .count
      .each_with_object({}) do |((user_id, kind), count), counts|
        by_kind = counts[user_id] ||= Hash.new(0)
        by_kind[kind.presence || OTHER_KIND] += count
      end
      .transform_values(&:to_h)
  end

  def review_values(user_id)
    reviews = first_submitted_reviews.fetch(user_id, [])
    {
      submitted: review_submissions.fetch(user_id, 0),
      added: reviews.size,
      inks: reviews.map { |review| review[:macro_cluster_id] }.uniq.size,
      first_review_inks:
        reviews
          .select { |review| review[:first_for_ink] }
          .map { |r| r[:macro_cluster_id] }
          .uniq
          .size,
      loves_received: reviews.sum { |review| loves_received.fetch(review[:ink_review_id], 0) }
    }
  end

  def review_submissions
    @review_submissions ||= grouped_count(:review_submissions)
  end

  def first_submitted_reviews
    @first_submitted_reviews ||=
      begin
        submissions = InkReviewSubmission.arel_table
        reviews = InkReview.arel_table
        self
          .class
          .first_submissions_of_approved_reviews(population.events[:review_submissions].relation)
          .pluck(
            submissions[:user_id],
            submissions[:ink_review_id],
            reviews[:macro_cluster_id],
            not_exists(earlier_approved_review)
          )
          .map do |user_id, ink_review_id, macro_cluster_id, first_for_ink|
            { user_id:, ink_review_id:, macro_cluster_id:, first_for_ink: }
          end
          .group_by { |review| review[:user_id] }
      end
  end

  def earlier_approved_review
    reviews = InkReview.arel_table
    earlier = reviews.alias("earlier_reviews")
    exists_in(earlier).where(
      earlier[:macro_cluster_id]
        .eq(reviews[:macro_cluster_id])
        .and(earlier[:approved_at].not_eq(nil))
        .and(before(earlier, reviews, :created_at))
    )
  end

  def loves_received
    @loves_received ||=
      begin
        reviewer_by_review =
          first_submitted_reviews.values.flatten.to_h do |review|
            [review[:ink_review_id], review[:user_id]]
          end
        InkReviewLove
          .where(ink_review_id: reviewer_by_review.keys, created_at: window.times)
          .where(user_id: YearInReview::Population.base_users(window).select(:id))
          .pluck(:ink_review_id, :user_id)
          .reject { |ink_review_id, lover_id| reviewer_by_review[ink_review_id] == lover_id }
          .map(&:first)
          .tally
      end
  end

  def catalogue_edits
    @catalogue_edits ||=
      YearInReview::HumanEdits.new(
        from: window.times.begin,
        to: window.times.end,
        user_ids:
      ).counts_by_user
  end

  def empty_catalogue_edits
    YearInReview::HumanEdits::KEYS.index_with(0)
  end

  def first_on_fpc_values(user_id)
    inks = first_inks.fetch(user_id, [])
    {
      inks: inks.map { |ink| ink.except(:user_id, :members) },
      members_since: inks.flat_map { |ink| ink[:members].to_a }.uniq.size
    }
  end

  def first_inks
    @first_inks ||=
      begin
        inks = CollectedInk.arel_table
        macro_cluster_id = MicroCluster.arel_table[:macro_cluster_id]
        candidates = self.class.first_clustered_inks.where(created_at: window.times)
        candidates = candidates.where(user_id: user_ids) if user_ids
        firsts =
          candidates.order(:created_at, :id).pluck(
            inks[:user_id],
            inks[:id],
            macro_cluster_id,
            inks[:private]
          )
        members = later_members(firsts.map { |row| row[2] })
        firsts
          .map do |user_id, ink_id, cluster_id, private|
            others = members.fetch(cluster_id, Set.new) - [user_id]
            {
              user_id:,
              collected_ink_id: ink_id,
              macro_cluster_id: cluster_id,
              private: private == true,
              members: others,
              members_since: others.size
            }
          end
          .group_by { |ink| ink[:user_id] }
      end
  end

  def clustered_inks = self.class.clustered_inks

  def later_members(cluster_ids)
    return {} if cluster_ids.empty?

    macro_cluster_id = MicroCluster.arel_table[:macro_cluster_id]
    clustered_inks
      .where(micro_clusters: { macro_cluster_id: cluster_ids })
      .where(created_at: ...window.times.end)
      .distinct
      .pluck(macro_cluster_id, CollectedInk.arel_table[:user_id])
      .each_with_object(Hash.new { |hash, key| hash[key] = Set.new }) do |(cluster_id, member), all|
        all[cluster_id] << member
      end
  end

  def clustered_macro_cluster_id
    micro_clusters = MicroCluster.arel_table
    Arel::Nodes::Case
      .new
      .when(micro_clusters[:ignored].is_distinct_from(true))
      .then(micro_clusters[:macro_cluster_id])
  end

  def row_of(*columns)
    Arel::Nodes::NamedFunction.new("ROW", columns)
  end
end
