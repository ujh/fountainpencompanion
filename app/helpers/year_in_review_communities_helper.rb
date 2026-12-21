module YearInReviewCommunitiesHelper
  YEAR_IN_REVIEW_LINK_PATHS = {
    "macro_cluster_id" => :ink_path,
    "brand_cluster_id" => :brand_path,
    "pens_model_id" => :pen_model_path
  }.freeze

  YEAR_IN_REVIEW_FAMILY_COLOURS = {
    "red" => "#c0392b",
    "orange" => "#e67e22",
    "yellow" => "#f1c40f",
    "green" => "#2e8b57",
    "teal" => "#16a085",
    "blue" => "#1f5fbf",
    "purple" => "#7d3c98",
    "pink" => "#d35d90",
    "brown" => "#8b5a2b",
    "gray" => "#7f8c8d",
    "black" => "#1c1c1c"
  }.freeze

  YEAR_IN_REVIEW_HERO = {
    "active_members" => "members busy with ink",
    "fills" => "fills",
    "distinct_inks_filled" => "different inks filled"
  }.freeze

  YEAR_IN_REVIEW_NUMBERS = {
    "fills" => ["fills", "logged by %{members}"],
    "usage_records" => ["usage records", "from %{members} who track writing days"],
    "inks_added" => ["inks added", "by %{members}"],
    "pens_added" => ["pens added", "by %{members}"],
    "samples_finished" => ["samples finished", "by %{members}"],
    "pens_rehomed" => ["pens moved on", "by %{members}"],
    "new_members" => ["new members", nil]
  }.freeze

  YEAR_IN_REVIEW_CONTRIBUTIONS = {
    "contributors" =>
      "%{members} made FPC better: reviews, ink and brand pages, loves and problem reports",
    "review_submissions" => "%{count} review submissions from %{members}",
    "approved_reviews" => "%{count} reviews added to ink pages, submitted by %{members}",
    "first_reviews_of_an_ink" => "%{count} inks got their very first review",
    "first_on_fpc" => "%{count} inks were added to FPC for the first time, by %{members}",
    "loves_given" => "%{count} loves for helpful reviews, from %{members}",
    "error_reports" => "%{count} problems reported by %{members}"
  }.freeze

  YEAR_IN_REVIEW_CATALOGUE_EDITS = {
    "all" => "%{count} ink and brand pages improved by %{members}",
    "first_ink_descriptions" => "%{count} inks got their first description",
    "ink_descriptions" => "%{count} inks got a new or better description",
    "first_brand_descriptions" => "%{count} brands got their first description",
    "brand_descriptions" => "%{count} brands got a new or better description",
    "name_fixes" => "%{count} ink names fixed",
    "colour_cleanups" => "%{count} inks got their colours cleaned up"
  }.freeze

  YEAR_IN_REVIEW_TRENDS = {
    "members_active" => ["Members busy with ink", nil],
    "fills" => ["Fills", nil],
    "members_who_filled" => ["Members who filled a pen", nil],
    "usage_records" => ["Usage records", nil],
    "usage_writers" => ["Members who track writing days", nil],
    "brands_filled" => ["Ink brands filled", nil],
    "inks_added" => ["Inks added", nil],
    "pens_added" => ["Pens added", nil],
    "review_submissions" => ["Review submissions", nil],
    "approved_reviews" => ["Reviews added", nil],
    "catalogue_edits" => [
      "Ink and brand page edits",
      "Edits are only recorded since mid-2023, so 2023 is partial."
    ],
    "inks_first_on_fpc" => [
      "Inks new to FPC",
      "In FPC's first years the catalogue was nearly empty, so almost every ink added was new to " \
        "FPC: those years are inflated."
    ]
  }.freeze

  YEAR_IN_REVIEW_WEEKDAYS = %w[Monday Tuesday Wednesday Thursday Friday Saturday Sunday].freeze

  def year_in_review_link(item, key, link_ids)
    id = item[key]
    return item["name"] unless id && link_ids.fetch(key, Set.new).include?(id)

    link_to item["name"], public_send(YEAR_IN_REVIEW_LINK_PATHS.fetch(key), id)
  end

  def year_in_review_percent(share)
    number_to_percentage(share.to_f * 100, precision: 1, strip_insignificant_zeros: true)
  end

  def year_in_review_family_style(family)
    year_in_review_swatch_style(YEAR_IN_REVIEW_FAMILY_COLOURS[family])
  end

  def year_in_review_members(count)
    year_in_review_count(count, "member")
  end

  def year_in_review_stat_line(template, stat)
    return if stat.blank? || stat["count"].to_i.zero?

    format(
      template,
      count: number_with_delimiter(stat["count"]),
      members: year_in_review_members(stat["members"])
    )
  end

  def year_in_review_catalogue_lines(edits)
    YEAR_IN_REVIEW_CATALOGUE_EDITS.filter_map do |category, template|
      totals = edits.to_h[category].to_h
      next if totals["items"].to_i.zero?

      format(
        template,
        count: number_with_delimiter(totals["items"]),
        members: year_in_review_members(totals["editors"])
      )
    end
  end

  def year_in_review_hero_sentence(year, hero)
    hero = hero.to_h
    return if hero["active_members"].to_i.zero?

    sentence =
      "In #{year}, #{number_with_delimiter(hero["active_members"])} members were busy on FPC"
    if hero["fills"].to_i.positive?
      sentence += " and logged #{year_in_review_count(hero["fills"], "fill")}"
      if hero["distinct_inks_filled"].to_i.positive?
        sentence += " with #{year_in_review_count(hero["distinct_inks_filled"], "different ink")}"
      end
    end
    "#{sentence}."
  end

  def year_in_review_top_inks(community)
    inks = Array(community.to_h["top_inks"])
    return [] unless year_in_review_named_ink?(inks.first)

    inks.select { |ink| year_in_review_named_ink?(ink) }
  end

  def year_in_review_ink_of_the_year(community)
    year_in_review_top_inks(community).first
  end

  def year_in_review_breakout_ink(community)
    ink = Array(community.to_h["breakout_inks"]).first
    return unless ink.is_a?(Hash)

    name = ink["name"].presence || ink["release_line"].presence
    return unless name

    line = ink["release_line"].present?
    {
      "name" => name,
      "hex" => (ink["hex"] unless line),
      "macro_cluster_id" => (ink["macro_cluster_id"] unless line)
    }
  end

  def year_in_review_most_added_inks(community)
    Array(community.to_h["most_added_inks"]).select { |ink| year_in_review_named_ink?(ink) }
  end

  def year_in_review_rising_inks(community)
    Array(community.to_h["rising_inks"]).select { |ink| year_in_review_named_ink?(ink) }
  end

  def year_in_review_card_highlights(community)
    newcomer = year_in_review_breakout_ink(community)
    taken = [newcomer&.dig("macro_cluster_id")].compact
    most =
      year_in_review_most_added_inks(community).find do |ink|
        taken.exclude?(ink["macro_cluster_id"])
      end
    taken << most["macro_cluster_id"] if most
    climber =
      year_in_review_rising_inks(community).find { |ink| taken.exclude?(ink["macro_cluster_id"]) }
    { "most_added" => most, "climber" => climber, "newcomer" => newcomer }.compact
  end

  def year_in_review_card_added(numbers)
    inks, pens =
      numbers
        .to_h
        .values_at("inks_added", "pens_added")
        .map { |entry| entry["count"] if entry.is_a?(Hash) }
    year_in_review_added(inks:, pens:)
  end

  def year_in_review_community_description(cohort)
    community = cohort.community.to_h
    ink = year_in_review_ink_of_the_year(community)
    [
      year_in_review_hero_sentence(cohort.year, community["hero"]),
      ("Most filled ink: #{ink["name"]}." if ink),
      "The community's year in ink on Fountain Pen Companion."
    ].compact.join(" ")
  end

  def year_in_review_og_image_url
    "#{request.base_url}/images/year_in_review/community.png"
  end

  def year_in_review_community_og_image_url(cohort)
    cohort.community_image_url.presence || year_in_review_og_image_url
  end

  def year_in_review_card_stats(hero)
    hero = hero.to_h
    YEAR_IN_REVIEW_HERO.filter_map do |key, label|
      count = hero[key].to_i
      [number_with_delimiter(count), label] if count.positive?
    end
  end

  def year_in_review_card_families(colours)
    Array(colours.to_h["families"]).select do |family|
      family.is_a?(Hash) && YEAR_IN_REVIEW_FAMILY_COLOURS.key?(family["family"]) &&
        family["share"].to_f.positive?
    end
  end

  def year_in_review_family_strip(families, width)
    total = families.sum { |family| family["share"].to_f }
    left = 0.0
    families.map do |family|
      span = width * family["share"].to_f / total
      strip = [left.round(2), span.round(2) + 0.5, YEAR_IN_REVIEW_FAMILY_COLOURS[family["family"]]]
      left += span
      strip
    end
  end

  def year_in_review_trend_bars(years, values)
    values = Array(values)
    highest = [values.compact.max.to_f, Float::EPSILON].max
    Array(years).each_with_index.map do |year, index|
      value = values[index]
      {
        year:,
        value:,
        height: value.nil? ? nil : [(value * 100.0 / highest).round, value.positive? ? 4 : 0].max
      }
    end
  end

  def year_in_review_trend_label(bars, percent: false)
    bars
      .map do |bar|
        value =
          if bar[:value].nil?
            "no data"
          elsif percent
            year_in_review_percent(bar[:value])
          else
            number_with_delimiter(bar[:value])
          end
        "#{bar[:year]}: #{value}"
      end
      .join(", ")
  end

  def year_in_review_trend_series(trends)
    series = trends.to_h["series"].to_h
    YEAR_IN_REVIEW_TRENDS.filter_map do |name, (title, caveat)|
      [name, title, caveat, series[name]] if series[name].is_a?(Array)
    end
  end

  def year_in_review_weekday_bars(shares)
    YEAR_IN_REVIEW_WEEKDAYS.filter_map { |day| [day, shares[day]] if shares.to_h.key?(day) }
  end

  private

  def year_in_review_named_ink?(ink)
    ink.is_a?(Hash) && ink["name"].present?
  end
end
