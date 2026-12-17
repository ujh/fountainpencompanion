class SharedYearInReviewsController < ApplicationController
  def show
    recap = YearInReview.find_shared!(params[:token])
    raise ActiveRecord::RecordNotFound unless recap.shared_with?(current_user)

    @share = YearInReview::ShareCard.new(recap)
    response.headers["X-Robots-Tag"] = "noindex"
    respond_to do |format|
      format.html
      format.svg do
        expires_in 5.minutes
        render params[:size] == "story" ? "story" : "landscape", layout: false
      end
    end
  end
end
