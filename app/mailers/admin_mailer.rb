class AdminMailer < ApplicationMailer
  def agent_mail(subject, body)
    @body = body
    mail(to: "hello@fountainpencompanion.com", subject: subject)
  end

  def year_in_review_blog_post(cohort)
    @cohort = cohort
    mail(
      to: "hello@fountainpencompanion.com",
      subject: "Year in Review #{cohort.year}: the blog post is ready to publish"
    )
  end

  def patreon_badges_to_deliver(users)
    @users = users
    mail(
      to: "hello@fountainpencompanion.com",
      subject: "#{users.size} Patreon badge(s) to mark delivered"
    )
  end
end
