require "rails_helper"

describe YearInReview::UpdateShare do
  include ActiveSupport::Testing::TimeHelpers

  let(:recap) { create(:year_in_review) }

  def update(params)
    described_class.new(recap, params).perform.tap { recap.reload }
  end

  describe "publishing" do
    it "issues a token and the publication time" do
      freeze_time do
        expect(update(published: "1")).to be(true)

        expect(recap.share_token).to match(/\A[1-9A-HJ-NP-Za-km-z]{24}\z/)
        expect(recap.published_at).to eq(Time.current)
      end
    end

    it "keeps the token and the publication time when the recap is published already" do
      update(published: "1")
      token = recap.share_token
      published_at = recap.published_at

      travel 1.day do
        update(published: "1")
      end

      expect(recap.share_token).to eq(token)
      expect(recap.published_at).to eq(published_at)
    end

    it "clears the token and the publication time when unpublishing" do
      update(published: "1")

      expect(update(published: false)).to be(true)

      expect(recap.share_token).to be_nil
      expect(recap.published_at).to be_nil
    end

    it "issues a new token when publishing again" do
      update(published: "1")
      first_token = recap.share_token
      update(published: "0")

      update(published: "true")

      expect(recap.share_token).to be_present
      expect(recap.share_token).not_to eq(first_token)
    end

    it "leaves publishing alone when the params do not mention it" do
      update(published: "1")
      token = recap.share_token

      update(pen: "0", name: "0")

      expect(recap.share_token).to eq(token)
    end

    it "does not publish without being asked" do
      update({})

      expect(recap.share_token).to be_nil
      expect(recap.published_at).to be_nil
    end

    it "returns false and saves nothing when the token is taken" do
      other = create(:year_in_review)
      described_class.new(other, published: "1").perform
      allow(SecureRandom).to receive(:base58).and_return(other.reload.share_token)

      expect(described_class.new(recap, published: "1").perform).to be(false)
      expect(recap.reload.share_token).to be_nil
    end
  end

  describe "share images" do
    def refreshed
      RefreshYearInReviewShareImages.jobs.map { |job| job["args"] }
    end

    it "renders them when publishing, not when publishing again" do
      update(published: "1")
      expect(refreshed).to eq([[recap.id]])

      update(published: "1")
      expect(refreshed).to eq([[recap.id]])
    end

    it "deletes them when sharing stops, through the job that sees the recap unpublished" do
      update(published: "1")
      recap.update!(
        share_images: {
          "landscape" => {
            "key" => "a.png",
            "url" => "https://cdn/a.png"
          }
        }
      )
      Sidekiq::Worker.clear_all

      update(published: "0")

      expect(refreshed).to eq([[recap.id]])
    end

    it "deletes them when sharing stops, even when they were stored after the recap was loaded" do
      update(published: "1")
      Sidekiq::Worker.clear_all
      loaded = YearInReview.find(recap.id)
      YearInReview.where(id: recap.id).update_all(
        share_images: {
          "landscape" => {
            "key" => "a.png",
            "url" => "https://cdn/a.png"
          }
        }
      )

      described_class.new(loaded, published: "0").perform

      expect(refreshed).to eq([[recap.id]])
    end

    it "renders nothing for a recap that is not published and has no images" do
      update(published: "0")

      expect(refreshed).to be_empty
    end

    it "renders nothing when nothing was saved" do
      other = create(:year_in_review)
      described_class.new(other, published: "1").perform
      Sidekiq::Worker.clear_all
      allow(SecureRandom).to receive(:base58).and_return(other.reload.share_token)

      described_class.new(recap, published: "1").perform

      expect(refreshed).to be_empty
    end
  end
end
