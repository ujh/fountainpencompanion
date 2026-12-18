class SpacesDownload
  TIMEOUTS = { http_open_timeout: 2, http_read_timeout: 5, retry_limit: 1 }.freeze

  attr_accessor :key, :client, :bucket

  def initialize(
    key:,
    client: SpacesUpload.default_client(ENV, TIMEOUTS),
    bucket: SpacesUpload.default_bucket
  )
    self.key = key
    self.client = client
    self.bucket = bucket
  end

  def perform
    client.get_object(bucket:, key:).body.read
  rescue Aws::S3::Errors::NoSuchKey
    nil
  end
end
