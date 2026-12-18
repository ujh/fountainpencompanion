module YearInReviewsHelper
  YEAR_IN_REVIEW_SECTIONS = {
    "your_year" => "Your year",
    "collection" => "Your collection",
    "contributions" => "Your contributions",
    "rankings" => "Rankings"
  }.freeze

  SHARED_YEAR_IN_REVIEW_SECTIONS = {
    "your_year" => "The year",
    "collection" => "The collection",
    "contributions" => "Contributions",
    "rankings" => "Rankings"
  }.freeze

  YEAR_IN_REVIEW_CARD_PARTIALS =
    %w[
      intro
      days_with_ink
      fills
      favourites
      writing_days
      finished_and_retired
      suggester
      collection
      added
      catalogued_so_far
      palette
      top_brand
      inks_in_community
      pens
      nib_mix
      pens_in_community
      still_with_you
      milestone
      reviews
      catalogue
      first_on_fpc
      loves_and_reports
      contributor
      ranking
    ].index_with { |type| "year_in_reviews/cards/#{type}" }.freeze

  YEAR_IN_REVIEW_INK_KINDS = {
    "bottle" => "bottle",
    "sample" => "sample",
    "cartridge" => "cartridge",
    "swab" => "swab",
    "other" => "other ink"
  }.freeze

  YEAR_IN_REVIEW_NIBS = {
    "extra_fine" => "Extra fine",
    "fine" => "Fine",
    "medium" => "Medium",
    "broad" => "Broad",
    "extra_broad" => "Extra broad",
    "special" => "Stubs, italics & co."
  }.freeze

  YEAR_IN_REVIEW_RANKINGS = {
    "fills" => ["who log fills", "for the number of fills"],
    "distinct_inks_filled" => ["who log fills", "for the number of different inks filled"],
    "usage_days" => ["who track writing days", "for the number of writing days"]
  }.freeze

  def year_in_review_sections(data, shared: false)
    sections = data.fetch("sections", {})
    titles = shared ? SHARED_YEAR_IN_REVIEW_SECTIONS : YEAR_IN_REVIEW_SECTIONS
    titles.filter_map do |key, title|
      cards = Array(sections[key]).select { |card| YEAR_IN_REVIEW_CARD_PARTIALS.key?(card["type"]) }
      [key, title, cards] if cards.any?
    end
  end

  def year_in_review_card_partial(card)
    YEAR_IN_REVIEW_CARD_PARTIALS.fetch(card["type"])
  end

  def year_in_review_sentence(parts)
    parts.to_sentence(last_word_connector: " and ")
  end

  def year_in_review_count(count, word, plural = nil)
    pluralize(number_with_delimiter(count), word, plural:)
  end

  def year_in_review_swatch_style(hex)
    "background-color: #{hex}" if hex.is_a?(String) && hex.match?(/\A#\h{6}\z/)
  end

  def year_in_review_month_bars(by_month)
    counts = Array(by_month).first(12).map(&:to_i)
    highest = [counts.max.to_i, 1].max
    counts.each_with_index.map do |count, index|
      {
        month: Date::ABBR_MONTHNAMES[index + 1],
        count:,
        height: count.zero? ? 0 : [(count * 100.0 / highest).round, 4].max
      }
    end
  end

  def year_in_review_ink_kinds(inks_by_kind)
    YEAR_IN_REVIEW_INK_KINDS.filter_map do |kind, word|
      count = inks_by_kind.to_h[kind].to_i
      year_in_review_count(count, word) if count.positive?
    end
  end

  def year_in_review_nib_mix(nib_mix)
    YEAR_IN_REVIEW_NIBS.filter_map do |group, label|
      count = nib_mix.to_h[group].to_i
      [label, count] if count.positive?
    end
  end

  def year_in_review_ranking(metric)
    YEAR_IN_REVIEW_RANKINGS[metric]
  end

  def year_in_review_firsts(first, total)
    first = first.to_i
    return if first.zero?
    if first == total.to_i
      return(total.to_i == 1 ? "the first one ever" : "all of them the first ever")
    end

    "#{number_with_delimiter(first)} #{first == 1 ? "was" : "were"} the first ever"
  end

  def year_in_review_collections(owners, shared: false)
    return(shared ? "only in this collection" : "only in your collection") if owners.to_i <= 1

    "in #{year_in_review_count(owners, "collection")}"
  end

  def year_in_review_share(share)
    number_to_percentage(share.to_f * 100, precision: 0)
  end

  def year_in_review_month(date)
    Date.parse(date.to_s).strftime("%B %Y")
  rescue Date::Error
    nil
  end

  def year_in_review_until(cohort)
    return "the end of #{cohort.year}" if cohort.cutoff_on >= Date.new(cohort.year + 1)

    (cohort.cutoff_on - 1).strftime("%-d %B %Y")
  end
end
