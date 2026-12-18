require "aws-sdk-s3"

class SpacesUpload
  BUCKET = "fpc".freeze
  REGION = "nyc3".freeze
  ENDPOINT = "https://nyc3.digitaloceanspaces.com".freeze
  CDN_URL = "https://fpc.nyc3.cdn.digitaloceanspaces.com".freeze
  CACHE_CONTROL = "public, max-age=31536000, immutable".freeze
  LOCAL_FOLDER = "spaces-dev".freeze

  class MissingCredentials < StandardError
  end

  def self.default_client
    key = ENV["DO_SPACES_KEY"]
    secret = ENV["DO_SPACES_SECRET"]
    if key.present? && secret.present?
      Aws::S3::Client.new(
        region: REGION,
        endpoint: ENDPOINT,
        credentials: Aws::Credentials.new(key, secret),
        request_checksum_calculation: "when_required",
        response_checksum_validation: "when_required"
      )
    elsif Rails.env.production?
      raise MissingCredentials, "Set DO_SPACES_KEY and DO_SPACES_SECRET to upload to Spaces"
    end
  end

  def self.local_root
    Rails.public_path.join(LOCAL_FOLDER)
  end

  attr_accessor :key, :body, :content_type, :client

  def initialize(key:, body:, content_type:, client: self.class.default_client)
    self.key = key
    self.body = body
    self.content_type = content_type
    self.client = client
  end

  def perform
    client ? upload : write_locally
  end

  private

  def upload
    client.put_object(
      bucket: BUCKET,
      key:,
      body:,
      acl: "public-read",
      content_type:,
      cache_control: CACHE_CONTROL
    )
    "#{CDN_URL}/#{key}"
  end

  def write_locally
    path = self.class.local_root.join(key)
    FileUtils.mkdir_p(path.dirname)
    File.binwrite(path, body)
    url_helpers = Rails.application.routes.url_helpers
    "#{url_helpers.root_url(**Rails.application.config.action_mailer.default_url_options)}#{LOCAL_FOLDER}/#{key}"
  end
end
