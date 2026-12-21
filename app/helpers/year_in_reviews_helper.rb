module YearInReviewsHelper
  def year_in_review_sentence(parts)
    parts.to_sentence(last_word_connector: " and ")
  end

  def year_in_review_added(inks:, pens:)
    { "ink" => inks.to_i, "pen" => pens.to_i }.filter_map do |word, count|
      "#{year_in_review_count(count, word)} added" if count.positive?
    end
  end

  def year_in_review_count(count, word, plural = nil)
    pluralize(number_with_delimiter(count), word, plural:)
  end

  def year_in_review_swatch_style(hex)
    "background-color: #{hex}" if hex.is_a?(String) && hex.match?(/\A#\h{6}\z/)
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
