class SpacesUpload
  BUCKET = "fpc".freeze
  REGION = "nyc3".freeze
  ENDPOINT = "https://nyc3.digitaloceanspaces.com".freeze
  PUBLIC_URL = "https://fpc.nyc3.cdn.digitaloceanspaces.com".freeze
  CACHE_CONTROL = "public, max-age=31536000, immutable".freeze

  class MissingCredentials < StandardError
  end

  def self.default_client(env = ENV, options = {})
    require "aws-sdk-s3"

    key = env["DO_SPACES_KEY"]
    secret = env["DO_SPACES_SECRET"]
    if key.blank? || secret.blank?
      raise MissingCredentials, "Set DO_SPACES_KEY and DO_SPACES_SECRET to upload to Spaces"
    end

    endpoint = env["DO_SPACES_ENDPOINT"].presence
    Aws::S3::Client.new(
      region: REGION,
      endpoint: endpoint || ENDPOINT,
      force_path_style: endpoint.present?,
      credentials: Aws::Credentials.new(key, secret),
      request_checksum_calculation: "when_required",
      response_checksum_validation: "when_required",
      **options
    )
  end

  def self.default_bucket(env = ENV)
    env["DO_SPACES_BUCKET"].presence || BUCKET
  end

  def self.default_public_url(env = ENV)
    env["DO_SPACES_PUBLIC_URL"].presence || PUBLIC_URL
  end

  attr_accessor :key, :body, :content_type, :client, :bucket, :public_url, :max_age

  def initialize(
    key:,
    body:,
    content_type:,
    client: self.class.default_client,
    bucket: self.class.default_bucket,
    public_url: self.class.default_public_url,
    max_age: nil
  )
    self.key = key
    self.body = body
    self.content_type = content_type
    self.client = client
    self.bucket = bucket
    self.public_url = public_url
    self.max_age = max_age
  end

  def perform
    client.put_object(bucket:, key:, body:, acl: "public-read", content_type:, **cache_options)
    "#{public_url.delete_suffix("/")}/#{key}"
  end

  private

  def cache_options
    return { cache_control: CACHE_CONTROL } unless max_age

    { cache_control: "public, max-age=#{max_age}", metadata: { "max-age" => max_age.to_s } }
  end
end
