class YearInReviewCommunitiesController < ApplicationController
  include VisibleYearInReviewCohort

  before_action :return_visitors_to_their_recap, unless: :user_signed_in?

  def show
    @community = @cohort.community.to_h
    @link_ids = @cohort.existing_link_ids
  end

  private

  def return_visitors_to_their_recap
    store_location_for(:user, year_in_review_path(@cohort.year))
  end
end
