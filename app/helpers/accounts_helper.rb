module AccountsHelper
  def profile_image_for(user, size: 500)
    image_tag(profile_image_url(user, size: size))
  end

  def profile_image(size: 500)
    image_tag(profile_image_url(current_user, size: size))
  end

  def profile_image_url(user, size:)
    user.profile_image_url(size:)
  end
end
