require "rails_helper"
require "active_record/testing/query_assertions"

describe YearInReview do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveRecord::Assertions::QueryAssertions

  it "is valid with a user, cohort, year and generation time" do
    expect(build(:year_in_review)).to be_valid
  end

  it "requires a user, cohort, year and generation time" do
    year_in_review = described_class.new

    expect(year_in_review).not_to be_valid
    expect(year_in_review.errors).to include(:user, :cohort, :year, :generated_at)
  end

  it "requires the year of its cohort" do
    cohort = create(:year_in_review_cohort, year: 2026)

    year_in_review = build(:year_in_review, cohort:, year: 2025)

    expect(year_in_review).not_to be_valid
    expect(year_in_review.errors).to include(:year)
  end

  it "allows one recap per user and year" do
    existing = create(:year_in_review)

    duplicate = build(:year_in_review, user: existing.user, cohort: existing.cohort)

    expect(duplicate).not_to be_valid
    expect(duplicate.errors).to include(:year)
  end

  it "enforces one recap per user and year in the database" do
    existing = create(:year_in_review)
    duplicate = build(:year_in_review, user: existing.user, cohort: existing.cohort)

    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "allows the same user to have recaps for different years" do
    existing = create(:year_in_review)

    expect(build(:year_in_review, user: existing.user)).to be_valid
  end

  it "requires share tokens to be unique but allows many recaps without one" do
    create(:year_in_review, share_token: "token")
    create(:year_in_review, share_token: nil)

    expect(build(:year_in_review, share_token: nil)).to be_valid
    expect(build(:year_in_review, share_token: "token")).not_to be_valid
  end

  it "enforces unique share tokens in the database" do
    create(:year_in_review, share_token: "token")

    duplicate = build(:year_in_review, cohort: create(:year_in_review_cohort), share_token: "token")

    expect { duplicate.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
  end

  it "defaults to empty data, the pen shown and the name hidden on the share card" do
    year_in_review = create(:year_in_review).reload

    expect(year_in_review.data).to eq({})
    expect(year_in_review.share_data).to eq({})
    expect(year_in_review.share_options).to eq("pen" => true, "name" => false)
    expect(year_in_review.share_token).to be_nil
    expect(year_in_review.published_at).to be_nil
  end

  describe "#shared_with?" do
    let(:recap) { create(:year_in_review, cohort: create(:year_in_review_cohort, :released)) }

    it "is shared with everyone once published in a released year" do
      recap.update!(share_token: "abc")

      expect(recap.shared_with?(nil)).to be(true)
      expect(recap.shared_with?(create(:user))).to be(true)
    end

    it "is not shared without a token" do
      expect(recap.shared_with?(nil)).to be(false)
    end

    {
      "marked as spam" => {
        spam: true
      },
      "marked as a bot" => {
        bot: true
      },
      "waiting for their account to be deleted" => {
        deletion_requested_at: Time.current
      }
    }.each do |what, attributes|
      it "is not shared when the owner is #{what}" do
        recap.update!(share_token: "abc")
        recap.user.update_columns(attributes)

        expect(recap.shared_with?(nil)).to be(false)
        expect(recap.shared_with?(create(:user, :admin))).to be(false)
      end
    end

    it "is shared only with admins before the release" do
      recap.update!(share_token: "abc")
      recap.cohort.update!(released_at: nil)

      expect(recap.shared_with?(nil)).to be(false)
      expect(recap.shared_with?(create(:user))).to be(false)
      expect(recap.shared_with?(create(:user, :admin))).to be(true)
    end
  end

  describe "stored share images" do
    def image(token, size)
      {
        "key" => "year-in-review/2026/share/#{token}-#{size}-0123456789abcdef.png",
        "url" => "https://cdn.example.com/#{token}-#{size}.png"
      }
    end

    it "are the images stored for the current link" do
      recap =
        build(
          :year_in_review,
          share_token: "Tok3n",
          share_images: {
            "landscape" => image("Tok3n", "landscape"),
            "story" => image("Tok3n", "story")
          }
        )

      expect(recap.share_image("landscape")).to eq(image("Tok3n", "landscape"))
      expect(recap.share_image("story")).to eq(image("Tok3n", "story"))
      expect(recap).to be_share_images_ready
    end

    it "are not ready while a size is missing" do
      recap =
        build(
          :year_in_review,
          share_token: "Tok3n",
          share_images: {
            "landscape" => image("Tok3n", "landscape")
          }
        )

      expect(recap.share_image("story")).to be_nil
      expect(recap).not_to be_share_images_ready
    end

    it "do not count without a URL" do
      blank = image("Tok3n", "landscape").merge("url" => "")
      recap =
        build(
          :year_in_review,
          share_token: "Tok3n",
          share_images: {
            "landscape" => blank,
            "story" => image("Tok3n", "story")
          }
        )

      expect(recap.share_image("landscape")).to be_nil
      expect(recap).not_to be_share_images_ready
    end

    it "do not count when stored for an earlier link, or once sharing stopped" do
      stored = { "landscape" => image("Old", "landscape"), "story" => image("Old", "story") }

      expect(
        build(:year_in_review, share_token: "Tok3n", share_images: stored)
      ).not_to be_share_images_ready
      expect(
        build(:year_in_review, share_token: nil, share_images: stored).share_image("landscape")
      ).to be_nil
    end

    it "lists and deletes the stored files with their recaps" do
      kept = create(:year_in_review, share_images: { "landscape" => image("Kept", "landscape") })
      gone =
        create(
          :year_in_review,
          share_images: {
            "landscape" => image("Gone", "landscape"),
            "story" => image("Gone", "story")
          }
        )
      create(:year_in_review)

      expect(described_class.share_image_keys).to contain_exactly(
        *kept.share_images.values.pluck("key"),
        *gone.share_images.values.pluck("key")
      )

      assert_queries_match(/FROM "year_in_reviews".* FOR UPDATE/, count: 1) do
        described_class.where(id: gone.id).delete_with_share_images
      end

      expect(described_class.exists?(gone.id)).to be(false)
      expect(DeleteSpacesObjects.jobs.sole["args"].sole).to match_array(
        gone.share_images.values.pluck("key")
      )
    end
  end

  describe ".find_shared!" do
    it "finds a recap by its token, with its cohort and member" do
      recap = create(:year_in_review, share_token: "abc")

      found = described_class.find_shared!("abc")

      expect(found).to eq(recap)
      expect(found.association(:cohort)).to be_loaded
      expect(found.association(:user)).to be_loaded
    end

    it "raises not found for an unknown token" do
      create(:year_in_review, share_token: "abc")

      expect { described_class.find_shared!("abd") }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe ".released" do
    it "returns only recaps of released cohorts" do
      released = create(:year_in_review, cohort: create(:year_in_review_cohort, :released))
      create(:year_in_review)

      expect(described_class.released).to eq([released])
    end
  end

  describe ".samples" do
    it "returns the first members of each profile in each cohort by user id" do
      cohort = create(:year_in_review_cohort)
      other_cohort = create(:year_in_review_cohort)
      p1 = Array.new(4) { create(:year_in_review, cohort:, profile: "P1") }
      p2 = create(:year_in_review, cohort:, profile: "P2")
      other = create(:year_in_review, cohort: other_cohort, profile: "P1")

      samples = described_class.samples(per_profile: 3)

      expect(
        samples.map { |recap| [recap.year_in_review_cohort_id, recap.profile, recap.user_id] }
      ).to eq(
        [
          *p1.map(&:user_id).sort.first(3).map { |id| [cohort.id, "P1", id] },
          [cohort.id, "P2", p2.user_id],
          [other_cohort.id, "P1", other.user_id]
        ]
      )
    end
  end
end
