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
      image,
      helpers.year_in_review_hero_sentence(year, community["hero"]),
      added,
      *inks,
      *contributions,
      *own_year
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
    top = helpers.year_in_review_top_inks(community)
    family = helpers.year_in_review_card_families(community["colours"]).first
    highlights = highlight_lines
    return [] if top.empty? && family.nil? && highlights.empty?

    [
      "## Inks of the year",
      (highlights_intro if highlights.any?),
      *highlights,
      *ink_of_the_year(top),
      colour_family(family),
      (colour_strip if family && image_url.present?)
    ].compact
  end

  def highlights_intro
    "The inks on the image are counted by the members who added them to their collection in " \
      "#{year}:"
  end

  def highlight_lines
    picked = helpers.year_in_review_card_highlights(community)
    [
      (most_added(picked["most_added"]) if picked["most_added"]),
      (climber(picked["climber"]) if picked["climber"]),
      (newcomer if picked["newcomer"])
    ].compact
  end

  def most_added(ink)
    "**Most added: #{markdown(ink["name"])}**, added by " \
      "#{helpers.year_in_review_members(ink["members"])}."
  end

  def climber(ink)
    "**Biggest climber: #{markdown(ink["name"])}.** Already on FPC before #{year}, it was added by " \
      "#{helpers.year_in_review_members(ink["members"])} this year, up from " \
      "#{ink["previous_members"].to_i} in #{year - 1}: no other ink gained as many."
  end

  def newcomer
    ink = Array(community["breakout_inks"]).first
    if ink["release_line"].present?
      "**Best newcomer: #{markdown(ink["release_line"])}.** " \
        "#{helpers.year_in_review_count(ink["ink_count"], "ink")} of this line were new to FPC in " \
        "#{year}, each added by about #{helpers.year_in_review_members(ink["median_owners"])}."
    else
      month = helpers.year_in_review_month(ink["first_added_on"])
      "**Best newcomer: #{markdown(ink["name"])}.** New to FPC in #{month || year}, it was added " \
        "by #{helpers.year_in_review_members(ink["owners"])}: more than any other new ink."
    end
  end

  def ink_of_the_year(top)
    first, *rest = top.first(TOP_INKS)
    return [] unless first

    lines = [
      "Counted by fills instead, the most filled ink of #{year} is " \
        "**#{markdown(first["name"])}**#{filled_by(first)}."
    ]
    if rest.any?
      lines << "The rest of the top #{rest.size + 1}:"
      lines << rest.map { |ink| "- #{markdown(ink["name"])}#{filled_by(ink)}" }.join("\n")
    end
    lines
  end

  def filled_by(ink)
    ", filled by #{helpers.year_in_review_members(ink["members"])}" if ink["members"].to_i.positive?
  end

  def colour_family(family)
    return unless family

    "#{family["family"].capitalize} was the leading colour family, with " \
      "#{helpers.year_in_review_percent(family["share"])} of fills."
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
    [
      "## Your own year",
      "Every member who was busy with ink has a recap of their own year: " \
        "[see your #{year} in ink](#{url_helpers.year_in_review_url(year, **url_options)}). " \
        "Only you can see it, unless you share a card of it with a link of your own.",
      "The whole community's year, with the top inks, brands, pens and colours and how FPC " \
        "changed over the years: " \
        "[FPC #{year} in ink](#{url_helpers.year_in_review_community_url(year, **url_options)})."
    ]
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
