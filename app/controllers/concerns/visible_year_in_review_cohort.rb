module VisibleYearInReviewCohort
  extend ActiveSupport::Concern

  included { before_action :find_visible_cohort }

  private

  def find_visible_cohort
    @cohort = YearInReviewCohort.find_by!(year: params[:year])
    raise ActiveRecord::RecordNotFound unless @cohort.visible_to?(current_user)
  end
end
