class YearInReview::CommunityCard
  WIDTH = 1200
  HEIGHT = 630

  attr_accessor :cohort

  def initialize(cohort)
    self.cohort = cohort
  end

  def svg
    ApplicationController.render(
      template: "year_in_reviews/community_card",
      formats: [:svg],
      layout: false,
      assigns: {
        cohort:
      }
    )
  end

  def png
    require "vips"
    Vips::Image.svgload_buffer(svg).pngsave_buffer
  end
end
