require "rails_helper"

describe InkReview do
  it "fails validation if the title is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:title)
  end

  it "fails validation if the url is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:url)
  end

  it "fails validation if the image is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:image)
  end

  it "fails validation if the macro cluster association is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:macro_cluster)
  end

  it "fails validation if it is not a valid url" do
    subject.url = "weeeeeeee"
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:url)
  end

  it "fails validation if url is a blank string" do
    subject.url = "          "
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:url)
  end

  it "sets host automatically from the url" do
    subject.url = "https://example.com/some/page"
    expect(subject.host).to eq("example.com")
  end

  describe "url safety validation (stored XSS / phishing regression)" do
    subject { build(:ink_review) }

    it "accepts a plain https url" do
      subject.url = "https://example.com/review"
      expect(subject).to be_valid
    end

    it "accepts a plain http url" do
      subject.url = "http://example.com/review"
      expect(subject).to be_valid
    end

    it "rejects javascript: urls even when they parse with a host" do
      subject.url = "javascript://example.com/%0aalert(1)"
      expect(subject).not_to be_valid
      expect(subject.errors).to include(:url)
    end

    it "rejects data: urls" do
      subject.url = "data:text/html,<script>alert(1)</script>"
      expect(subject).not_to be_valid
      expect(subject.errors).to include(:url)
    end

    it "rejects non-http schemes such as ftp" do
      subject.url = "ftp://example.com/review"
      expect(subject).not_to be_valid
      expect(subject.errors).to include(:url)
    end

    it "rejects urls with embedded credentials" do
      subject.url = "https://user:pass@example.com/review"
      expect(subject).not_to be_valid
      expect(subject.errors).to include(:url)
    end

    it "rejects urls that are not parseable" do
      subject.url = "http://exa mple.com/"
      expect { subject.valid? }.not_to raise_error
      expect(subject.errors).to include(:url)
    end

    it "rejects urls pointing at a literal private address" do
      subject.url = "http://127.0.0.1/admin"
      expect(subject).not_to be_valid
      expect(subject.errors).to include(:url)
    end

    it "rejects urls whose host resolves to a private address" do
      allow(Resolv).to receive(:getaddresses).with("internal.example").and_return(["10.0.0.5"])
      subject.url = "http://internal.example/"
      expect(subject).not_to be_valid
      expect(subject.errors).to include(:url)
    end

    it "only resolves DNS when the url changed" do
      review = create(:ink_review, url: "https://example.com/review")
      expect(SafeHttp).not_to receive(:allowed?)
      review.title = "New title"
      expect(review).to be_valid
    end

    it "still rejects a persisted non-http url without resolving DNS" do
      review = create(:ink_review, url: "https://example.com/review")
      review.update_column(:url, "javascript://example.com/%0aalert(1)")
      review.reload
      expect(SafeHttp).not_to receive(:allowed?)
      expect(review).not_to be_valid
      expect(review.errors).to include(:url)
    end
  end

  describe "submitter lookups" do
    let(:review) { create(:ink_review) }

    context "with a submission" do
      let(:submitter) { create(:user) }

      before do
        create(
          :ink_review_submission,
          ink_review: review,
          user: submitter,
          macro_cluster: review.macro_cluster,
          url: review.url
        )
      end

      it "returns the first submitter" do
        expect(review.user).to eq(submitter)
      end

      it "auto approves when the submitter has that privilege" do
        submitter.update!(auto_approve_ink_reviews: true)
        expect(review.auto_approve?).to be true
      end

      it "does not auto approve a single submission from a regular user" do
        expect(review.auto_approve?).to be false
      end

      it "does not auto approve a second submission from the same user" do
        create(
          :ink_review_submission,
          ink_review: review,
          user: submitter,
          macro_cluster: review.macro_cluster,
          url: "#{review.url}?ref=other"
        )

        expect(review.auto_approve?).to be false
      end

      it "auto approves once a second user submitted the review" do
        create(
          :ink_review_submission,
          ink_review: review,
          macro_cluster: review.macro_cluster,
          url: review.url
        )

        expect(review.auto_approve?).to be true
      end
    end

    context "when the submitter deleted their account" do
      before do
        submitter = create(:user)
        create(
          :ink_review_submission,
          ink_review: review,
          user: submitter,
          macro_cluster: review.macro_cluster,
          url: review.url
        )
        submitter.destroy!
      end

      it "returns nil for the user" do
        expect(review.reload.user).to be_nil
      end

      it "does not auto approve" do
        expect(review.reload.auto_approve?).to be false
      end

      it "does not auto reject a short" do
        review.update!(you_tube_short: true)
        create(:ink_review, macro_cluster: review.macro_cluster, approved_at: 1.day.ago)
        expect(review.reload.auto_reject?).to be false
      end
    end
  end

  describe "approve/reject methods manage check state" do
    let(:review) do
      create(:ink_review, check_count: 3, next_check_at: 1.hour.from_now, rejected_at: Time.now)
    end

    it "approve! schedules a check 2 months out and resets check_count" do
      review.approve!
      expect(review.check_count).to eq(0)
      expect(review.next_check_at).to be_within(1.minute).of(InkReview::CHECK_INTERVAL.from_now)
      expect(review.approved_at).not_to be_nil
      expect(review.rejected_at).to be_nil
    end

    it "auto_approve! schedules a check 2 months out and resets check_count" do
      review.auto_approve!
      expect(review.check_count).to eq(0)
      expect(review.next_check_at).to be_within(1.minute).of(InkReview::CHECK_INTERVAL.from_now)
      expect(review.auto_approved).to eq(true)
    end

    it "agent_approve! schedules a check 2 months out and resets check_count" do
      review.agent_approve!
      expect(review.check_count).to eq(0)
      expect(review.next_check_at).to be_within(1.minute).of(InkReview::CHECK_INTERVAL.from_now)
      expect(review.agent_approved).to eq(true)
    end

    it "reject! clears next_check_at and resets check_count" do
      approved = create(:ink_review, check_count: 2, next_check_at: 1.hour.from_now)
      approved.reject!
      expect(approved.check_count).to eq(0)
      expect(approved.next_check_at).to be_nil
      expect(approved.rejected_at).not_to be_nil
    end

    it "auto_reject! clears next_check_at and resets check_count" do
      approved = create(:ink_review, check_count: 2, next_check_at: 1.hour.from_now)
      approved.auto_reject!
      expect(approved.check_count).to eq(0)
      expect(approved.next_check_at).to be_nil
      expect(approved.auto_approved).to eq(true)
    end

    it "agent_reject! clears next_check_at and resets check_count" do
      approved = create(:ink_review, check_count: 2, next_check_at: 1.hour.from_now)
      approved.agent_reject!
      expect(approved.check_count).to eq(0)
      expect(approved.next_check_at).to be_nil
      expect(approved.agent_approved).to eq(true)
    end
  end

  describe "scopes" do
    let!(:ok_due) do
      create(:ink_review, approved_at: Time.now, check_count: 0, next_check_at: 1.hour.ago)
    end
    let!(:ok_not_due) do
      create(:ink_review, approved_at: Time.now, check_count: 0, next_check_at: 1.day.from_now)
    end
    let!(:broken_due) do
      create(:ink_review, approved_at: Time.now, check_count: 2, next_check_at: 1.hour.ago)
    end
    let!(:removed) do
      create(:ink_review, approved_at: Time.now, check_count: 5, next_check_at: nil)
    end
    let!(:rejected) { create(:ink_review, rejected_at: Time.now, check_count: 0) }
    let!(:queued) { create(:ink_review) }

    it "live includes only approved reviews with check_count = 0" do
      expect(InkReview.live).to contain_exactly(ok_due, ok_not_due)
    end

    it "link_broken matches reviews with 0 < check_count < 5" do
      expect(InkReview.link_broken).to contain_exactly(broken_due)
    end

    it "link_removed matches reviews with check_count >= 5" do
      expect(InkReview.link_removed).to contain_exactly(removed)
    end

    it "due_for_check matches approved reviews whose next_check_at has passed" do
      expect(InkReview.due_for_check).to contain_exactly(ok_due, broken_due)
    end

    it "due_for_check excludes manually rejected reviews even if next_check_at is somehow set" do
      rejected.update_columns(next_check_at: 1.hour.ago)
      expect(InkReview.due_for_check).not_to include(rejected)
    end

    it "due_for_check excludes fully removed reviews (next_check_at IS NULL)" do
      expect(InkReview.due_for_check).not_to include(removed)
    end
  end

  describe "#ensure_youtube_metadata!" do
    let(:channel) { create(:you_tube_channel, channel_id: "UCabc") }
    let(:review) do
      create(:ink_review, url: "https://www.youtube.com/watch?v=vid_abc", you_tube_channel: channel)
    end

    it "fetches and persists comments and captions" do
      comments = [{ author: "A", text: "nice", like_count: 1 }]
      allow(Unfurler::Youtube::Comments).to receive(:new).with("vid_abc").and_return(
        double(fetch: comments)
      )
      allow(Unfurler::Youtube::Captions).to receive(:new).with("vid_abc").and_return(
        double(fetch: "Some caption text")
      )

      review.ensure_youtube_metadata!
      review.reload

      expect(review.youtube_comments.first.symbolize_keys).to eq(comments.first)
      expect(review.youtube_captions).to eq("Some caption text")
      expect(review.youtube_metadata_fetched_at).to be_present
    end

    it "does nothing for non-YouTube reviews" do
      non_yt = create(:ink_review, url: "https://example.com/x")
      expect(Unfurler::Youtube::Comments).not_to receive(:new)
      expect(Unfurler::Youtube::Captions).not_to receive(:new)
      non_yt.ensure_youtube_metadata!
    end

    it "is idempotent: skips when already fetched" do
      review.update_column(:youtube_metadata_fetched_at, 1.day.ago)
      expect(Unfurler::Youtube::Comments).not_to receive(:new)
      expect(Unfurler::Youtube::Captions).not_to receive(:new)
      review.ensure_youtube_metadata!
    end

    it "re-checks the fetched-at flag inside with_lock to avoid concurrent double-fetches" do
      # Simulate a competing worker that finished the fetch between the
      # pre-check and the lock acquisition. The reloaded record inside the
      # lock now has youtube_metadata_fetched_at present, so the body skips.
      allow(review).to receive(:with_lock).and_wrap_original do |orig, &block|
        review.update_column(:youtube_metadata_fetched_at, Time.current)
        orig.call(&block)
      end

      expect(Unfurler::Youtube::Comments).not_to receive(:new)
      expect(Unfurler::Youtube::Captions).not_to receive(:new)
      review.ensure_youtube_metadata!
    end

    it "handles nil captions gracefully" do
      allow(Unfurler::Youtube::Comments).to receive(:new).and_return(double(fetch: []))
      allow(Unfurler::Youtube::Captions).to receive(:new).and_return(double(fetch: nil))

      review.ensure_youtube_metadata!
      review.reload

      expect(review.youtube_captions).to be_nil
      expect(review.youtube_comments).to eq([])
      expect(review.youtube_metadata_fetched_at).to be_present
    end
  end

  describe "#video_id" do
    it "extracts the v param from a youtube.com URL" do
      review = build(:ink_review, url: "https://www.youtube.com/watch?v=abc123")
      expect(review.video_id).to eq("abc123")
    end

    it "extracts the path from a youtu.be URL" do
      review = build(:ink_review, url: "https://youtu.be/xyz789")
      expect(review.video_id).to eq("xyz789")
    end

    it "extracts the path from a YouTube shorts URL" do
      review = build(:ink_review, url: "https://www.youtube.com/shorts/short42")
      expect(review.video_id).to eq("short42")
    end
  end

  describe ".by_popularity" do
    let(:macro_cluster) { create(:macro_cluster) }

    it "puts reviews with more loves first" do
      few = create(:ink_review, macro_cluster: macro_cluster, loves_count: 1)
      most = create(:ink_review, macro_cluster: macro_cluster, loves_count: 5)
      none = create(:ink_review, macro_cluster: macro_cluster, loves_count: 0)

      expect(described_class.by_popularity).to eq([most, few, none])
    end

    it "puts reviews with more clicks first" do
      few = create(:ink_review, macro_cluster: macro_cluster, clicks_count: 1)
      most = create(:ink_review, macro_cluster: macro_cluster, clicks_count: 5)
      none = create(:ink_review, macro_cluster: macro_cluster, clicks_count: 0)

      expect(described_class.by_popularity).to eq([most, few, none])
    end

    it "counts a love as ten clicks" do
      loved = create(:ink_review, macro_cluster: macro_cluster, loves_count: 1)
      fewer_clicks = create(:ink_review, macro_cluster: macro_cluster, clicks_count: 9)
      more_clicks = create(:ink_review, macro_cluster: macro_cluster, clicks_count: 11)

      expect(described_class.by_popularity).to eq([more_clicks, loved, fewer_clicks])
    end

    it "adds loves and clicks" do
      both = create(:ink_review, macro_cluster: macro_cluster, loves_count: 1, clicks_count: 2)
      clicks_only = create(:ink_review, macro_cluster: macro_cluster, clicks_count: 11)

      expect(described_class.by_popularity).to eq([both, clicks_only])
    end

    it "shuffles reviews with the same popularity" do
      create_list(:ink_review, 3, macro_cluster: macro_cluster, loves_count: 2)

      orders = Array.new(20) { described_class.by_popularity.ids }

      expect(orders.uniq.size).to be > 1
    end

    it "shuffles reviews whose loves and clicks add up to the same popularity" do
      create(:ink_review, macro_cluster: macro_cluster, loves_count: 1)
      create(:ink_review, macro_cluster: macro_cluster, clicks_count: 10)

      orders = Array.new(20) { described_class.by_popularity.ids }

      expect(orders.uniq.size).to be > 1
    end
  end

  describe "#link_uri" do
    it "returns the parsed url" do
      review = build(:ink_review, url: "https://example.com/review")
      expect(review.link_uri).to eq(URI("https://example.com/review"))
    end

    it "returns nil for a url that is not http or https" do
      review = build(:ink_review, url: "javascript://example.com/%0aalert(1)")
      expect(review.link_uri).to be_nil
    end

    it "returns nil for a url with embedded credentials" do
      review = build(:ink_review, url: "https://user:pass@example.com/")
      expect(review.link_uri).to be_nil
    end
  end
end
