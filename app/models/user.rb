class User < ApplicationRecord
  MAX_SAME_IP_24H = 4
  MAX_BLURB_LENGTH = 5_000
  MAX_PREFERENCES_BYTES = 10_000

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :database_authenticatable,
         :registerable,
         :confirmable,
         :recoverable,
         :rememberable,
         :trackable,
         :validatable,
         :magic_link_authenticatable

  has_many :authentication_tokens, dependent: :destroy
  has_many :currently_inkeds, dependent: :destroy
  has_many :collected_inks, dependent: :delete_all
  has_many :collected_pens, dependent: :delete_all
  has_many :usage_records, through: :currently_inkeds
  has_many :reading_statuses, dependent: :destroy
  has_many :ink_review_submissions, dependent: :destroy
  has_many :ink_review_loves, class_name: "InkReviewLove", dependent: :destroy
  has_many :error_reports, dependent: :delete_all
  has_many :leader_board_rows, dependent: :destroy
  has_many :agent_logs, as: :owner, dependent: :destroy
  has_many :year_in_reviews, dependent: :delete_all

  validates :name, length: { in: 1..100, allow_blank: true }
  validate :time_zone_valid
  validates :blurb,
            length: {
              maximum: MAX_BLURB_LENGTH
            },
            markdown_complexity: true,
            if: :blurb_changed?
  validate :preferences_size, if: :preferences_changed?

  before_save :check_if_we_should_skip_confirmation
  before_destroy :remember_year_in_review_share_image_keys, prepend: true
  after_destroy_commit :delete_year_in_review_share_images
  after_update_commit :refresh_year_in_review_share_images, if: :year_in_review_share_changed?

  YEAR_IN_REVIEW_SHARE_ATTRIBUTES = %w[name email spam bot deletion_requested_at].freeze

  def self.active
    where.not(confirmed_at: nil)
  end

  def self.public
    where.not(name: [nil, ""]).where(spam: false)
  end

  def self.bots
    where(bot: true)
  end

  def self.spammer
    where(spam: true)
  end

  def self.not_spam
    where(spam: false)
  end

  def self.to_review
    where(review_blurb: true)
  end

  def self.admins
    where(admin: true)
  end

  # Maps each Patreon member to the matching user (or nil), preferring a
  # linked patreon_user_id over a case-insensitive email match. Bulk-loads in
  # two queries so callers iterating many members avoid N+1s.
  def self.match_patreon_members(members)
    ids = members.filter_map(&:user_id).uniq
    emails = members.filter_map { |member| member.email&.downcase }.uniq
    by_id = where(patreon_user_id: ids).index_by(&:patreon_user_id)
    by_email = where("lower(email) IN (?)", emails).index_by { |user| user.email.downcase }
    members.index_with do |member|
      (member.user_id && by_id[member.user_id]) || (member.email && by_email[member.email.downcase])
    end
  end

  def active_for_authentication?
    super and !spam? and deletion_requested_at.nil?
  end

  def sign_up_ip=(value)
    ip_count = self.class.where("created_at > ?", 24.hours.ago).where(sign_up_ip: value).count
    if ip_count >= MAX_SAME_IP_24H
      self.bot = true
      self.bot_reason = "sign_up_ip_24h_timeframe"
    end
    super
  end

  # Recovery path for users wrongly flagged by the sign_up_ip_24h_timeframe
  # heuristic. Their initial confirmation email is suppressed by
  # `check_if_we_should_skip_confirmation`, but Devise's resend_confirmation
  # endpoint still delivers — so if a real human clicks the link we clear
  # the bot flag and the matching reason rather than leaving them in the
  # bot bucket forever.
  def after_confirmation
    update_columns(bot: false, bot_reason: nil)
  end

  def unread
    reading_statuses.unread.joins(:blog_post).merge(BlogPost.published).includes(:blog_post)
  end

  def public_inks
    collected_inks.where(private: false).active.order("brand_name, line_name, ink_name")
  end

  def public_count
    public_inks.count
  end

  def public_bottle_count
    public_inks.bottles.count
  end

  def public_sample_count
    public_inks.samples.count
  end

  def public_cartridge_count
    public_inks.cartridges.count
  end

  def public_name
    private? ? "Anonymous" : name
  end

  def brand_count
    collected_inks.group(:brand_name).size.size
  end

  def ink_count
    collected_inks.count
  end

  def bottle_count
    collected_inks.bottles.count
  end

  def sample_count
    collected_inks.samples.count
  end

  def cartridge_count
    collected_inks.cartridges.count
  end

  def private?
    name.blank?
  end

  def premium?
    patron? || admin?
  end

  def year_in_review_rankings?
    preferences.to_h["year_in_review_rankings"] != false
  end

  def profile_image_url(size:)
    hash = Digest::MD5.hexdigest(email.downcase)
    "https://www.gravatar.com/avatar/#{hash}.jpg?s=#{size}&d=identicon"
  end

  def collected_inks_for_select
    collected_inks.order("brand_name, line_name, ink_name")
  end

  def collected_pens_for_select
    collected_pens.order("brand, model, nib, color")
  end

  def active_collected_pens
    collected_pens.active
  end

  def archived_collected_pens
    collected_pens.archived
  end

  def active_collected_inks
    collected_inks.active
  end

  def inks_without_reviews?
    MacroCluster.without_review_of_user(self).count > 0
  end

  def brands_or_inks_without_description?
    BrandCluster.without_description_of_user(self).count > 0 or
      MacroCluster.without_description_of_user(self).count > 0
  end

  protected

  def send_devise_notification(notification, *)
    devise_mailer.send(notification, self, *).deliver_later
  end

  private

  attr_accessor :year_in_review_share_image_keys

  def remember_year_in_review_share_image_keys
    self.year_in_review_share_image_keys = year_in_reviews.share_image_keys
  end

  def delete_year_in_review_share_images
    keys = year_in_review_share_image_keys
    DeleteSpacesObjects.perform_async(keys) if keys.present?
  end

  def year_in_review_share_changed?
    YEAR_IN_REVIEW_SHARE_ATTRIBUTES.any? { |attribute| saved_change_to_attribute?(attribute) } ||
      (attribute_before_last_save(:preferences).to_h["year_in_review_rankings"] != false) !=
        year_in_review_rankings?
  end

  def refresh_year_in_review_share_images
    YearInReview.refresh_share_images(year_in_reviews)
  end

  def time_zone_valid
    return if time_zone.blank? || ActiveSupport::TimeZone[time_zone]

    errors.add(:time_zone, :invalid)
  end

  def preferences_size
    return if preferences.to_json.bytesize <= MAX_PREFERENCES_BYTES

    errors.add(:preferences, "are too large (maximum is #{MAX_PREFERENCES_BYTES} bytes)")
  end

  def check_if_we_should_skip_confirmation
    skip_confirmation_notification! if bot?
  end
end
