class YearInReviewsController < ApplicationController
  before_action :find_visible_cohort
  before_action :authenticate_user!

  def show
    @recap = current_user.year_in_reviews.find_by(cohort: @cohort)
    if @recap
      @tips = YearInReview::Tips.still_relevant(current_user, @recap.data["discover"])
      render :show
    else
      render :no_recap
    end
  end

  private

  def find_visible_cohort
    @cohort = YearInReviewCohort.find_by!(year: params[:year])
    raise ActiveRecord::RecordNotFound unless @cohort.visible_to?(current_user)
  end
end
