class YearInReviewsController < ApplicationController
  include VisibleYearInReviewCohort

  before_action :send_visitors_to_community

  def show
    @recap = current_user.year_in_reviews.find_by(cohort: @cohort)
    if @recap
      @tips = YearInReview::Tips.still_relevant(current_user, @recap.data["discover"])
      @share = YearInReview::ShareCard.new(@recap)
      render :show
    else
      render :no_recap
    end
  end

  private

  def send_visitors_to_community
    redirect_to year_in_review_community_path(@cohort.year) unless user_signed_in?
  end
end
