class SpacesDelete
  attr_accessor :keys, :client, :bucket

  def initialize(keys:, client: SpacesUpload.default_client, bucket: SpacesUpload.default_bucket)
    self.keys = keys
    self.client = client
    self.bucket = bucket
  end

  def perform
    keys.uniq.each { |key| client.delete_object(bucket:, key:) }
  end
end
