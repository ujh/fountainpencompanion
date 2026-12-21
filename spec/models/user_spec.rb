require "rails_helper"
require "active_record/testing/query_assertions"

describe User do
  include SlowMarkdownHelpers

  describe "blurb" do
    let(:user) { create(:user) }

    it "accepts 5,000 characters" do
      expect(user.update(blurb: "x" * 5_000)).to be(true)
    end

    it "rejects more than 5,000 characters" do
      expect(user.update(blurb: "x" * 5_001)).to be(false)
      expect(user.errors[:blurb]).to eq(["is too long (maximum is 5000 characters)"])
    end

    it "does not render an over-long blurb to check its complexity" do
      expect(FpcFormatter).not_to receive(:too_slow_to_render?)

      expect(user.update(blurb: "x" * 5_001)).to be(false)
    end

    it "rejects brackets nested more than five deep" do
      expect(user.update(blurb: "[[[[[[x]]]]]]")).to be(false)
      expect(user.errors[:blurb]).to eq(["has too many nested brackets"])
    end

    it "rejects a blurb that takes too long to render" do
      make_markdown_slow

      expect(user.update(blurb: SlowMarkdownHelpers::SLOW_MARKDOWN)).to be(false)
      expect(user.errors[:blurb]).to eq(["is too complex to display"])
    end

    it "accepts a normal blurb" do
      expect(user.update(blurb: "I *love* [Diamine](https://example.com) inks.")).to be(true)
    end

    it "keeps a user with an existing long, deeply nested blurb saveable" do
      user.update_column(:blurb, "[[[[[[x]]]]]] " + "x" * 25_000)

      expect(user.reload.update(spam: true)).to be(true)
    end
  end

  describe "preferences" do
    let(:user) { create(:user) }
    let(:preference_with_size) do
      ->(bytes) { { "dashboard_widgets" => "x" * (bytes - '{"dashboard_widgets":""}'.bytesize) } }
    end

    it "accepts preferences of 10,000 bytes" do
      expect(user.update(preferences: preference_with_size.call(10_000))).to be(true)
    end

    it "rejects preferences of more than 10,000 bytes" do
      expect(user.update(preferences: preference_with_size.call(10_001))).to be(false)
      expect(user.errors[:preferences]).to eq(["are too large (maximum is 10000 bytes)"])
    end

    it "keeps a user with existing over-large preferences saveable" do
      user.update_column(:preferences, preference_with_size.call(10_001))

      expect(user.reload.update(spam: true)).to be(true)
    end
  end

  describe "#unread" do
    let(:user) { create(:user) }

    it "lists the unread statuses of published posts only" do
      published = create(:blog_post, published_at: 1.day.ago)
      draft = create(:blog_post)
      read = create(:blog_post, published_at: 2.days.ago)
      dismissed = create(:blog_post, published_at: 3.days.ago)
      unread = user.reading_statuses.create!(blog_post: published)
      user.reading_statuses.create!(blog_post: draft)
      user.reading_statuses.create!(blog_post: read, read: true)
      user.reading_statuses.create!(blog_post: dismissed, dismissed: true)

      expect(user.unread).to eq([unread])
    end
  end

  describe "#year_in_review_rankings?" do
    it "is on unless the member turned it off" do
      expect(build(:user).year_in_review_rankings?).to be(true)
      expect(
        build(:user, preferences: { "year_in_review_rankings" => true })
      ).to be_year_in_review_rankings
      expect(build(:user, preferences: { "dashboard_widgets" => [] })).to be_year_in_review_rankings
      expect(
        build(:user, preferences: { "year_in_review_rankings" => false })
      ).not_to be_year_in_review_rankings
    end
  end

  describe "Year in Review share images" do
    include RSpec::Rails::MinitestAssertionAdapter
    include ActiveRecord::Assertions::QueryAssertions

    let(:user) { create(:user, name: "Ink Fan") }
    let!(:published) { create(:year_in_review, user:, share_token: "Tok3n") }

    before do
      create(:year_in_review, user:)
      create(:year_in_review, share_token: "Oth3r")
    end

    def refreshed
      RefreshYearInReviewShareImages.jobs.map { |job| job["args"] }
    end

    it "finds the member's published recaps with one query" do
      create(
        :year_in_review,
        user:,
        share_token: "S3cond",
        cohort: create(:year_in_review_cohort, year: 2024)
      )

      assert_queries_match(/year_in_reviews/, count: 1) { user.update!(name: "Ink Friend") }
      expect(refreshed.size).to eq(2)
    end

    {
      "name" => {
        name: "Ink Friend"
      },
      "email" => {
        email: "new@example.com"
      },
      "spam flag" => {
        spam: true
      },
      "bot flag" => {
        bot: true
      },
      "deletion request" => {
        deletion_requested_at: Time.current
      },
      "ranking choice" => {
        preferences: {
          "year_in_review_rankings" => false
        }
      }
    }.each do |what, attributes|
      it "renders the published recaps' images again when the #{what} changes" do
        user.skip_reconfirmation!
        user.update!(attributes)

        expect(refreshed).to eq([[published.id]])
      end
    end

    it "renders them again when the rankings are turned back on" do
      user.update!(preferences: { "year_in_review_rankings" => false })
      Sidekiq::Worker.clear_all

      user.update!(preferences: {})

      expect(refreshed).to eq([[published.id]])
    end

    it "leaves them alone for changes the share card does not show" do
      user.update!(
        blurb: "About me",
        time_zone: "Europe/Berlin",
        preferences: {
          "dashboard_widgets" => ["inks"],
          "year_in_review_rankings" => true
        }
      )
      user.update!(last_sign_in_at: Time.current)

      expect(refreshed).to be_empty
    end

    it "deletes the stored images when the account is deleted" do
      published.update!(
        share_images: {
          "landscape" => {
            "key" => "a.png",
            "url" => "https://cdn/a.png"
          },
          "story" => {
            "key" => "b.png",
            "url" => "https://cdn/b.png"
          }
        }
      )

      assert_queries_match(/FROM "year_in_reviews".* FOR UPDATE/, count: 1) { user.destroy! }

      expect(YearInReview.where(user_id: user.id)).to be_empty
      expect(DeleteSpacesObjects.jobs.sole["args"].sole).to contain_exactly("a.png", "b.png")
    end

    it "deletes nothing when no images are stored" do
      user.destroy!

      expect(DeleteSpacesObjects.jobs).to be_empty
    end
  end

  describe "#profile_image_url" do
    it "is the Gravatar of the lower-cased email with identicons as the default" do
      user = build(:user, email: "Ink.Fan@Example.com")

      expect(user.profile_image_url(size: 80)).to eq(
        "https://www.gravatar.com/avatar/#{Digest::MD5.hexdigest("ink.fan@example.com")}.jpg?s=80&d=identicon"
      )
    end
  end

  describe "time zone" do
    it "accepts IANA time zone identifiers" do
      expect(build(:user, time_zone: "America/Argentina/Buenos_Aires")).to be_valid
    end

    it "accepts Rails time zone names" do
      expect(build(:user, time_zone: "Eastern Time (US & Canada)")).to be_valid
    end

    it "rejects unknown time zones" do
      expect(build(:user, time_zone: "Not/AZone")).not_to be_valid
    end
  end

  describe "password length" do
    it "rejects passwords shorter than 8 characters" do
      expect(build(:user, password: "1234567")).not_to be_valid
    end

    it "accepts passwords of 8 characters" do
      expect(build(:user, password: "12345678")).to be_valid
    end
  end

  describe "#sign_up_ip=" do
    it "sets the ip field" do
      user = build(:user)
      user.sign_up_ip = "127.0.0.1"
      expect(user.sign_up_ip).to eq("127.0.0.1")
    end

    it "does not set the bot field" do
      user = build(:user)
      user.sign_up_ip = "127.0.0.1"
      expect(user.bot).to be false
    end

    it "marks as bot when too many signups by that IP in the last 24h" do
      create_list(:user, User::MAX_SAME_IP_24H, sign_up_ip: "123")
      user = build(:user, sign_up_ip: "123")
      expect(user.bot).to be true
    end

    it "correctly sets the bot reason when too many signups in 24h" do
      create_list(:user, User::MAX_SAME_IP_24H, sign_up_ip: "123")
      user = build(:user, sign_up_ip: "123")
      expect(user.bot_reason).to eq("sign_up_ip_24h_timeframe")
    end
  end

  describe "#active_for_authentication?" do
    it "returns true for confirmed users" do
      user = create(:user)
      expect(user).to be_active_for_authentication
    end

    it "returns true for confirmed users with bot field set to true" do
      user = create(:user, confirmed_at: 1.day.ago, bot: true)
      expect(user).to be_active_for_authentication
    end

    it "returns false for bots" do
      user = create(:user, confirmed_at: nil, bot: true)
      expect(user).not_to be_active_for_authentication
    end

    it "returns false when deletion_requested_at is set" do
      user = create(:user, deletion_requested_at: Time.current)
      expect(user).not_to be_active_for_authentication
    end
  end

  describe "#premium?" do
    it "is false for a regular user" do
      expect(build(:user)).not_to be_premium
    end

    it "is true for a patron" do
      expect(build(:user, patron: true)).to be_premium
    end

    it "is true for an admin" do
      expect(build(:user, admin: true)).to be_premium
    end
  end

  describe ".match_patreon_members" do
    def member(user_id: nil, email: nil)
      PatreonClient::Member.new(
        member_id: "m",
        user_id: user_id,
        email: email,
        status: "active_patron",
        amount_cents: 500
      )
    end

    it "matches by linked patreon_user_id first, even when the email differs" do
      user = create(:user, email: "fpc@example.com", patreon_user_id: "u1")
      m = member(user_id: "u1", email: "other@example.com")
      expect(described_class.match_patreon_members([m])).to eq(m => user)
    end

    it "falls back to a case-insensitive email match" do
      user = create(:user, email: "match@example.com")
      m = member(email: "Match@Example.com")
      expect(described_class.match_patreon_members([m])).to eq(m => user)
    end

    it "maps unmatched members to nil" do
      m = member(user_id: "nope", email: "nobody@example.com")
      expect(described_class.match_patreon_members([m])).to eq(m => nil)
    end

    it "resolves a mix of members in one pass" do
      by_email = create(:user, email: "a@example.com")
      by_id = create(:user, email: "b@example.com", patreon_user_id: "u2")
      members = [
        member(email: "a@example.com"),
        member(user_id: "u2", email: "x@example.com"),
        member(email: "missing@example.com")
      ]
      expect(described_class.match_patreon_members(members).values).to eq([by_email, by_id, nil])
    end
  end
end
