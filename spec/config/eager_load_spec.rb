require "rails_helper"
require "open3"

RSpec.describe "eager loading the app" do
  it "loads neither libvips nor the AWS SDK, which only the jobs that upload a card use" do
    script = <<~RUBY
      Rails.application.eager_load!
      puts %w[vips aws-sdk-s3].map { |lib| $LOADED_FEATURES.grep(%r{/\#{lib}\\.rb\\z}).size }.join(",")
    RUBY

    output, status = Open3.capture2e("bin/rails", "runner", script, chdir: Rails.root.to_s)

    expect(status).to be_success, output
    expect(output.lines.last.strip).to eq("0,0")
  end
end
