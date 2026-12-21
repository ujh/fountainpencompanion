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
        render size, layout: false
      end
      format.png { send_png(recap) }
    end
  end

  private

  def size
    YearInReview::ShareImage.size_for(params[:size])
  end

  def send_png(recap)
    image = recap.share_image(size)
    png = SpacesDownload.new(key: image["key"]).perform if image
    raise ActiveRecord::RecordNotFound unless png

    response.headers["Cache-Control"] = "private, no-store"
    send_data png,
              type: YearInReview::ShareImage::CONTENT_TYPE,
              disposition: "attachment",
              filename: YearInReview::ShareImage.filename(recap.year, size)
  end
end
