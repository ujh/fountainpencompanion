class YearInReviewCommunitiesController < ApplicationController
  include VisibleYearInReviewCohort

  def show
    @community = @cohort.community.to_h
    @link_ids = @cohort.existing_link_ids
  end
end
