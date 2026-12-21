class YearInReview::Community
  THRESHOLDS = { named_item: 20, breakout_owners: 25, aggregate: 10, day_level: 50 }.freeze
  TOP_INKS = 10
  SWATCHES = 12
  BREAKOUTS = 10
  RISING_INKS = 10
  EARLIER_MEMBERS_OF_NEW_INK = 5
  LINE_FOLD_MIN = 3
  TOP_BRANDS = 10
  BIG_BRANDS = 10
  TOP_PENS = 10
  LINE_NUMBER = /\s*#\d+\z/
  ISO_WEEKDAYS = (1..7).to_h { |day| [day, Date::DAYNAMES[day % 7]] }.freeze

  attr_accessor :window, :activity

  class << self
    def public_clustered_fills(fills)
      fills
        .joins(collected_ink: { micro_cluster: :macro_cluster })
        .where(collected_inks: { private: false })
        .where(MicroCluster.arel_table[:ignored].is_distinct_from(true))
    end

    def colour_families(fills, min_members:)
      families = Hash.new { |hash, key| hash[key] = { fills: 0, members: Set.new } }
      colour_rows(fills).each do |family, user_id, count|
        families[family][:fills] += count
        families[family][:members] << user_id
      end
      total = families.values.sum { |family| family[:fills] }
      families
        .select { |_, family| family[:members].size >= min_members }
        .map do |name, family|
          {
            family: name,
            share: share(family[:fills], total),
            fills: family[:fills],
            members: family[:members].size
          }
        end
        .sort_by { |family| [-family[:fills], family[:family]] }
    end

    def contributor?(row)
      [
        row[:reviews][:submitted],
        row[:catalogue_edits]["all"],
        row[:loves_given],
        row[:error_reports]
      ].any?(&:positive?)
    end

    def share(part, total)
      return 0.0 if total.zero?

      (part.to_f / total).round(4)
    end

    private

    def colour_rows(fills)
      inks = CollectedInk.arel_table
      user_id = CurrentlyInked.arel_table[:user_id]
      families = {}
      columns = [inks[:color], inks[:cluster_color], user_id]
      public_clustered_fills(fills)
        .group(*columns)
        .pluck(*columns, Arel::Nodes::Count.new([Arel.star]))
        .filter_map do |color, cluster_color, member, count|
          hex =
            [color, cluster_color].find do |value|
              value.to_s.strip.match?(ColorProfile::HEX_FORMAT)
            end
          next unless hex

          [families[hex] ||= ColorProfile.from_hex(hex).family, member, count]
        end
    end
  end

  def initialize(window:, activity:)
    self.window = window
    self.activity = activity
  end

  def perform
    {
      hero:,
      numbers:,
      top_inks: ranked_inks.first(TOP_INKS),
      most_added_inks:,
      breakout_inks:,
      rising_inks:,
      colours: {
        families: colour_families,
        swatches:
          ranked_inks.first(SWATCHES).map { |ink| ink.slice(:name, :hex, :macro_cluster_id) }
      },
      brands: { top: top_brands, long_tail: long_tail }.compact,
      pens: pens,
      rhythm: rhythm,
      built_by_the_community:
    }
  end

  private

  def threshold(name) = THRESHOLDS.fetch(name)

  def population
    @population ||= YearInReview::Population.new(window:)
  end

  def fills_relation = population.events[:fills].relation

  def fills_table = CurrentlyInked.arel_table

  def macro_cluster_id = MicroCluster.arel_table[:macro_cluster_id]

  def brand_cluster_id = MacroCluster.arel_table[:brand_cluster_id]

  def count_all = Arel::Nodes::Count.new([Arel.star])

  def members_of(column = fills_table[:user_id]) = Arel::Nodes::Count.new([column], true)

  def public_clustered_fills = self.class.public_clustered_fills(fills_relation)

  def stat(&value)
    values = activity.values.map(&value)
    count = values.sum
    members = values.count(&:positive?)
    { count:, members: } if members >= threshold(:aggregate)
  end

  def numbers
    @numbers ||= {
      fills: stat { |row| row[:fills] },
      usage_records: stat { |row| row[:usage_records] },
      inks_added: stat { |row| row[:inks_added].values.sum },
      pens_added: stat { |row| row[:pens_added] },
      samples_finished: stat { |row| row[:inks_archived].fetch("sample", 0) },
      pens_rehomed: stat { |row| row[:pens_archived] },
      new_members: new_members
    }.compact
  end

  def new_members
    count = YearInReview::Population.base_users(window).where(created_at: window.times).count
    { count:, members: count } if count >= threshold(:aggregate)
  end

  def hero
    return {} if activity.size < threshold(:aggregate)

    fills = numbers[:fills]
    return { active_members: activity.size } unless fills

    inks, members = public_fill_counts
    {
      active_members: activity.size,
      fills: fills[:count],
      distinct_inks_filled: (inks if members >= threshold(:aggregate))
    }.compact
  end

  def public_fill_counts
    @public_fill_counts ||=
      public_clustered_fills.pluck(members_of(macro_cluster_id), members_of).first
  end

  def ranked_inks
    @ranked_inks ||=
      begin
        members = members_of
        rows =
          public_clustered_fills
            .group(macro_cluster_id)
            .having(members.gteq(threshold(:named_item)))
            .order(members.desc, count_all.desc, macro_cluster_id.asc)
            .limit([TOP_INKS, SWATCHES].max)
            .pluck(macro_cluster_id, members, count_all)
        clusters = MacroCluster.where(id: rows.map(&:first)).index_by(&:id)
        rows.map do |id, member_count, fill_count|
          ink_entry(clusters.fetch(id)).merge(members: member_count, fills: fill_count)
        end
      end
  end

  def ink_entry(cluster)
    { name: cluster.name, hex: cluster.color.presence, macro_cluster_id: cluster.id }
  end

  def breakout_inks
    first_added = first_added_on
    owners = owners_by_cutoff(first_added.keys)
    clusters = MacroCluster.where(id: owners.keys).index_by(&:id)
    entries =
      owners.map do |id, owner_count|
        ink_entry(clusters.fetch(id)).merge(owners: owner_count, first_added_on: first_added[id])
      end
    fold_release_lines(entries, clusters)
      .sort_by { |entry| [-entry[:owners], entry[:name] || entry[:release_line]] }
      .first(BREAKOUTS)
  end

  def first_added_on
    @first_added_on ||=
      begin
        inks = CollectedInk.arel_table
        start = window.times.begin
        earlier = Arel::Nodes::Case.new.when(inks[:created_at].lt(start)).then(inks[:user_id])
        within = Arel::Nodes::Case.new.when(inks[:created_at].gteq(start)).then(inks[:created_at])
        earlier_members = Arel::Nodes::Count.new([earlier], true)
        first_at = Arel::Nodes::Min.new([within])
        YearInReview::Activity
          .clustered_inks
          .group(macro_cluster_id)
          .having(earlier_members.lt(EARLIER_MEMBERS_OF_NEW_INK))
          .having(first_at.lt(window.times.end))
          .pluck(macro_cluster_id, first_at)
          .to_h { |id, at| [id, at.utc.to_date] }
      end
  end

  def most_added_inks
    adders = members_of(CollectedInk.arel_table[:user_id])
    rows =
      public_additions(population)
        .group(macro_cluster_id)
        .having(adders.gteq(threshold(:named_item)))
        .order(adders.desc, macro_cluster_id.asc)
        .limit(TOP_INKS)
        .pluck(macro_cluster_id, adders)
    clusters = MacroCluster.where(id: rows.map(&:first)).index_by(&:id)
    rows.map { |id, count| ink_entry(clusters.fetch(id)).merge(members: count) }
  end

  def rising_inks
    current = adders_by_cluster(public_additions(population)).except(*first_added_on.keys)
    current = current.select { |_id, count| count >= threshold(:named_item) }
    return [] if current.empty?

    previous =
      adders_by_cluster(
        public_additions(previous_population).where(macro_cluster_id.in(current.keys))
      )
    rows =
      current
        .map { |id, count| [id, count, previous.fetch(id, 0)] }
        .select { |_id, count, before| count > before }
        .sort_by { |id, count, before| [before - count, -count, id] }
        .first(RISING_INKS)
    clusters = MacroCluster.where(id: rows.map(&:first)).index_by(&:id)
    rows.map do |id, count, before|
      ink_entry(clusters.fetch(id)).merge(members: count, previous_members: before)
    end
  end

  def adders_by_cluster(additions)
    additions
      .group(macro_cluster_id)
      .pluck(macro_cluster_id, members_of(CollectedInk.arel_table[:user_id]))
      .to_h
  end

  def public_additions(source)
    source.events[:inks_added]
      .relation
      .joins(micro_cluster: :macro_cluster)
      .where(private: false)
      .where(MicroCluster.arel_table[:ignored].is_distinct_from(true))
  end

  def previous_population
    YearInReview::Population.new(
      window: YearInReview::Window.new(year: window.year - 1, cutoff_on: window.cutoff.prev_year)
    )
  end

  def owners_by_cutoff(cluster_ids)
    return {} if cluster_ids.empty?

    owners = members_of(CollectedInk.arel_table[:user_id])
    YearInReview::Activity
      .clustered_inks
      .where(private: false, created_at: ...window.times.end)
      .where(user_id: YearInReview::Population.base_users(window).select(:id))
      .where(micro_clusters: { macro_cluster_id: cluster_ids })
      .group(macro_cluster_id)
      .having(owners.gteq(threshold(:breakout_owners)))
      .pluck(macro_cluster_id, owners)
      .to_h
  end

  def fold_release_lines(entries, clusters)
    entries
      .group_by { |entry| release_line(clusters.fetch(entry[:macro_cluster_id])) }
      .flat_map do |line, inks|
        next inks if line.nil? || inks.size < LINE_FOLD_MIN

        owners = inks.map { |ink| ink[:owners] }.sort
        [
          {
            release_line: line,
            ink_count: inks.size,
            owners: owners.last,
            median_owners: owners[owners.size / 2],
            hexes: inks.sort_by { |ink| -ink[:owners] }.filter_map { |ink| ink[:hex] },
            first_added_on: inks.map { |ink| ink[:first_added_on] }.min
          }
        ]
      end
  end

  def release_line(cluster)
    line = cluster.line_name.to_s.sub(LINE_NUMBER, "").strip
    "#{cluster.brand_name} #{line}" if line.present?
  end

  def colour_families
    self.class.colour_families(fills_relation, min_members: threshold(:aggregate))
  end

  def brand_rows
    @brand_rows ||=
      public_clustered_fills
        .group(brand_cluster_id)
        .pluck(brand_cluster_id, count_all, members_of)
        .map { |id, fills, members| { brand_cluster_id: id, fills:, members: } }
  end

  def clustered_fill_total
    @clustered_fill_total ||= brand_rows.sum { |row| row[:fills] }
  end

  def top_brands
    rows =
      brand_rows
        .select { |row| row[:brand_cluster_id] && row[:members] >= threshold(:named_item) }
        .sort_by { |row| [-row[:fills], -row[:members], row[:brand_cluster_id]] }
        .first(TOP_BRANDS)
    names = BrandCluster.where(id: rows.map { |row| row[:brand_cluster_id] }).pluck(:id, :name).to_h
    rows.map do |row|
      {
        name: names.fetch(row[:brand_cluster_id]),
        brand_cluster_id: row[:brand_cluster_id],
        fills: row[:fills],
        members: row[:members],
        share: share(row[:fills], clustered_fill_total)
      }
    end
  end

  def long_tail
    return if public_fill_counts.last < threshold(:aggregate)

    big = big_brand_ids.to_set
    outside = brand_rows.reject { |row| big.include?(row[:brand_cluster_id]) }
    {
      share: share(outside.sum { |row| row[:fills] }, clustered_fill_total),
      brands_filled: brand_rows.count { |row| row[:brand_cluster_id] }
    }
  end

  def big_brand_ids
    owners = members_of(CollectedInk.arel_table[:user_id])
    YearInReview::Activity
      .clustered_inks
      .joins(micro_cluster: :macro_cluster)
      .where(private: false, created_at: ...window.times.begin)
      .where(user_id: YearInReview::Population.base_users(window).select(:id))
      .where.not(macro_clusters: { brand_cluster_id: nil })
      .group(brand_cluster_id)
      .order(owners.desc, brand_cluster_id.asc)
      .limit(BIG_BRANDS)
      .pluck(brand_cluster_id)
  end

  def pens
    models = Pens::Model.arel_table
    members = members_of
    model_fills =
      fills_relation.joins(
        collected_pen: {
          pens_micro_cluster: {
            model_variant: {
              model_micro_cluster: :model
            }
          }
        }
      )
    rows =
      model_fills
        .group(models[:id])
        .having(members.gteq(threshold(:named_item)))
        .order(members.desc, count_all.desc, models[:id].asc)
        .limit(TOP_PENS)
        .pluck(models[:id], members, count_all)
    names = Pens::Model.where(id: rows.map(&:first)).index_by(&:id)
    {
      top_models:
        rows.map do |id, member_count, fill_count|
          {
            name: names.fetch(id).name,
            pens_model_id: id,
            members: member_count,
            fills: fill_count
          }
        end,
      model_coverage: (share(model_fills.count, numbers[:fills][:count]) if numbers[:fills])
    }.compact
  end

  def rhythm
    {
      fills: weekdays(fills_relation, fills_table[:inked_on], fills_table[:user_id]),
      usage:
        weekdays(
          population.events[:usage].relation,
          UsageRecord.arel_table[:used_on],
          fills_table[:user_id]
        ),
      first_of_month: first_of_month
    }.compact
  end

  def weekdays(relation, date, user_id)
    weekday = Arel::Nodes::Extract.new(date, "isodow")
    members = relation.pluck(members_of(user_id)).first
    return if members < threshold(:aggregate)

    counts = relation.group(weekday).count.transform_keys(&:to_i)

    total = counts.values.sum
    busiest = counts.max_by { |day, count| [count, -day] }.first
    {
      busiest: ISO_WEEKDAYS.fetch(busiest),
      shares: ISO_WEEKDAYS.to_h { |day, name| [name, share(counts.fetch(day, 0), total)] }
    }
  end

  def first_of_month
    fills = numbers[:fills]
    return unless fills

    day = Arel::Nodes::Extract.new(fills_table[:inked_on], "day")
    count, members = fills_relation.where(day.eq(1)).pluck(count_all, members_of).first
    return if members < threshold(:day_level)

    { share: share(count, fills[:count]), fills: count, members: }
  end

  def built_by_the_community
    {
      review_submissions: stat { |row| row[:reviews][:submitted] },
      approved_reviews: stat { |row| row[:reviews][:added] },
      first_reviews_of_an_ink: stat { |row| row[:reviews][:first_review_inks] },
      catalogue_edits: catalogue_edits.presence,
      first_on_fpc: stat { |row| row[:first_on_fpc][:inks].size },
      loves_given: stat { |row| row[:loves_given] },
      error_reports: stat { |row| row[:error_reports] },
      contributors: stat { |row| self.class.contributor?(row) ? 1 : 0 }
    }.compact
  end

  def catalogue_edits
    return {} if activity.empty?

    YearInReview::HumanEdits
      .new(from: window.times.begin, to: window.times.end, user_ids: activity.keys)
      .totals
      .select { |_, totals| totals["editors"] >= threshold(:aggregate) }
  end

  def share(part, total) = self.class.share(part, total)
end
