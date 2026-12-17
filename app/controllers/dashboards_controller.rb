class DashboardsController < ApplicationController
  before_action :authenticate_user!

  def show
    @year_in_review_year = current_user.year_in_reviews.banner_year(on: Date.current)
  end
end
