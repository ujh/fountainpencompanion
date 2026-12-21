require "aws-sdk-s3"

ENV.keys.grep(/\ADO_SPACES_/).each { |name| ENV.delete(name) }

module SpacesHelpers
  PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b

  def stub_spaces
    objects = {}
    client =
      Aws::S3::Client.new(stub_responses: true, request_checksum_calculation: "when_required")
    client.stub_responses(
      :put_object,
      lambda do |context|
        objects[context.params[:key]] = context.params[:body]
        {}
      end
    )
    client.stub_responses(
      :get_object,
      lambda do |context|
        key = context.params[:key]
        objects.key?(key) ? { body: objects[key] } : "NoSuchKey"
      end
    )
    client.stub_responses(
      :delete_object,
      lambda do |context|
        objects.delete(context.params[:key])
        {}
      end
    )
    allow(SpacesUpload).to receive(:default_client).and_return(client)
    objects
  end

  def stub_gravatar(body: PNG_SIGNATURE + "avatar", status: 200)
    stub_request(:get, %r{\Ahttps://www\.gravatar\.com/avatar/}).to_return(status:, body:)
  end
end

RSpec.configure { |config| config.include SpacesHelpers }
