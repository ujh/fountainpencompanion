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
end
