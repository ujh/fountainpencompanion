class YearInReview::Cards
  AUDIENCES = %i[owner share].freeze
  MILESTONES = [10, 25, 50, 100, 250, 500, 1000].freeze
  FAVOURITE_MIN_FILLS = 3
  FAVOURITE_MIN_COUNT = 2
  WRITING_MIN_DAYS = 10
  TOP_BRAND_MIN_INKS = 3
  SWATCHES = 48
  TOP_FAMILIES = 3
  FIRST_ON_FPC_EXAMPLES = 3
  NIB_GRADES = {
    "UEF" => "extra_fine",
    "EEF" => "extra_fine",
    "EF" => "extra_fine",
    "F" => "fine",
    "MF" => "medium",
    "M" => "medium",
    "B" => "broad",
    "BB" => "extra_broad",
    "BBB" => "extra_broad",
    "C" => "special"
  }.freeze
  NIB_WIDTHS = {
    1 => "extra_fine",
    2 => "extra_fine",
    3 => "fine",
    4 => "medium",
    5 => "broad"
  }.freeze
  NIB_MIX_ORDER = %w[extra_fine fine medium broad extra_broad special].freeze
  NOT_CONTENT = %w[intro contributor].freeze

  attr_accessor :activity, :snapshot, :cohort, :window, :audience

  def initialize(activity:, snapshot:, cohort:, audience:)
    raise ArgumentError, "Unknown audience: #{audience}" unless AUDIENCES.include?(audience)

    self.activity = activity
    self.snapshot = snapshot
    self.cohort = cohort
    self.window = snapshot.window
    self.audience = audience
  end

  def perform
    {
      your_year: [
        intro,
        days_with_ink,
        fills,
        favourites,
        writing_days,
        finished_and_retired,
        suggester
      ].compact,
      collection: collection_cards.compact,
      contributions: [reviews, catalogue, first_on_fpc, loves_and_reports, contributor].compact,
      rankings:
    }
  end

  def self.content_count(sections)
    sections
      .values_at(:your_year, :collection, :contributions)
      .flatten
      .count { |card| NOT_CONTENT.exclude?(card[:type]) }
  end

  def favourite_pen
    busiest_pen || newest_pen
  end

  private

  def share? = audience == :share

  def visible?(ink) = !share? || ink.public?

  def card(type, **values) = { type: type.to_s, values: values.compact }

  def positive(**counts) = counts.select { |_, count| count.to_i.positive? }

  def new_member? = activity[:new_member]

  # Your year

  def intro
    since = activity[:member_since]
    values = {
      member_since: since.year,
      member_year: window.year - since.year + 1,
      new_member: new_member?
    }
    if new_member?
      values[:joined_month] = since.month
      values[:new_members] = cohort.community.dig("numbers", "new_members", "count")
    end
    card(:intro, **values)
  end

  def days_with_ink
    return unless activity[:active_days].positive?

    card(:days_with_ink, days: activity[:active_days], by_month: activity[:active_days_by_month])
  end

  def fills
    return unless activity[:fills].positive?

    card(
      :fills,
      **positive(
        fills: activity[:fills],
        refills: activity[:refills],
        unique_pairs: activity[:unique_pairs],
        inks: activity[:distinct_inks_filled],
        pens: activity[:distinct_pens_filled]
      )
    )
  end

  def favourites
    return if activity[:fills] < FAVOURITE_MIN_FILLS

    ink = favourite_ink
    pen = busiest_pen unless share?
    ink = nil if ink && ink[:fills] < FAVOURITE_MIN_COUNT
    pen = nil if pen && pen[:fills] < FAVOURITE_MIN_COUNT
    card(:favourites, ink:, pen:) if ink || pen
  end

  def favourite_ink
    fills_by_ink =
      snapshot
        .fills
        .each_with_object(Hash.new(0)) do |((ink_id, _), count), all|
          ink = snapshot.ink(ink_id)
          all[ink] += count if ink && visible?(ink)
        end
    groups =
      fills_by_ink.group_by do |ink, _|
        ink.macro_cluster_id ? [:cluster, ink.macro_cluster_id] : [:ink, ink.id]
      end
    favourite =
      groups
        .values
        .map do |entries|
          representative, = entries.min_by { |ink, count| [-count, ink.id] }
          [representative, entries.sum(&:last)]
        end
        .min_by { |ink, count| [-count, ink.id] }
    ink_reference(favourite.first).merge(fills: favourite.last) if favourite
  end

  def busiest_pen
    return @busiest_pen if defined?(@busiest_pen)

    fills_by_pen =
      snapshot
        .fills
        .each_with_object(Hash.new(0)) { |((_, pen_id), count), all| all[pen_id] += count }
    pen_id, count = fills_by_pen.min_by { |id, fills| [-fills, id] }
    pen = snapshot.pen(pen_id) if pen_id
    @busiest_pen = (pen_reference(pen).merge(fills: count) if pen)
  end

  def newest_pen
    pen = snapshot.collection_pens.max_by { |item| [item.created_at, item.id] }
    pen_reference(pen) if pen
  end

  def writing_days
    return if activity[:usage_days] < WRITING_MIN_DAYS

    card(
      :writing_days,
      days: activity[:usage_days],
      longest_streak: activity[:longest_usage_streak],
      records: activity[:usage_records],
      top_pairing:
    )
  end

  def top_pairing
    pairing = activity[:top_pairing]
    pairing = snapshot.public_top_pairing unless pairing && visible_ink(pairing)
    ink = visible_ink(pairing) if pairing
    return unless ink

    pen = snapshot.pen(pairing[:collected_pen_id])
    {
      ink: ink_reference(ink),
      pen: (pen_reference(pen) if pen && !share?),
      days: pairing[:days]
    }.compact
  end

  def visible_ink(pairing)
    ink = snapshot.ink(pairing[:collected_ink_id])
    ink if ink && visible?(ink)
  end

  def finished_and_retired
    archived = activity[:inks_archived]
    values =
      positive(
        samples_finished: archived["sample"],
        bottles_retired: archived["bottle"],
        other_inks_retired: archived.except("sample", "bottle").values.sum,
        pens_rehomed: activity[:pens_archived],
        pens_cleaned: activity[:pens_cleaned]
      )
    card(:finished_and_retired, **values) if values.any?
  end

  def suggester
    card(:suggester, runs: activity[:suggester_runs]) if activity[:suggester_runs].positive?
  end

  # Collection

  def collection_cards
    [
      *(new_member? ? [catalogued_so_far] : [collection_at_year_end, added]),
      palette,
      top_brand,
      inks_in_community,
      pens,
      nib_mix,
      pens_in_community,
      still_with_you,
      milestone
    ]
  end

  def collection_at_year_end
    inks = snapshot.collection_inks
    pens = snapshot.collection_pens
    return if inks.empty? && pens.empty?

    card(
      :collection,
      **item_counts(
        inks.map(&:kind).tally.transform_keys { |kind| kind || YearInReview::Activity::OTHER_KIND },
        pens.size
      )
    )
  end

  def added
    values = added_counts
    card(:added, **values) if values.any?
  end

  def catalogued_so_far
    values = added_counts
    card(:catalogued_so_far, **values) if values.any?
  end

  def added_counts = item_counts(activity[:inks_added], activity[:pens_added])

  def item_counts(inks_by_kind, pen_count)
    {
      inks: inks_by_kind.values.sum,
      inks_by_kind: positive(**inks_by_kind.symbolize_keys),
      pens: pen_count
    }.select { |_, value| value.is_a?(Hash) ? value.any? : value.positive? }
  end

  def visible_collection_inks
    @visible_collection_inks ||= snapshot.collection_inks.select { |ink| visible?(ink) }
  end

  def palette
    coloured = visible_collection_inks.select(&:hex)
    return if coloured.empty?

    families = coloured.map { |ink| colour_profile(ink.hex).family }.tally
    card(
      :palette,
      swatches: swatches(coloured),
      families:
        families
          .sort_by { |family, count| [-count, ColorProfile::FAMILIES.index(family)] }
          .first(TOP_FAMILIES)
          .map do |family, count|
            { family:, share: YearInReview::Community.share(count, coloured.size) }
          end,
      family_count: families.size,
      coloured_inks: coloured.size
    )
  end

  def swatches(inks)
    sorted = inks.uniq(&:hex).sort_by { |ink| swatch_order(ink) }
    evenly(sorted, SWATCHES).map { |ink| { hex: ink.hex, collected_ink_id: ink.id } }
  end

  def evenly(items, count)
    return items if items.size <= count

    Array.new(count) { |index| items[index * items.size / count] }
  end

  def swatch_order(ink)
    hsl = Color::RGB.from_html(ink.hex).to_hsl
    [ColorProfile::FAMILIES.index(colour_profile(ink.hex).family), hsl.hue, hsl.lightness, ink.id]
  end

  def colour_profile(hex)
    (@colour_profiles ||= {})[hex] ||= ColorProfile.from_hex(hex)
  end

  def top_brand
    inks = visible_collection_inks
    groups = inks.group_by(&:brand_key)
    brand_inks = groups.values.max_by { |group| [group.size, -group.map(&:id).min] }
    return if brand_inks.nil? || brand_inks.size < TOP_BRAND_MIN_INKS

    representative = brand_inks.min_by(&:id)
    card(
      :top_brand,
      brand: brand_name(brand_inks),
      inks: brand_inks.size,
      total_inks: inks.size,
      brands: groups.size,
      collected_ink_id: representative.id,
      collected_ink_ids: (brand_inks.map(&:id).sort if share?)
    )
  end

  def brand_name(inks)
    inks.first.brand_cluster_name ||
      inks.map(&:brand_name).tally.min_by { |name, count| [-count, name] }.first
  end

  def inks_in_community
    inks = snapshot.collection_inks.select { |ink| ink.public? && ink.macro_cluster_id }
    return if inks.empty?

    by_cluster = inks.group_by(&:macro_cluster_id).transform_values { |group| group.min_by(&:id) }
    owners = snapshot.ink_owners(by_cluster.keys)
    entries =
      by_cluster.map do |cluster_id, ink|
        ink_reference(ink).merge(owners: owners.fetch(cluster_id, 1))
      end
    most_shared = entries.min_by { |entry| [-entry[:owners], entry[:macro_cluster_id]] }
    rarest = entries.min_by { |entry| [entry[:owners], entry[:macro_cluster_id]] }
    card(
      :inks_in_community,
      most_shared:,
      rarest: (rarest if entries.size > 1 && rarest != most_shared)
    )
  end

  def pen_only?
    snapshot.collection_inks.empty? && snapshot.collection_pens.any?
  end

  def pens
    pens = snapshot.collection_pens
    return if pens.empty?

    brands = pens.map { |pen| snapshot.pen_brand_id(pen) || pen.brand_key }.uniq
    values = { pens: pens.size, brands: brands.size }
    values[:nib_mix] = nib_counts unless pen_only? || nib_counts.empty?
    card(:pens, **values)
  end

  def nib_mix
    card(:nib_mix, nib_mix: nib_counts) if pen_only? && nib_counts.any?
  end

  def nib_counts
    @nib_counts ||=
      begin
        counts = snapshot.collection_pens.filter_map { |pen| nib_group(pen) }.tally
        NIB_MIX_ORDER.filter_map { |group| [group, counts[group]] if counts[group] }.to_h
      end
  end

  def nib_group(pen)
    profile = NibProfile.parse(pen.nib, brand: pen.brand, model: pen.model)
    return unless profile.fountain_pen?
    return "special" if profile.characters.intersect?(NibProfile::BROADISH_CHARACTERS)
    return NIB_GRADES[profile.grade] if NIB_GRADES.key?(profile.grade)

    NIB_WIDTHS.fetch(profile.width, ("extra_broad" if profile.width))
  end

  def pens_in_community
    return if share?

    pens = snapshot.collection_pens
    modelled = pens.select(&:pens_model_id).group_by(&:pens_model_id)
    if modelled.any?
      owners = snapshot.pen_model_owners(modelled.keys)
      entries =
        modelled.map do |model_id, group|
          pen = group.min_by(&:id)
          {
            name: pen.model_name,
            owners: owners.fetch(model_id, 1),
            kind: "model",
            pens_model_id: model_id,
            collected_pen_id: pen.id
          }
        end
      most_shared = entries.min_by { |entry| [-entry[:owners], entry[:pens_model_id]] }
      rarest = entries.min_by { |entry| [entry[:owners], entry[:pens_model_id]] }
      return(card(:pens_in_community, most_shared:, rarest: (rarest if rarest != most_shared)))
    end

    by_brand = pens.group_by { |pen| snapshot.pen_brand_id(pen) }.except(nil)
    return if by_brand.empty?

    owners = snapshot.pen_brand_owners(by_brand.keys)
    names = snapshot.pen_brand_names(by_brand.keys)
    brand_id, group = by_brand.min_by { |id, _| [-owners.fetch(id, 0), id] }
    return unless owners.fetch(brand_id, 0).positive?

    card(
      :pens_in_community,
      most_shared: {
        name: names[brand_id],
        owners: owners.fetch(brand_id),
        kind: "brand",
        pens_brand_id: brand_id,
        collected_pen_id: group.min_by(&:id).id
      }
    )
  end

  def still_with_you
    return if new_member?

    items =
      [
        *visible_collection_inks.map { |ink| [ink, "ink"] },
        *(snapshot.collection_pens.map { |pen| [pen, "pen"] } unless share?)
      ].select { |item, _| item.created_at < window.times.begin }
    item, kind = items.min_by { |entry, type| [entry.created_at, type, entry.id] }
    return unless item

    reference = kind == "ink" ? ink_reference(item) : pen_reference(item)
    card(:still_with_you, item: kind, since: item.created_at.utc.to_date, **reference)
  end

  def milestone
    return if new_member?

    inks = snapshot.added_before_cutoff(snapshot.inks).sort_by { |ink| [ink.created_at, ink.id] }
    before = inks.count { |ink| ink.created_at < window.times.begin }
    count = MILESTONES.select { |milestone| before < milestone && milestone <= inks.size }.max
    return unless count

    ink = inks[count - 1]
    card(:milestone, count:, ink: (ink_reference(ink) if visible?(ink)))
  end

  # Contributions

  def reviews
    values = activity[:reviews]
    return if values[:added].zero? && values[:submitted].zero?

    card(:reviews, **positive(**values))
  end

  def catalogue
    edits = activity[:catalogue_edits]
    return unless edits["all"].positive?

    card(
      :catalogue,
      **positive(
        **edits.except("all").symbolize_keys,
        items: edits["all"],
        reach: snapshot.catalogue_reach
      )
    )
  end

  def first_on_fpc
    values = activity[:first_on_fpc]
    return if values[:inks].empty?

    examples =
      values[:inks]
        .sort_by { |entry| [-entry[:members_since], entry[:collected_ink_id]] }
        .filter_map do |entry|
          ink = snapshot.ink(entry[:collected_ink_id])
          next unless ink && visible?(ink)

          ink_reference(ink).merge(positive(members_since: entry[:members_since]))
        end
        .first(FIRST_ON_FPC_EXAMPLES)
    card(
      :first_on_fpc,
      inks: values[:inks].size,
      **positive(members_since: values[:members_since]),
      examples: examples.presence
    )
  end

  def loves_and_reports
    values = positive(loves_given: activity[:loves_given], error_reports: activity[:error_reports])
    card(:loves_and_reports, **values) if values.any?
  end

  def contributor
    return unless YearInReview::Community.contributor?(activity)

    members = cohort.community.dig("built_by_the_community", "contributors", "members")
    card(:contributor, members:) if members.to_i.positive?
  end

  # Rankings

  def rankings
    YearInReview::BuildCohort::RANKED_METRICS.filter_map do |metric|
      bucket = cohort.ranking_bucket(metric, activity[metric])
      card(:ranking, metric: metric.to_s, bucket:) if bucket
    end
  end

  # References

  def ink_reference(ink)
    {
      name: ink.name,
      collected_ink_id: ink.id,
      macro_cluster_id: ink.macro_cluster_id,
      hex: ink.hex,
      private: (true if ink.private)
    }.compact
  end

  def pen_reference(pen)
    { name: pen.name, collected_pen_id: pen.id }
  end
end
