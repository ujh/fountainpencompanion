class YearInReview::Tips
  SHOWN = 3
  MAX = 6
  TAGS_MIN_INKS = 20
  HIDDEN_COLUMNS_MIN_INKS = 20
  API_MIN_INKS = 100
  CSV_MIN_INKS = 50
  ARCHIVE_MIN_INKS = 10
  ARCHIVE_MIN_PENS = 5

  Counts = Data.define(:inks, :active_inks, :pens, :active_pens, :fills, :fills_in_year)

  Relevant =
    Data.define(:tips) do
      def shown = tips.first(SHOWN)

      def more = tips.drop(SHOWN)

      def empty_state? = tips.empty?
    end

  attr_accessor :window, :user_ids

  def self.arrange(tips)
    by_lane = tips.group_by(&:lane)
    rounds = by_lane.values.map(&:size).max || 0
    (0...rounds).flat_map do |round|
      YearInReview::Tip::LANES.filter_map { |lane| by_lane.fetch(lane, [])[round] }
    end
  end

  def self.still_relevant(user, stored)
    tips = Array(stored).filter_map { |hash| YearInReview::Tip.from_stored(hash) }
    stale = stale_tips(user, tips)
    Relevant.new(tips: arrange(tips - stale))
  end

  def self.stale_tips(user, tips)
    checked = tips.select { |tip| tip.check.present? }
    unknown = checked.reject { |tip| YearInReview::FeatureUse.checks.include?(tip.check) }
    by_attribute, by_query =
      (checked - unknown).partition do |tip|
        YearInReview::FeatureUse::ATTRIBUTE_CHECKS.key?(tip.check)
      end
    [
      *unknown,
      *by_attribute.select { |tip| YearInReview::FeatureUse.attribute_used?(tip.check, user) },
      *stale_by_query(user, by_query)
    ]
  end

  def self.stale_by_query(user, tips)
    return [] if tips.empty?

    nodes = tips.map { |tip| YearInReview::FeatureUse.stale(tip.check, user, tip.values) }
    flags = Array.wrap(User.unscoped.where(id: user.id).pick(*nodes))
    tips.zip(flags).select { |_tip, stale| stale != false }.map(&:first)
  end

  private_class_method :stale_tips, :stale_by_query

  def initialize(window:, user_ids: nil)
    self.window = window
    self.user_ids = user_ids
  end

  def perform
    eligible.transform_values { |tips| self.class.arrange(tips).first(MAX) }
  end

  def eligible
    ids.index_with { |user_id| tips_for(user_id) }
  end

  private

  def ids
    @ids ||= user_ids || YearInReview::Population.new(window:).perform
  end

  def tips_for(user_id)
    counts = counts_for(user_id)
    [*collection_tips(user_id, counts), *community_tips(user_id), *yours_tips(user_id, counts)]
  end

  def collection_tips(user_id, counts)
    [
      tip("add_pens", counts.inks.positive? && counts.pens.zero?),
      tip("add_inks", counts.pens.positive? && counts.inks.zero?),
      tip("first_fill", both_active?(counts) && counts.fills.zero?),
      usage_tip(user_id, counts),
      tip("clean_pen", counts.fills.positive? && unused?("cleans", user_id)),
      tip("refill", used?("cleans", user_id) && unused?("refills", user_id)),
      tip("suggester", both_active?(counts) && unused?("suggester", user_id)),
      tip(
        "tags",
        counts.active_inks >= TAGS_MIN_INKS && unused?("tags", user_id),
        inks: counts.active_inks
      ),
      tip("archive_inks", counts.inks >= ARCHIVE_MIN_INKS && unused?("archived_inks", user_id)),
      tip("archive_pens", counts.pens >= ARCHIVE_MIN_PENS && unused?("archived_pens", user_id))
    ].compact
  end

  def community_tips(user_id)
    [
      cluster_tip("write_description", "descriptions", user_id),
      cluster_tip("submit_review", "reviews", user_id),
      cluster_tip("fix_ink_data", "ink_data", user_id)
    ].compact
  end

  def yours_tips(user_id, counts)
    user = users.fetch(user_id)
    [
      tip("public_name", !YearInReview::FeatureUse.attribute_used?("public_name", user)),
      tip("love_reviews", unused?("loves", user_id)),
      tip("report_problem", unused?("error_reports", user_id)),
      tip("dashboard", !YearInReview::FeatureUse.attribute_used?("dashboard", user)),
      tip(
        "hidden_columns",
        counts.active_inks >= HIDDEN_COLUMNS_MIN_INKS &&
          !YearInReview::FeatureUse.attribute_used?("hidden_columns", user)
      ),
      tip("api", counts.active_inks >= API_MIN_INKS && unused?("api_tokens", user_id)),
      tip("csv_export", counts.active_inks >= CSV_MIN_INKS)
    ].compact
  end

  def tip(key, eligible, **values)
    YearInReview::Tip.build(key, values) if eligible
  end

  def both_active?(counts) = counts.active_inks.positive? && counts.active_pens.positive?

  def usage_tip(user_id, counts)
    return unless counts.fills_in_year.positive? && unused?("usage", user_id)

    tip("usage_logging", true, pen: latest_filled_pens.fetch(user_id), fills: counts.fills_in_year)
  end

  def cluster_tip(key, check, user_id)
    return if used?(check, user_id)

    cluster_id = picked_clusters(check)[user_id]
    return unless cluster_id

    cluster = clusters.fetch(cluster_id)
    tip(
      key,
      true,
      macro_cluster_id: cluster.id,
      brand_cluster_id: cluster.brand_cluster_id,
      ink: cluster.name,
      fills: cluster_fills.fetch([user_id, cluster.id], 0)
    )
  end

  def used?(check, user_id) = used_by(check).include?(user_id)

  def unused?(check, user_id) = !used?(check, user_id)

  def used_by(check)
    (@used_by ||= {})[check] ||= YearInReview::FeatureUse.users(check, ids)
  end

  def users
    @users ||= User.where(id: ids).select(:id, :name, :preferences).index_by(&:id)
  end

  def counts_for(user_id)
    ink_counts = inks_by_user.fetch(user_id, [0, 0])
    pen_counts = pens_by_user.fetch(user_id, [0, 0])
    fill_counts = fills_by_user.fetch(user_id, [0, 0])
    Counts.new(*ink_counts, *pen_counts, *fill_counts)
  end

  def inks_by_user
    @inks_by_user ||= active_counts(CollectedInk)
  end

  def pens_by_user
    @pens_by_user ||= active_counts(CollectedPen)
  end

  def active_counts(model)
    table = model.arel_table
    model
      .where(user_id: ids)
      .group(:user_id)
      .pluck(:user_id, count_all, count_all.filter(table[:archived_on].eq(nil)))
      .to_h { |user_id, *counts| [user_id, counts] }
  end

  def fills_by_user
    @fills_by_user ||=
      begin
        fills = CurrentlyInked.arel_table
        in_year = fills[:inked_on].gteq(window.year_start).and(fills[:inked_on].lt(window.cutoff))
        CurrentlyInked
          .where(user_id: ids)
          .group(:user_id)
          .pluck(:user_id, count_all, count_all.filter(in_year))
          .to_h { |user_id, *counts| [user_id, counts] }
      end
  end

  def latest_filled_pens
    @latest_filled_pens ||=
      begin
        pens = CollectedPen.arel_table
        CurrentlyInked
          .joins(:collected_pen)
          .where(user_id: ids, inked_on: window.dates)
          .order(inked_on: :desc, id: :desc)
          .pluck(CurrentlyInked.arel_table[:user_id], pens[:brand], pens[:model])
          .each_with_object({}) do |(user_id, *name), latest|
            latest[user_id] ||= name.compact_blank.join(" ")
          end
      end
  end

  def picked_clusters(check)
    (@picked_clusters ||= {})[check] ||= pick_clusters(check)
  end

  def pick_clusters(check)
    candidates = Hash.new { |hash, user_id| hash[user_id] = {} }
    active_clusters(check).each do |user_id, cluster_id, newest|
      candidates[user_id][cluster_id] = newest
    end
    if check == "ink_data"
      cluster_fills.each_key do |user_id, cluster_id|
        candidates[user_id][cluster_id] ||= nil if unused?(check, user_id)
      end
    end
    candidates.to_h do |user_id, newest_by_cluster|
      best, = newest_by_cluster.min_by { |cluster_id, newest| rank(user_id, cluster_id, newest) }
      [user_id, best]
    end
  end

  def rank(user_id, cluster_id, newest)
    [
      -cluster_fills.fetch([user_id, cluster_id], 0),
      newest ? -newest.to_f : Float::INFINITY,
      cluster_id
    ]
  end

  def active_clusters(check)
    user_id = CollectedInk.arel_table[:user_id]
    macro_cluster_id = MacroCluster.arel_table[:id]
    eligible_ids = ids.reject { |id| used?(check, id) }
    clustered_inks
      .where(user_id: eligible_ids, archived_on: nil)
      .merge(YearInReview::FeatureUse::CLUSTER_CHECKS.fetch(check).call)
      .group(user_id, macro_cluster_id)
      .pluck(
        user_id,
        macro_cluster_id,
        Arel::Nodes::Max.new([CollectedInk.arel_table[:created_at]])
      )
  end

  def cluster_fills
    @cluster_fills ||=
      begin
        fills = CurrentlyInked.arel_table
        macro_cluster_id = MacroCluster.arel_table[:id]
        CurrentlyInked
          .joins(collected_ink: { micro_cluster: :macro_cluster })
          .merge(linkable_clusters)
          .where(user_id: ids, inked_on: window.dates)
          .group(fills[:user_id], macro_cluster_id)
          .count
      end
  end

  def clustered_inks
    CollectedInk.joins(micro_cluster: :macro_cluster).merge(linkable_clusters)
  end

  def linkable_clusters
    MicroCluster.where(MicroCluster.arel_table[:ignored].is_distinct_from(true)).merge(
      MacroCluster.where.not(brand_cluster_id: nil)
    )
  end

  def clusters
    @clusters ||=
      MacroCluster.where(
        id:
          YearInReview::FeatureUse::CLUSTER_CHECKS.keys.flat_map do |check|
            picked_clusters(check).values
          end
      ).index_by(&:id)
  end

  def count_all = Arel::Nodes::Count.new([Arel.star])
end
