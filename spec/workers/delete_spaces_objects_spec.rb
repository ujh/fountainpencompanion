require "rails_helper"

describe DeleteSpacesObjects do
  it "deletes the objects from the bucket" do
    objects = stub_spaces
    objects.merge!("a.png" => "PNG", "b.png" => "PNG", "c.png" => "PNG")

    described_class.new.perform(%w[a.png b.png])

    expect(objects.keys).to eq(%w[c.png])
  end

  it "runs on the low queue" do
    described_class.perform_async(%w[a.png])

    expect(described_class.jobs.sole["queue"]).to eq("low")
  end
end
