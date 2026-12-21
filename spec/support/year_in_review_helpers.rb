module YearInReviewHelpers
  include ActiveSupport::Testing::TimeHelpers

  def member(**attributes)
    create(:user, created_at: Time.utc(2020, 1, 1), **attributes)
  end

  def add_ink(user, at: Time.utc(2026, 6, 1), **attributes)
    create(:collected_ink, user:, created_at: at, **attributes)
  end

  def add_pen(user, at: Time.utc(2026, 6, 1), **attributes)
    create(:collected_pen, user:, created_at: at, **attributes)
  end

  def old_ink(user, **attributes)
    add_ink(user, at: Time.utc(2019, 1, 1), **attributes)
  end

  def old_pen(user, **attributes)
    add_pen(user, at: Time.utc(2019, 1, 1), **attributes)
  end

  def fill(user, on:, ink: old_ink(user), pen: old_pen(user), archived_on: nil)
    build(
      :currently_inked,
      user:,
      collected_ink: ink,
      collected_pen: pen,
      inked_on: on,
      archived_on:
    ).tap { |currently_inked| currently_inked.save!(validate: false) }
  end

  def use(currently_inked, on:)
    UsageRecord.new(currently_inked:, used_on: on).tap { |record| record.save!(validate: false) }
  end

  def submit_review(user, review: create(:ink_review), at: Time.utc(2026, 6, 1), **attributes)
    create(
      :ink_review_submission,
      user:,
      ink_review: review,
      macro_cluster: review.macro_cluster,
      url: "https://example.com/#{SecureRandom.hex(4)}",
      created_at: at,
      **attributes
    )
  end

  def edit_catalogue(user, record = create(:macro_cluster), at: Time.utc(2026, 6, 1), **attributes)
    attributes = { description: "Text #{SecureRandom.hex(4)}" } if attributes.empty?
    travel_to(at) { PaperTrail.request(whodunnit: user&.id&.to_s) { record.update!(**attributes) } }
  end

  def run_suggester(user, at: Time.utc(2026, 6, 1), **attributes)
    create(
      :agent_log,
      name: YearInReview::Population::SUGGESTER,
      owner: user,
      created_at: at,
      **attributes
    )
  end

  def share_card_image(html)
    Nokogiri.HTML(html).at_css("img[data-share='image']")
  end

  def share_card_svg(html)
    src = share_card_image(html)["src"]
    Base64.strict_decode64(src.delete_prefix("data:image/svg+xml;base64,")).force_encoding(
      Encoding::UTF_8
    )
  end

  def share_card_svg_text(html)
    Nokogiri.XML(share_card_svg(html), &:strict).xpath("//text()").map(&:text).join(" ").squish
  end
end
