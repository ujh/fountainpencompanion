module SharedYearInReviewsHelper
  YEAR_IN_REVIEW_HEADLINE = [
    ["days_with_ink", "days", "day with ink", "days with ink"],
    %w[fills fills fill fills],
    ["fills", "inks", "different ink", "different inks"],
    ["writing_days", "days", "writing day", "writing days"],
    ["catalogued_so_far", "inks", "ink catalogued", "inks catalogued"],
    ["added", "inks", "ink added", "inks added"],
    ["collection", "inks", "ink in the collection", "inks in the collection"],
    ["reviews", "added", "review added", "reviews added"],
    ["first_on_fpc", "inks", "ink first on FPC", "inks first on FPC"],
    ["catalogue", "items", "ink page improved", "ink pages improved"]
  ].freeze

  YEAR_IN_REVIEW_SHARE_RANKINGS = {
    "fills" => "fills",
    "distinct_inks_filled" => "different inks",
    "usage_days" => "writing days"
  }.freeze

  YEAR_IN_REVIEW_SHARE_BADGES = {
    "reviews" => "Reviewer",
    "catalogue" => "Catalogue editor",
    "first_on_fpc" => "First on FPC",
    "loves_and_reports" => "Helping hand",
    "contributor" => "Community builder"
  }.freeze

  YEAR_IN_REVIEW_SVG_CHAR_WIDTH = 0.56

  YEAR_IN_REVIEW_CAPYBARA = Rails.public_path.join("images/capybara/capybara_square,w_200.png")

  YEAR_IN_REVIEW_SHARE_IMAGE_LABELS = { "landscape" => "image", "story" => "story image" }.freeze

  YEAR_IN_REVIEW_SVG_UNSAFE = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/

  def year_in_review_share_headline(share, limit: 3, without: [])
    YEAR_IN_REVIEW_HEADLINE
      .reject { |type, *| without.include?(type) }
      .filter_map do |type, key, one, many|
        count = share.card(type).to_h[key].to_i
        [number_with_delimiter(count), count == 1 ? one : many] if count.positive?
      end
      .first(limit)
  end

  def year_in_review_share_title(share)
    return "#{share.year} in ink, shared by #{share.name}" if share.name

    "#{share.year} in ink on Fountain Pen Companion"
  end

  def year_in_review_share_description(share)
    numbers = year_in_review_share_headline(share).map { |count, label| "#{count} #{label}" }
    return "A #{share.year} in ink on Fountain Pen Companion." if numbers.empty?

    "#{share.year} in ink on Fountain Pen Companion: #{year_in_review_sentence(numbers)}."
  end

  def year_in_review_share_text(share)
    numbers =
      year_in_review_share_headline(share, limit: 2).map { |count, label| "#{count} #{label}" }
    text = "My #{share.year} in ink on Fountain Pen Companion"
    numbers.any? ? "#{text}: #{year_in_review_sentence(numbers)}" : text
  end

  def year_in_review_share_links(share, url)
    text = year_in_review_share_text(share)
    {
      "X" => "https://twitter.com/intent/tweet?#{{ text:, url: }.to_query}",
      "Bluesky" => "https://bsky.app/intent/compose?#{{ text: "#{text} #{url}" }.to_query}",
      "Reddit" => "https://www.reddit.com/submit?#{{ url:, title: text }.to_query}"
    }
  end

  def year_in_review_share_images(recap)
    YEAR_IN_REVIEW_SHARE_IMAGE_LABELS.map do |size, label|
      {
        label:,
        src:
          shared_year_in_review_path(
            recap.share_token,
            format: :png,
            size: (size unless size == "landscape")
          ),
        filename: YearInReview::ShareImage.filename(recap.year, size)
      }
    end
  end

  def year_in_review_share_card_image(share)
    image = YearInReview::ShareImage.new(share, size: "landscape")
    stored = share.recap.share_image("landscape")
    src =
      if stored && stored["preview"] == image.digest
        stored["url"]
      else
        "data:image/svg+xml;base64,#{Base64.strict_encode64(image.svg)}"
      end
    image_tag(
      src,
      alt: year_in_review_share_description(share),
      width: YearInReview::ShareImage::SIZES.dig("landscape", :width),
      height: YearInReview::ShareImage::SIZES.dig("landscape", :height),
      class: "fpc-yir-share-image",
      data: {
        share: "image"
      }
    )
  end

  def year_in_review_share_og_image_url(recap)
    recap.share_image("landscape")&.fetch("url") || year_in_review_og_image_url
  end

  def year_in_review_share_ink(share)
    favourite = share.card("favourites").to_h["ink"]
    return "Most-filled ink", favourite if favourite

    pairing = share.card("writing_days").to_h.dig("top_pairing", "ink")
    ["Most-used ink", pairing] if pairing
  end

  def year_in_review_share_rankings(share)
    share
      .cards("ranking")
      .filter_map do |values|
        label = YEAR_IN_REVIEW_SHARE_RANKINGS[values["metric"]]
        bucket = values["bucket"].to_i
        "Top #{bucket}% for #{label}" if label && bucket.positive?
      end
  end

  def year_in_review_share_swatches(share, limit)
    hexes =
      Array(share.card("palette").to_h["swatches"]).filter_map do |swatch|
        year_in_review_svg_hex(swatch["hex"])
      end
    hexes.size > limit ? Array.new(limit) { |index| hexes[index * hexes.size / limit] } : hexes
  end

  def year_in_review_share_tenure(share)
    intro = share.card("intro").to_h
    return "First year on FPC" if intro["new_member"] == true

    since = intro["member_since"].to_i
    year = intro["member_year"].to_i
    "Member since #{since} · #{year.ordinalize} year on FPC" if since.positive? && year > 1
  end

  def year_in_review_share_added(share)
    added = share.card("added").to_h
    year_in_review_added(inks: added["inks"], pens: added["pens"])
  end

  def year_in_review_share_badges(share)
    YEAR_IN_REVIEW_SHARE_BADGES.filter_map { |type, label| label if share.card(type) }
  end

  def year_in_review_svg_text(text, length)
    year_in_review_svg_clean(text).truncate(length)
  end

  def year_in_review_svg_clean(text)
    text.to_s.gsub(YEAR_IN_REVIEW_SVG_UNSAFE, "").squish
  end

  def year_in_review_svg_lines(text, length, lines: 2)
    wrapped =
      year_in_review_svg_clean(text)
        .split
        .each_with_object([]) do |word, result|
          if result.any? && result.last.length + word.length < length
            result.last << " " << word
          else
            result << word.dup
          end
        end
    wrapped = wrapped.first(lines - 1) + [wrapped.drop(lines - 1).join(" ")] if wrapped.size > lines
    wrapped.map { |line| line.truncate(length) }
  end

  def year_in_review_svg_badges(labels, x:, y:, width:, font_size:, rows:)
    height = font_size * 2
    gap = font_size
    row = 0
    left = x
    labels.each_with_object([]) do |label, badges|
      badge_width =
        (label.length * font_size * YEAR_IN_REVIEW_SVG_CHAR_WIDTH + font_size * 2.1).round
      if left + badge_width > x + width
        row += 1
        left = x
      end
      break badges if row >= rows

      badges << { label:, x: left, y: y + row * (height + gap), width: badge_width, height: }
      left += badge_width + gap
    end
  end

  def self.capybara_data_uri
    @capybara_data_uri ||=
      "data:image/png;base64,#{Base64.strict_encode64(YEAR_IN_REVIEW_CAPYBARA.binread)}".freeze
  end

  def year_in_review_svg_capybara
    SharedYearInReviewsHelper.capybara_data_uri
  end

  def year_in_review_svg_hex(hex)
    hex if hex.is_a?(String) && hex.match?(/\A#\h{6}\z/)
  end
end
