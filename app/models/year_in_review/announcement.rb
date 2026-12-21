class YearInReview::Announcement
  TOP_INKS = 5

  attr_accessor :cohort, :image_url

  def initialize(cohort, image_url:)
    self.cohort = cohort
    self.image_url = image_url
  end

  def title
    "FPC #{year} in ink: the community's Year in Review"
  end

  def body
    [
      intro,
      own_year,
      image,
      helpers.year_in_review_hero_sentence(year, community["hero"]),
      added,
      *inks,
      *colours,
      *contributions
    ].compact.join("\n\n") + "\n"
  end

  private

  def year = cohort.year

  def community = cohort.community.to_h

  def helpers = ApplicationController.helpers

  def image
    "![#{title}](#{image_url})" if image_url.present?
  end

  def intro
    "The Year in Review #{year} is here: a look back at the community's year in ink on " \
      "Fountain Pen Companion, and a recap of their own year for every member who was busy " \
      "with ink."
  end

  def added
    numbers = community["numbers"].to_h
    counts =
      { "inks_added" => "ink", "pens_added" => "pen" }.filter_map do |key, word|
        count = numbers[key].is_a?(Hash) ? numbers[key]["count"].to_i : 0
        helpers.year_in_review_count(count, word) if count.positive?
      end
    "Members added #{counts.to_sentence} to their collections." if counts.any?
  end

  def inks
    lists = [most_added, climbers, newcomers].compact
    return [] if lists.empty?

    [
      "## Inks of the year",
      "All three lists count the members who added an ink to their collection in #{year}.",
      *lists.flatten
    ]
  end

  def most_added
    inks = helpers.year_in_review_most_added_inks(community).first(TOP_INKS)
    return if inks.empty?

    [
      "### Most added",
      inks
        .map { |ink| "- #{markdown(ink["name"])}, added by #{members(ink["members"])}" }
        .join("\n")
    ]
  end

  def climbers
    inks = helpers.year_in_review_rising_inks(community).first(TOP_INKS)
    return if inks.empty?

    [
      "### Biggest climbers",
      "Inks already on FPC before #{year} that many more members added than in #{year - 1}:",
      inks
        .map do |ink|
          "- #{markdown(ink["name"])}: #{ink["previous_members"].to_i} → #{members(ink["members"])}"
        end
        .join("\n")
    ]
  end

  def newcomers
    inks = Array(community["breakout_inks"]).select { |ink| ink.is_a?(Hash) }
    lines = inks.filter_map { |ink| newcomer_line(ink) }.first(TOP_INKS)
    return if lines.empty?

    ["### Best newcomers", "Inks new to FPC in #{year}:", lines.join("\n")]
  end

  def newcomer_line(ink)
    if ink["release_line"].present?
      "- #{markdown(ink["release_line"])}: #{helpers.year_in_review_count(ink["ink_count"], "ink")}, " \
        "each added by about #{members(ink["median_owners"])}"
    elsif ink["name"].present?
      "- #{markdown(ink["name"])}, added by #{members(ink["owners"])}"
    end
  end

  def members(count) = helpers.year_in_review_members(count)

  def colours
    family = helpers.year_in_review_card_families(community["colours"]).first
    return [] unless family

    [
      "## Colours",
      "#{family["family"].capitalize} was the leading colour family, with " \
        "#{helpers.year_in_review_percent(family["share"])} of fills.",
      (colour_strip if image_url.present?)
    ].compact
  end

  def colour_strip
    "The strip across the top of the image shows every colour family, each as wide as its " \
      "share of fills."
  end

  def contributions
    built = community["built_by_the_community"].to_h
    lines =
      YearInReviewCommunitiesHelper::YEAR_IN_REVIEW_CONTRIBUTIONS.filter_map do |key, template|
        helpers.year_in_review_stat_line(template, built[key].to_h)
      end
    lines += helpers.year_in_review_catalogue_lines(built["catalogue_edits"]).first(1)
    return [] if lines.empty?

    [
      "## Built by the community",
      lines.map { |line| "- #{line}" }.join("\n"),
      "FPC's ink pages, reviews and corrections come from its members. Thank you!"
    ]
  end

  def own_year
    "**[See your own #{year} in ink](#{url_helpers.year_in_review_url(year, **url_options)})** " \
      "and share it with a link of your own."
  end

  def markdown(text)
    FpcFormatter.escape_markdown(text)
  end

  def url_helpers = Rails.application.routes.url_helpers

  def url_options
    options = Rails.application.config.action_mailer.default_url_options.to_h
    Rails.application.config.force_ssl ? options.merge(protocol: "https") : options
  end
end
