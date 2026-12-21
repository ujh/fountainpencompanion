class YearInReviewSharesController < ApplicationController
  include VisibleYearInReviewCohort

  before_action :authenticate_user!
  before_action :find_recap

  def update
    if YearInReview::UpdateShare.new(@recap, share_params).perform
      flash[:notice] = (
        @recap.share_token ? "Your share card is saved." : "Your choices are saved."
      )
    else
      flash[:alert] = "Your share card could not be saved. Please try again."
    end
    redirect_to year_in_review_path(@cohort.year, anchor: "year-in-review-share")
  end

  def destroy
    YearInReview::UpdateShare.new(@recap, published: false).perform
    flash[:notice] = "You stopped sharing. The old link no longer works."
    redirect_to year_in_review_path(@cohort.year, anchor: "year-in-review-share")
  end

  private

  def find_recap
    @recap = current_user.year_in_reviews.find_by!(cohort: @cohort)
  end

  def share_params
    share = params.fetch(:share, {})
    return {} unless share.is_a?(ActionController::Parameters)

    share.permit(*YearInReview::UpdateShare::OPTIONS, :published)
  end
end
