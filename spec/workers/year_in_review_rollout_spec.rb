require "rails_helper"

describe YearInReviewRollout do
  include YearInReviewHelpers

  let(:s3) do
    Aws::S3::Client.new(stub_responses: true, request_checksum_calculation: "when_required")
  end

  before do
    allow(SpacesUpload).to receive(:default_client).and_return(s3)
    allow(Honeybadger).to receive(:notify)
    allow(Sidekiq::ScheduledSet).to receive(:new) do
      Sidekiq::Worker.jobs.select { |job| job.key?("at") }.map { |job| Sidekiq::JobRecord.new(job) }
    end
  end

  def roll_out(at, year = nil)
    travel_to(at) { described_class.new.perform(year) }
  end

  def follow_ups
    described_class.jobs.map { |job| [job["args"], Time.at(job["at"]).utc] }
  end

  def uploads
    s3.api_requests.map { |request| request[:params][:key] }
  end

  def announced_cohort_2026(**attributes)
    cohort_2026(
      released_at: Time.utc(2027, 1, 3, 5),
      community_image_url: "https://example.com/community.png",
      blog_post: create(:blog_post, published_at: Time.utc(2027, 1, 3, 5)),
      **attributes
    )
  end

  def cohort_2026(**attributes)
    create(
      :year_in_review_cohort,
      year: 2026,
      cutoff_on: Date.new(2027),
      generated_at: Time.utc(2027, 1, 2, 5),
      **attributes
    )
  end

  it "runs on the low queue without retries" do
    expect(described_class.get_sidekiq_options).to include("queue" => "low", "retry" => 0)
  end

  describe "outside January 2 to the end of February" do
    [
      Time.utc(2026, 12, 18, 5),
      Time.utc(2027, 1, 1, 23, 59),
      Time.utc(2027, 3, 1, 0, 0),
      Time.utc(2027, 7, 1, 5)
    ].each do |time|
      it "does nothing on #{time.iso8601}" do
        add_ink(member)
        finished = create(:year_in_review_cohort, year: 2025, cutoff_on: Date.new(2026))

        roll_out(time)

        expect(YearInReviewCohort.sole).to eq(finished)
        expect(finished.reload).not_to be_released
        expect(GenerateYearInReviewForUser.jobs).to be_empty
        expect(follow_ups).to be_empty
      end
    end
  end

  describe "without a cohort for the previous year" do
    it "generates the whole previous year once" do
      active = member
      add_ink(active, at: Time.utc(2026, 12, 31, 23))

      roll_out(Time.utc(2027, 1, 2, 5))
      roll_out(Time.utc(2027, 1, 3, 5))

      cohort = YearInReviewCohort.sole
      expect(cohort).to have_attributes(
        year: 2026,
        cutoff_on: Date.new(2027),
        generated_at: Time.utc(2027, 1, 2, 5),
        pending_user_ids: [active.id],
        released_at: nil
      )
      expect(GenerateYearInReviewForUser.jobs.map { |job| job["args"] }).to eq(
        [[cohort.id, active.id]]
      )
    end

    it "generates on the last day of February" do
      add_ink(member)

      roll_out(Time.utc(2027, 2, 28, 5))

      expect(YearInReviewCohort.sole.year).to eq(2026)
    end

    it "generates the previous year only, whatever other years have" do
      older = create(:year_in_review_cohort, year: 2025, cutoff_on: Date.new(2026))
      add_ink(member)

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(YearInReviewCohort.find_by(year: 2026)).to be_present
      expect(older.reload).not_to be_released
    end

    it "checks again for the year in 15 minutes" do
      add_ink(member)

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 2, 5, 15)]])
    end

    it "checks again even when nobody was active" do
      roll_out(Time.utc(2027, 1, 2, 5))

      expect(YearInReviewCohort.sole).to have_attributes(user_count: 0, released_at: nil)
      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 2, 5, 15)]])
    end
  end

  describe "with a cohort generated before the year ended" do
    it "generates the year again up to its end and checks again in 15 minutes" do
      cohort = cohort_2026(cutoff_on: Date.new(2026, 12, 20), generated_at: Time.utc(2026, 12, 20))

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(cohort.reload).to have_attributes(
        cutoff_on: Date.new(2027),
        generated_at: Time.utc(2027, 1, 2, 5),
        released_at: nil
      )
      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 2, 5, 15)]])
    end
  end

  describe "with the previous year's cohort generated" do
    it "keeps it unreleased while members are pending and checks again in 15 minutes" do
      cohort = cohort_2026(pending_user_ids: [1, 2])

      roll_out(Time.utc(2027, 1, 5, 4, 59))

      expect(cohort.reload).not_to be_released
      expect(Honeybadger).not_to have_received(:notify)
      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 5, 5, 14)]])
    end

    it "releases it once every member is generated and announces it with a blog post" do
      cohort = cohort_2026(pending_user_ids: [])

      roll_out(Time.utc(2027, 1, 3, 5))

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 3, 5))
      expect(cohort.community_image_url).to match(
        %r{\Ahttps://fpc\.nyc3\.cdn\.digitaloceanspaces\.com/year-in-review/2026/community-\h{16}\.png\z}
      )
      expect(cohort.blog_post).to have_attributes(
        title: "FPC 2026 in ink: the community's Year in Review",
        published_at: Time.utc(2027, 1, 3, 5)
      )
      expect(AfterBlogPostPublished.jobs.map { |job| job["args"] }).to eq([[cohort.blog_post.id]])
      expect(Honeybadger).not_to have_received(:notify)
      expect(GenerateYearInReviewForUser.jobs).to be_empty
      expect(follow_ups).to be_empty
    end

    it "releases it after the grace period with pending members and reports how many" do
      cohort = cohort_2026(pending_user_ids: [1, 2, 3])

      roll_out(Time.utc(2027, 1, 5, 5))

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 5, 5))
      expect(follow_ups).to be_empty
      expect(Honeybadger).to have_received(:notify).once.with(
        "Year in Review 2026 released with 3 members not generated",
        error_class: "YearInReviewUnfinished",
        fingerprint: "year_in_review_unfinished_2026",
        context: {
          year: 2026,
          pending_members: 3,
          generated_at: "2027-01-02T05:00:00Z"
        }
      )
    end

    it "neither releases nor reports a cohort that another run released after this run read it" do
      cohort = cohort_2026(pending_user_ids: [1, 2, 3])
      allow(YearInReviewCohort).to receive(:find_by).and_wrap_original do |find_by, **conditions|
        find_by
          .call(**conditions)
          .tap do |found|
            found.class.where(id: found.id).update_all(released_at: Time.utc(2027, 1, 5, 4))
          end
      end

      roll_out(Time.utc(2027, 1, 5, 5))

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 5, 4))
      expect(Honeybadger).not_to have_received(:notify)
      expect(follow_ups).to be_empty
    end

    it "leaves a released and announced cohort alone" do
      cohort = announced_cohort_2026(pending_user_ids: [1])

      roll_out(Time.utc(2027, 1, 10, 5))

      expect(cohort.reload).to have_attributes(
        released_at: Time.utc(2027, 1, 3, 5),
        generated_at: Time.utc(2027, 1, 2, 5),
        community_image_url: "https://example.com/community.png"
      )
      expect(BlogPost.count).to eq(1)
      expect(uploads).to be_empty
      expect(AfterBlogPostPublished.jobs).to be_empty
      expect(Honeybadger).not_to have_received(:notify)
      expect(follow_ups).to be_empty
    end

    it "leaves a released and announced cohort of part of the year alone" do
      cohort =
        announced_cohort_2026(
          cutoff_on: Date.new(2026, 12, 20),
          generated_at: Time.utc(2026, 12, 20),
          released_at: Time.utc(2026, 12, 21)
        )

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(cohort.reload).to have_attributes(
        cutoff_on: Date.new(2026, 12, 20),
        released_at: Time.utc(2026, 12, 21)
      )
      expect(GenerateYearInReviewForUser.jobs).to be_empty
      expect(BlogPost.count).to eq(1)
      expect(follow_ups).to be_empty
    end

    it "announces a released cohort that has no blog post yet, without releasing it again" do
      cohort = cohort_2026(released_at: Time.utc(2027, 1, 3, 5), pending_user_ids: [1])

      roll_out(Time.utc(2027, 1, 4, 5))

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 3, 5))
      expect(cohort.blog_post.published_at).to eq(Time.utc(2027, 1, 4, 5))
      expect(uploads.size).to eq(1)
      expect(Honeybadger).not_to have_received(:notify)
      expect(follow_ups).to be_empty
    end

    it "publishes the blog post it already created when publishing failed before" do
      blog_post = create(:blog_post, title: "Draft")
      cohort =
        cohort_2026(
          released_at: Time.utc(2027, 1, 3, 5),
          community_image_url: "https://example.com/community.png",
          blog_post:
        )

      roll_out(Time.utc(2027, 1, 3, 5, 15), 2026)

      expect(BlogPost.sole).to eq(blog_post)
      expect(blog_post.reload.published_at).to eq(Time.utc(2027, 1, 3, 5, 15))
      expect(cohort.reload).to be_announced
      expect(uploads).to be_empty
      expect(follow_ups).to be_empty
    end
  end

  describe "the check 15 minutes later" do
    it "is scheduled once per year, however often the year is checked" do
      cohort_2026(pending_user_ids: [1])

      roll_out(Time.utc(2027, 1, 2, 5))
      roll_out(Time.utc(2027, 1, 2, 5, 5), 2026)
      roll_out(Time.utc(2027, 1, 2, 5, 10))

      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 2, 5, 15)]])
    end

    it "is scheduled next to checks of other years and other jobs with the same argument" do
      cohort_2026(pending_user_ids: [1])
      travel_to(Time.utc(2027, 1, 2, 4)) do
        described_class.perform_in(1.hour, 2025)
        GenerateYearInReviews.perform_in(1.hour, 2026)
      end

      roll_out(Time.utc(2027, 1, 2, 5))

      expect(follow_ups).to contain_exactly(
        [[2025], Time.utc(2027, 1, 2, 5)],
        [[2026], Time.utc(2027, 1, 2, 5, 15)]
      )
    end

    it "is scheduled again by the check itself while members are pending" do
      cohort_2026(pending_user_ids: [1])
      roll_out(Time.utc(2027, 1, 2, 5))
      year = described_class.jobs.sole["args"].sole
      described_class.clear

      roll_out(Time.utc(2027, 1, 2, 5, 15), year)

      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 2, 5, 30)]])
    end
  end

  describe "when the announcement fails" do
    it "reports the error and checks again in 15 minutes until the post is published" do
      cohort = cohort_2026(pending_user_ids: [])
      s3.stub_responses(:put_object, ["ServiceUnavailable", {}])

      expect { roll_out(Time.utc(2027, 1, 3, 5)) }.to raise_error(
        Aws::S3::Errors::ServiceUnavailable
      )

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 3, 5))
      expect(cohort.blog_post).to be_nil
      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 3, 5, 15)]])

      described_class.clear
      roll_out(Time.utc(2027, 1, 3, 5, 15), 2026)

      expect(cohort.reload.blog_post.published_at).to eq(Time.utc(2027, 1, 3, 5, 15))
      expect(follow_ups).to be_empty
    end

    it "keeps the post unpublished until members can be told, and publishes it on the next check" do
      cohort = cohort_2026(pending_user_ids: [])
      allow(AfterBlogPostPublished).to receive(:perform_async).and_raise(
        RedisClient::CannotConnectError
      )

      expect { roll_out(Time.utc(2027, 1, 3, 5)) }.to raise_error(RedisClient::CannotConnectError)

      draft = cohort.reload.blog_post
      expect(draft).not_to be_published
      expect(cohort).not_to be_announced
      expect(follow_ups).to eq([[[2026], Time.utc(2027, 1, 3, 5, 15)]])

      allow(AfterBlogPostPublished).to receive(:perform_async).and_call_original
      described_class.clear
      roll_out(Time.utc(2027, 1, 3, 5, 15), 2026)

      expect(BlogPost.sole).to eq(draft)
      expect(draft.reload.published_at).to eq(Time.utc(2027, 1, 3, 5, 15))
      expect(AfterBlogPostPublished.jobs.map { |job| job["args"] }).to eq([[draft.id]])
      expect(uploads.size).to eq(1)
      expect(follow_ups).to be_empty
    end
  end

  describe "with a year given" do
    it "generates the year outside the rollout period" do
      active = member
      add_ink(active, at: Time.utc(2025, 6, 1))

      roll_out(Time.utc(2026, 12, 18, 10), 2025)

      expect(YearInReviewCohort.sole).to have_attributes(
        year: 2025,
        cutoff_on: Date.new(2026),
        generated_at: Time.utc(2026, 12, 18, 10),
        pending_user_ids: [active.id]
      )
      expect(follow_ups).to eq([[[2025], Time.utc(2026, 12, 18, 10, 15)]])
    end

    it "releases the year outside the rollout period once every member is generated" do
      cohort = create(:year_in_review_cohort, year: 2025, cutoff_on: Date.new(2026))

      roll_out(Time.utc(2026, 12, 18, 10), 2025)

      expect(cohort.reload.released_at).to eq(Time.utc(2026, 12, 18, 10))
      expect(follow_ups).to be_empty
    end

    it "rolls out the year from the first day after it" do
      roll_out(Time.utc(2027, 1, 1), 2026)

      expect(YearInReviewCohort.sole).to have_attributes(year: 2026, cutoff_on: Date.new(2027))
    end

    [
      [2026, Time.utc(2026, 12, 31, 23, 59)],
      [2027, Time.utc(2026, 12, 18, 10)]
    ].each do |year, time|
      it "refuses #{year} on #{time.iso8601}, before the year is over" do
        add_ink(member)

        expect { roll_out(time, year) }.to raise_error(
          ArgumentError,
          "The Year in Review #{year} can only roll out once the year is over"
        )

        expect(YearInReviewCohort.count).to eq(0)
        expect(follow_ups).to be_empty
      end
    end
  end

  it "generates, tracks, releases and announces the year without anyone's help, once" do
    first = member
    second = member
    add_ink(first)
    add_ink(second)

    roll_out(Time.utc(2027, 1, 2, 5))
    GenerateYearInReviewForUser.drain
    travel_to(Time.utc(2027, 1, 2, 5, 15)) { described_class.drain }

    cohort = YearInReviewCohort.sole
    expect(cohort.released_at).to eq(Time.utc(2027, 1, 2, 5, 15))
    expect(YearInReview.where(cohort:).pluck(:user_id)).to contain_exactly(first.id, second.id)
    expect(cohort.blog_post.published_at).to eq(Time.utc(2027, 1, 2, 5, 15))
    expect(cohort.blog_post.first_image).to eq(cohort.community_image_url)
    expect(Honeybadger).not_to have_received(:notify)
    expect(follow_ups).to be_empty

    roll_out(Time.utc(2027, 1, 3, 5))
    roll_out(Time.utc(2027, 1, 3, 6), 2026)

    expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 2, 5, 15))
    expect(BlogPost.count).to eq(1)
    expect(uploads.size).to eq(1)
    expect(AfterBlogPostPublished.jobs.size).to eq(1)
    expect(follow_ups).to be_empty
  end
end
