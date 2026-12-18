require "rails_helper"

describe DeleteSpacesObjects do
  it "deletes the objects from the bucket" do
    objects = stub_spaces
    objects.merge!("a.png" => "PNG", "b.png" => "PNG", "c.png" => "PNG")

    described_class.new.perform(%w[a.png b.png])

    expect(objects.keys).to eq(%w[c.png])
  end

  it "keeps the objects a recap stores again, as a newer render uploaded them under the same name" do
    objects = stub_spaces
    objects.merge!("a.png" => "PNG", "b.png" => "PNG")
    create(
      :year_in_review,
      share_token: "Tok3n",
      share_images: {
        "landscape" => {
          "key" => "a.png",
          "url" => "https://cdn/a.png"
        },
        "run" => "abc"
      }
    )

    described_class.new.perform(%w[a.png b.png])

    expect(objects.keys).to eq(%w[a.png])
  end

  it "runs on the low queue" do
    described_class.perform_async(%w[a.png])

    expect(described_class.jobs.sole["queue"]).to eq("low")
  end
end
