require "rails_helper"

describe "InkReviewVisits" do
  let(:ink_review) do
    create(:ink_review, approved_at: Time.current, url: "https://example.com/review")
  end
  let(:path) { "/ink_reviews/#{ink_review.id}/visit" }

  describe "GET" do
    it "redirects signed out visitors to the review without counting the click" do
      expect { get path }.not_to(change { ink_review.reload.clicks_count })
      expect(response).to redirect_to("https://example.com/review")
    end

    context "signed in" do
      before { sign_in(create(:user)) }

      it "redirects to the review" do
        get path
        expect(response).to redirect_to("https://example.com/review")
      end

      it "counts the click" do
        expect { get path }.to change { ink_review.reload.clicks_count }.from(0).to(1)
      end

      it "counts every click" do
        2.times { get path }
        expect(ink_review.reload.clicks_count).to eq(2)
      end

      it "does not touch the review" do
        ink_review.update_column(:updated_at, 1.day.ago)

        expect { get path }.not_to(change { ink_review.reload.updated_at })
      end

      it "returns not found for a review that is not live" do
        queued_review = create(:ink_review)

        get "/ink_reviews/#{queued_review.id}/visit"

        expect(response).to have_http_status(:not_found)
        expect(queued_review.reload.clicks_count).to eq(0)
      end

      it "returns not found for a review with a broken link" do
        broken_review = create(:ink_review, approved_at: Time.current, check_count: 1)

        get "/ink_reviews/#{broken_review.id}/visit"

        expect(response).to have_http_status(:not_found)
        expect(broken_review.reload.clicks_count).to eq(0)
      end

      it "returns not found for a review with an unsafe url" do
        ink_review.update_column(:url, "javascript://example.com/%0aalert(1)")

        get path

        expect(response).to have_http_status(:not_found)
        expect(ink_review.reload.clicks_count).to eq(0)
      end
    end

    context "signed in as an admin" do
      before { sign_in(create(:user, :admin)) }

      it "redirects to the review without counting the click" do
        expect { get path }.not_to(change { ink_review.reload.clicks_count })
        expect(response).to redirect_to("https://example.com/review")
      end
    end
  end
end
