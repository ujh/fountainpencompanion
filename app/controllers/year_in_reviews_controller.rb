class YearInReviewsController < ApplicationController
  include VisibleYearInReviewCohort

  before_action :authenticate_user!

  def show
    @recap = current_user.year_in_reviews.find_by(cohort: @cohort)
    if @recap
      @share = YearInReview::ShareCard.new(@recap)
      render :show
    else
      render :no_recap
    end
  end
end
