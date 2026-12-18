class YearInReviewCommunitiesController < ApplicationController
  include VisibleYearInReviewCohort

  before_action :return_visitors_to_their_recap, unless: :user_signed_in?

  def show
    respond_to do |format|
      format.html do
        @community = @cohort.community.to_h
        @link_ids = @cohort.existing_link_ids
      end
      format.svg do
        expires_in 5.minutes
        render "card", layout: false
      end
    end
  end

  private

  def return_visitors_to_their_recap
    store_location_for(:user, year_in_review_path(@cohort.year)) if request.format.html?
  end
end
