class YearInReview::ShareCard
  attr_accessor :recap

  def self.ink_ids(share_data)
    sections = share_data.to_h["sections"]
    return [] unless sections.is_a?(Hash)

    ids = sections.values.flat_map { |cards| Array(cards).map { |card| card_ink_ids(card) } }
    ids.flatten.select { |id| id.is_a?(Integer) }.uniq
  end

  def self.card_ink_ids(card)
    card.is_a?(Hash) ? value_ink_ids(card["values"].to_h) : []
  end

  def self.value_ink_ids(value)
    case value
    when Hash
      [
        value["collected_ink_id"],
        *Array(value["collected_ink_ids"]),
        *value.except("collected_ink_id", "collected_ink_ids").values.flat_map { value_ink_ids(_1) }
      ]
    when Array
      value.flat_map { |entry| value_ink_ids(entry) }
    else
      []
    end
  end

  def initialize(recap)
    self.recap = recap
  end

  def year = recap.year

  def cohort = recap.cohort

  def show_pen? = recap.share_options.to_h.fetch("pen", true) == true

  def show_name? = recap.share_options.to_h["name"] == true

  def name
    recap.user.public_name if show_name?
  end

  def avatar?
    show_name? && !recap.user.private?
  end

  def favourite_pen
    pen = recap.share_data["favourite_pen"]
    pen if show_pen? && pen.is_a?(Hash) && pen["name"].present?
  end

  def data
    { "year" => year, "sections" => sections }
  end

  def sections
    @sections ||=
      stored_sections.transform_values do |cards|
        cards.filter_map do |card|
          values = redact(card["type"], card["values"].to_h)
          { "type" => card["type"], "values" => values } if values.present?
        end
      end
  end

  def card(type)
    sections.values.flatten.find { |entry| entry["type"] == type }&.fetch("values")
  end

  def cards(type)
    sections.values.flatten.select { |entry| entry["type"] == type }.map { |entry| entry["values"] }
  end

  private

  def stored_sections
    sections = recap.share_data.to_h["sections"]
    return {} unless sections.is_a?(Hash)

    sections = sections.except("rankings") unless recap.user.year_in_review_rankings?
    sections.transform_values { |cards| Array(cards).select { |card| card.is_a?(Hash) } }
  end

  def redact(type, values)
    case type
    when "favourites"
      only_public(values.except("pen"), "ink")
    when "milestone"
      only_public(values, "ink")
    when "inks_in_community"
      only_public(values, "most_shared", "rarest")
    when "writing_days"
      redact_pairing(values)
    when "top_brand"
      values if public_brand?(values)
    when "still_with_you"
      values if values["item"] == "ink" && public_ink?(values)
    when "palette"
      only_public_entries(values, "swatches")
    when "first_on_fpc"
      only_public_entries(values, "examples")
    when "pens_in_community"
      nil
    else
      values
    end
  end

  def redact_pairing(values)
    pairing = values["top_pairing"]
    return values unless pairing

    pairing = pairing.to_h.except("pen")
    if public_ink?(pairing["ink"])
      values.merge("top_pairing" => pairing)
    else
      values.except("top_pairing")
    end
  end

  def only_public(values, *keys)
    values.reject { |key, reference| keys.include?(key) && !public_ink?(reference) }
  end

  def only_public_entries(values, key)
    entries = Array(values[key]).select { |entry| public_ink?(entry) }
    entries.any? ? values.merge(key => entries) : values.except(key)
  end

  def public_ink?(reference)
    reference.is_a?(Hash) && public_ink_ids.include?(reference["collected_ink_id"])
  end

  def public_brand?(values)
    return public_ink?(values) unless values.key?("collected_ink_ids")

    ids = values["collected_ink_ids"]
    ids.is_a?(Array) && ids.any? && public_ink?(values) && ids.all? { public_ink_ids.include?(_1) }
  end

  def public_ink_ids
    @public_ink_ids ||=
      begin
        ids = stored_sections.values.flatten.flat_map { |card| self.class.card_ink_ids(card) }
        ids = ids.select { |id| id.is_a?(Integer) }.uniq
        if ids.any?
          CollectedInk.where(id: ids, user_id: recap.user_id, private: false).pluck(:id).to_set
        else
          Set.new
        end
      end
  end
end
