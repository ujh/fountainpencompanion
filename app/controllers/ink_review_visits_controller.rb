class InkReviewVisitsController < ApplicationController
  def show
    ink_review = InkReview.live.find(params[:ink_review_id])
    uri = ink_review.link_uri
    return head :not_found if uri.nil?

    ink_review.increment!(:clicks_count) if user_signed_in? && !current_user.admin?
    redirect_to uri.to_s, allow_other_host: true
  end
end
