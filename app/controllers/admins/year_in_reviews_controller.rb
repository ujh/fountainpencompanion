class Admins::YearInReviewsController < Admins::BaseController
  SAMPLES_PER_PROFILE = 3

  def index
    @cohorts =
      YearInReviewCohort
        .select(
          :id,
          :year,
          :generated_at,
          :cutoff_on,
          :released_at,
          :user_count,
          :pending_user_ids,
          :community_image_url,
          :community,
          :blog_post_id
        )
        .includes(:blog_post)
        .order(year: :desc)
    @profile_counts = YearInReview.group(:year_in_review_cohort_id, :profile).count
    @samples =
      YearInReview
        .samples(per_profile: SAMPLES_PER_PROFILE)
        .group_by { |recap| [recap.year_in_review_cohort_id, recap.profile] }
  end

  def show
    @cohort = YearInReviewCohort.find_by!(year: params[:year])
    @member = User.find(params[:user_id])
    @recap =
      @member.year_in_reviews.find_by(cohort: @cohort) ||
        YearInReview::Build.new(user: @member, cohort: @cohort).preview
    @tips = YearInReview::Tips.still_relevant(@member, @recap.data["discover"]) if @recap
    render layout: "application"
  end
end
