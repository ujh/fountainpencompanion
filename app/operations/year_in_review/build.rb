class YearInReview::Build
  SCHEMA_VERSION = 1
  WELCOME = "welcome".freeze
  WELCOME_BELOW_CARDS = 4

  attr_accessor :user, :cohort

  def initialize(user:, cohort:)
    self.user = user
    self.cohort = cohort
  end

  def perform
    values = attributes
    return unless values

    YearInReview.upsert(
      values.except(:cohort).merge(user_id: user.id, year_in_review_cohort_id: cohort.id),
      unique_by: %i[user_id year]
    )
    YearInReview.find_by!(user:, year: cohort.year)
  end

  def preview
    values = attributes
    YearInReview.new(user:, **values) if values
  end

  def attributes
    return unless activity

    owner_sections = cards(:owner).perform
    {
      cohort:,
      year: cohort.year,
      profile: profile(owner_sections),
      data: data(owner_sections),
      share_data: share_data,
      generated_at: Time.current
    }
  end

  private

  def window
    @window ||= YearInReview::Window.for_cohort(cohort)
  end

  def activity
    @activity ||= YearInReview::Activity.new(window:, user_ids: [user.id]).perform[user.id]
  end

  def snapshot
    @snapshot ||= YearInReview::Snapshot.new(user:, window:)
  end

  def tips
    YearInReview::Tips.new(window:, user_ids: [user.id]).perform.fetch(user.id)
  end

  def cards(audience)
    YearInReview::Cards.new(activity:, snapshot:, cohort:, audience:)
  end

  def data(sections)
    {
      schema_version: SCHEMA_VERSION,
      year: cohort.year,
      member_since: activity[:member_since],
      new_member: activity[:new_member],
      activity_profile: activity_profile,
      sections:,
      discover: tips
    }.as_json
  end

  def share_data
    share_cards = cards(:share)
    {
      schema_version: SCHEMA_VERSION,
      year: cohort.year,
      new_member: activity[:new_member],
      favourite_pen: share_cards.favourite_pen,
      sections: share_cards.perform
    }.compact.as_json
  end

  def profile(sections)
    return WELCOME if YearInReview::Cards.content_count(sections) < WELCOME_BELOW_CARDS

    activity_profile
  end

  def activity_profile
    if activity[:usage_days] >= YearInReview::Cards::WRITING_MIN_DAYS
      "P1"
    elsif activity[:fills] >= YearInReview::Cards::FAVOURITE_MIN_FILLS
      "P2"
    elsif [activity[:fills], activity[:pens_cleaned], activity[:usage_records]].any?(&:positive?)
      "P3"
    elsif adds.positive?
      activity[:new_member] ? "P4" : "P5"
    elsif (activity[:inks_archived].values.sum + activity[:pens_archived]).positive?
      "P6"
    else
      "P7"
    end
  end

  def adds = activity[:inks_added].values.sum + activity[:pens_added]
end
