require "rails_helper"
require "active_record/testing/query_assertions"

describe YearInReviewCohort do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveSupport::Testing::Assertions
  include ActiveRecord::Assertions::QueryAssertions
  include ActiveSupport::Testing::TimeHelpers

  it "is valid with a year, generation time and cutoff" do
    expect(build(:year_in_review_cohort)).to be_valid
  end

  it "requires a year, generation time and cutoff" do
    cohort = described_class.new

    expect(cohort).not_to be_valid
    expect(cohort.errors).to include(:year, :generated_at, :cutoff_on)
  end

  it "allows one cohort per year" do
    create(:year_in_review_cohort, year: 2026)

    duplicate = build(:year_in_review_cohort, year: 2026)

    expect(duplicate).not_to be_valid
    expect(duplicate.errors).to include(:year)
  end

  it "defaults the jsonb columns to empty objects and the user count to zero" do
    cohort = create(:year_in_review_cohort).reload

    expect(cohort.rules).to eq({})
    expect(cohort.distributions).to eq({})
    expect(cohort.community).to eq({})
    expect(cohort.user_count).to eq(0)
  end

  describe ".released" do
    it "returns only cohorts with a release time" do
      released = create(:year_in_review_cohort, :released)
      create(:year_in_review_cohort)

      expect(described_class.released).to eq([released])
    end
  end

  describe "#released?" do
    it "is true once the cohort has a release time" do
      cohort = build(:year_in_review_cohort)

      expect { cohort.released_at = Time.current }.to change(cohort, :released?).from(false).to(
        true
      )
    end
  end

  describe "#visible_to?" do
    it "shows an unreleased cohort to admins only" do
      cohort = build(:year_in_review_cohort)

      expect(cohort.visible_to?(build(:user, :admin))).to be(true)
      expect(cohort.visible_to?(build(:user))).to be(false)
      expect(cohort.visible_to?(nil)).to be(false)
    end

    it "shows a released cohort to everyone" do
      cohort = build(:year_in_review_cohort, :released)

      expect(cohort.visible_to?(build(:user))).to be(true)
      expect(cohort.visible_to?(nil)).to be(true)
    end
  end

  describe "#release!" do
    it "releases the cohort now" do
      cohort = create(:year_in_review_cohort)

      released = travel_to(Time.utc(2027, 1, 3, 5)) { cohort.release! }

      expect(released).to be(true)
      expect(cohort.released_at).to eq(Time.utc(2027, 1, 3, 5))
      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 3, 5))
    end

    it "releases the cohort once when two copies of it release" do
      cohort = create(:year_in_review_cohort)
      other = YearInReviewCohort.find(cohort.id)

      first = travel_to(Time.utc(2027, 1, 3, 5)) { other.release! }
      second = travel_to(Time.utc(2027, 1, 3, 6)) { cohort.release! }

      expect([first, second]).to eq([true, false])
      expect(cohort.released_at).to eq(Time.utc(2027, 1, 3, 5))
      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 3, 5))
    end
  end

  describe "#announced?" do
    it "is true once the released cohort's blog post is published" do
      cohort = create(:year_in_review_cohort, :released)
      expect(cohort).not_to be_announced

      cohort.update!(blog_post: create(:blog_post))
      expect(cohort).not_to be_announced

      cohort.blog_post.update!(published_at: Time.current)
      expect(cohort).to be_announced
    end

    it "is false before the release, whatever the blog post" do
      cohort =
        create(:year_in_review_cohort, blog_post: create(:blog_post, published_at: Time.current))

      expect(cohort).not_to be_announced
    end

    it "keeps its blog post: the post cannot be deleted while the cohort points to it" do
      cohort = create(:year_in_review_cohort, :released, blog_post: create(:blog_post))

      expect(cohort.blog_post.destroy).to be(false)
      expect(cohort.blog_post.errors.full_messages).to eq(
        ["Cannot delete record because a dependent year in review cohort exists"]
      )
      expect {
        BlogPost.transaction(requires_new: true) { cohort.blog_post.delete }
      }.to raise_error(ActiveRecord::InvalidForeignKey)
      expect(cohort.reload.blog_post).to be_present
    end
  end

  describe "#whole_year?" do
    it "is true once the cutoff is the end of the year" do
      expect(build(:year_in_review_cohort, year: 2026, cutoff_on: Date.new(2027))).to be_whole_year
      expect(build(:year_in_review_cohort, year: 2026, cutoff_on: Date.new(2026, 12, 31))).not_to(
        be_whole_year
      )
    end
  end

  describe "tracking the generation of the members' recaps" do
    it "is finished without pending members" do
      expect(build(:year_in_review_cohort, pending_user_ids: [])).to be_generation_finished
      expect(build(:year_in_review_cohort, pending_user_ids: [1])).not_to be_generation_finished
    end

    it "defaults to no pending members" do
      expect(create(:year_in_review_cohort).reload.pending_user_ids).to eq([])
    end

    it "removes a generated member from the pending ones, also when told twice" do
      cohort = create(:year_in_review_cohort, pending_user_ids: [3, 5, 8])
      other = create(:year_in_review_cohort, pending_user_ids: [3, 5])

      cohort.member_generated(5)
      cohort.member_generated(5)

      expect(cohort.reload.pending_user_ids).to eq([3, 8])
      expect(other.reload.pending_user_ids).to eq([3, 5])
    end

    it "removes the member without reading the cohort again" do
      cohort = create(:year_in_review_cohort, pending_user_ids: [3, 5])
      stale = described_class.find(cohort.id)
      cohort.member_generated(3)

      stale.member_generated(5)

      expect(cohort.reload.pending_user_ids).to eq([])
    end
  end

  describe "rankings" do
    let(:cohort) do
      create(
        :year_in_review_cohort,
        distributions: {
          "fills" => {
            "n" => 4,
            "hist" => [[9, 2], [14, 1], [100, 1]]
          },
          "usage_days" => {
            "n" => 0,
            "hist" => []
          }
        }
      ).reload
    end

    it "counts the share of people at or above a value, comparing values as numbers" do
      expect(cohort.top_share(:fills, 100)).to eq(0.25)
      expect(cohort.top_share(:fills, 14)).to eq(0.5)
      expect(cohort.top_share("fills", 9)).to eq(1.0)
    end

    it "counts ties as at or above the value" do
      expect(cohort.top_share(:fills, 9)).to eq(1.0)
    end

    it "looks up a value missing from the histogram" do
      expect(cohort.top_share(:fills, 10)).to eq(0.5)
      expect(cohort.top_share(:fills, 1)).to eq(1.0)
      expect(cohort.top_share(:fills, 101)).to eq(0.0)
    end

    it "has no share for zero, for no value, for an empty distribution or a missing metric" do
      expect(cohort.top_share(:fills, 0)).to be_nil
      expect(cohort.top_share(:fills, nil)).to be_nil
      expect(cohort.top_share(:usage_days, 5)).to be_nil
      expect(cohort.top_share(:distinct_inks_filled, 5)).to be_nil
    end

    it "puts a share into the smallest bucket that holds it, and none below the top half" do
      hist = [[1, 49], [2, 1], [3, 25], [4, 15], [5, 5], [6, 4], [7, 1]]
      cohort.update!(distributions: { "fills" => { "n" => 100, "hist" => hist } })
      cohort.reload

      expect((1..7).map { |value| cohort.ranking_bucket(:fills, value) }).to eq(
        [nil, nil, 50, 25, 10, 5, 1]
      )
    end

    it "has no bucket where there is no share" do
      expect(cohort.ranking_bucket(:fills, 0)).to be_nil
      expect(cohort.ranking_bucket(:usage_days, 3)).to be_nil
      expect(cohort.ranking_bucket(:distinct_inks_filled, 3)).to be_nil
    end
  end

  describe "#existing_link_ids" do
    it "returns the linked ids of the community page that still exist, in one query" do
      ink = create(:macro_cluster)
      deleted_ink = create(:macro_cluster)
      brand = create(:brand_cluster, id: deleted_ink.id + 1)
      pen = create(:pens_model, id: deleted_ink.id + 2)
      cohort =
        create(
          :year_in_review_cohort,
          community: {
            "top_inks" => [
              { "name" => "Ink", "macro_cluster_id" => ink.id },
              { "name" => "Gone", "macro_cluster_id" => deleted_ink.id }
            ],
            "colours" => {
              "swatches" => [{ "macro_cluster_id" => ink.id }]
            },
            "brands" => {
              "top" => [{ "brand_cluster_id" => brand.id }]
            },
            "pens" => {
              "top_models" => [{ "pens_model_id" => pen.id }]
            }
          }
        ).reload
      deleted_ink.destroy!

      ids = nil
      assert_queries_match(/SELECT/, count: 1) { ids = cohort.existing_link_ids }

      expect(ids).to eq(
        "macro_cluster_id" => Set[ink.id],
        "brand_cluster_id" => Set[brand.id],
        "pens_model_id" => Set[pen.id]
      )
    end

    it "makes no query without links" do
      cohort = create(:year_in_review_cohort, community: { "hero" => { "fills" => 3 } }).reload

      ids = nil
      assert_queries_match(/SELECT/, count: 0) { ids = cohort.existing_link_ids }

      expect(ids.values).to all(be_empty)
    end
  end

  it "deletes its recaps when it is destroyed" do
    cohort = create(:year_in_review_cohort)
    create(:year_in_review, cohort:)
    other = create(:year_in_review)

    cohort.destroy!

    expect(YearInReview.all).to eq([other])
  end

  it "deletes the stored share images of its recaps once it is destroyed" do
    cohort = create(:year_in_review_cohort)
    create(
      :year_in_review,
      cohort:,
      share_token: "Tok3n",
      share_images: {
        "landscape" => {
          "key" => "a.png",
          "url" => "https://cdn/a.png"
        },
        "run" => "abc"
      }
    )
    create(:year_in_review, cohort:)

    YearInReviewCohort.transaction do
      assert_queries_match(/FROM "year_in_reviews".* FOR UPDATE/, count: 1) { cohort.destroy! }
      expect(DeleteSpacesObjects.jobs).to be_empty
    end

    expect(DeleteSpacesObjects.jobs.sole["args"].sole).to eq(["a.png"])
  end
end
