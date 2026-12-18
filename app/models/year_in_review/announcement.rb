class YearInReview::Announcement
  TOP_INKS = 5
  MARKDOWN_ESCAPED = /([\\.*_+\-`()\[\]{}#!:|"'$=<>])/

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
      image,
      intro,
      helpers.year_in_review_hero_sentence(year, community["hero"]),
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

  def inks
    top = top_inks
    family = helpers.year_in_review_card_families(community["colours"]).first
    return [] if top.empty? && family.nil?

    ["## Ink of the year", *ink_of_the_year(top), colour_family(family)].compact
  end

  def top_inks
    Array(community["top_inks"]).select { |ink| ink.is_a?(Hash) && ink["name"].present? }
  end

  def ink_of_the_year(top)
    first, *rest = top.first(TOP_INKS)
    return [] unless first

    lines = ["The ink of the year is **#{markdown(first["name"])}**#{filled_by(first)}."]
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
    text.to_s.squish.gsub(MARKDOWN_ESCAPED) { "\\#{$1}" }
  end

  def url_helpers = Rails.application.routes.url_helpers

  def url_options
    options = Rails.application.config.action_mailer.default_url_options.to_h
    Rails.application.config.force_ssl ? options.merge(protocol: "https") : options
  end
end
