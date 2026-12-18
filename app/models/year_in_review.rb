class YearInReview < ApplicationRecord
  belongs_to :user
  belongs_to :cohort,
             class_name: "YearInReviewCohort",
             foreign_key: :year_in_review_cohort_id,
             inverse_of: :year_in_reviews

  validates :year, presence: true, uniqueness: { scope: :user_id }
  validates :generated_at, presence: true
  validates :share_token, uniqueness: true, allow_nil: true
  validate :year_matches_cohort

  scope :released, -> { joins(:cohort).merge(YearInReviewCohort.released) }

  def self.visible_to(viewer)
    viewer&.admin? ? all : released
  end

  def self.owner_listed
    where(user_id: User.where(spam: false, bot: false, deletion_requested_at: nil).select(:id))
  end

  def self.find_shared!(token)
    eager_load(:cohort, :user).find_by!(share_token: token.to_s)
  end

  def self.share_image_keys
    where("share_images <> '{}'::jsonb")
      .pluck(:share_images)
      .flat_map { |images| stored_share_image_keys(images) }
  end

  def self.stored_share_image_keys_among(keys)
    key = Arel.sql("image.value ->> 'key'")
    joins("CROSS JOIN LATERAL jsonb_each(year_in_reviews.share_images) AS image")
      .where(key.in(keys))
      .distinct
      .pluck(key)
  end

  def self.delete_with_share_images
    keys = share_image_keys
    delete_all
    DeleteSpacesObjects.perform_async(keys) if keys.any?
  end

  def self.refresh_share_images(recaps)
    recaps
      .where.not(share_token: nil)
      .ids
      .each { |id| RefreshYearInReviewShareImages.perform_async(id) }
  end

  def self.refresh_share_images_showing(ink)
    where(user_id: ink.user_id)
      .where.not(share_token: nil)
      .pluck(:id, :share_data)
      .each do |id, share_data|
        if YearInReview::ShareCard.ink_ids(share_data).include?(ink.id)
          RefreshYearInReviewShareImages.perform_async(id)
        end
      end
  end

  def self.stored_share_image_keys(images)
    images.to_h.values.filter_map { |image| image["key"].presence if image.is_a?(Hash) }
  end

  def self.samples(per_profile:)
    position =
      Arel::Nodes::Over.new(
        Arel::Nodes::NamedFunction.new("row_number", []),
        Arel::Nodes::Window
          .new
          .partition(arel_table[:year_in_review_cohort_id], arel_table[:profile])
          .order(arel_table[:user_id])
      )
    ranked = select(:id, :year_in_review_cohort_id, :profile, :user_id, position.as("position"))
    from(ranked, table_name).where(Arel::Table.new(table_name)[:position].lteq(per_profile)).order(
      :year_in_review_cohort_id,
      :profile,
      :user_id
    )
  end

  def shared_with?(viewer)
    publicly_shared? && cohort.visible_to?(viewer)
  end

  def publicly_shared?
    share_token.present? && owner_listed?
  end

  def share_image(size)
    image = share_images.to_h[size]
    return unless share_token.present? && image.is_a?(Hash) && image["url"].present?

    image if image["key"].to_s.include?("/share/#{share_token}-")
  end

  def share_images_ready?
    YearInReview::ShareImage::SIZES.keys.all? { |size| share_image(size) }
  end

  private

  def owner_listed?
    !user.spam? && !user.bot? && user.deletion_requested_at.nil?
  end

  def year_matches_cohort
    return if cohort.nil? || cohort.year == year

    errors.add(:year, "must match the cohort's year")
  end
end
