require "rails_helper"

RSpec::Matchers.define_negated_matcher :exclude, :include

describe YearInReview::StoreShareImages do
  include YearInReviewRecapData

  let(:cohort) { create(:year_in_review_cohort, :released, year: 2025) }
  let(:user) { create(:user, name: "Ink Fan", email: "ink.fan@example.com") }
  let(:ink) { create(:collected_ink, user:, brand_name: "Diamine", ink_name: "Shared Blue") }
  let!(:objects) { stub_spaces }

  def share_data
    {
      "schema_version" => 1,
      "year" => 2025,
      "sections" => {
        "your_year" => [
          recap_card("fills", "fills" => 45, "inks" => 6),
          recap_card(
            "favourites",
            "ink" =>
              recap_ink("Diamine Shared Blue", "collected_ink_id" => ink.id, "hex" => "#1a2b3c")
          )
        ]
      },
      "favourite_pen" => recap_pen("Lamy Safari")
    }
  end

  def published_recap(share_options: { "pen" => true, "name" => false })
    create(
      :year_in_review,
      user:,
      cohort:,
      share_data:,
      share_options:,
      share_token: "Tok3n",
      published_at: Time.current
    )
  end

  def store(recap)
    described_class.new(recap).perform.tap { recap.reload }
  end

  def svgs
    captured = []
    allow(Vips::Image).to receive(:svgload_buffer).and_wrap_original do |original, svg|
      captured << svg
      original.call(svg)
    end
    captured
  end

  def stored_keys(recap)
    YearInReview.stored_share_image_keys(recap.share_images)
  end

  def deleted_keys
    DeleteSpacesObjects.jobs.flat_map { |job| job["args"].first }
  end

  before { require "vips" }

  describe "a published recap" do
    it "uploads both sizes as PNGs named by token, size, digest and run and stores their URLs" do
      recap = published_recap

      expect(store(recap)).to be(true)

      landscape = recap.share_images["landscape"]
      story = recap.share_images["story"]
      expect(landscape["key"]).to match(
        %r{\Ayear-in-review/2025/share/Tok3n-landscape-\h{16}-\h{16}\.png\z}
      )
      expect(story["key"]).to match(
        %r{\Ayear-in-review/2025/share/Tok3n-story-\h{16}-\h{16}\.png\z}
      )
      expect(landscape["url"]).to eq(
        "https://fpc.nyc3.cdn.digitaloceanspaces.com/#{landscape["key"]}"
      )
      expect(objects.keys).to contain_exactly(landscape["key"], story["key"])
      expect(objects.values).to all(start_with(SpacesHelpers::PNG_SIGNATURE))
      expect(Vips::Image.new_from_buffer(objects[landscape["key"]], "").size).to eq([1200, 630])
      expect(Vips::Image.new_from_buffer(objects[story["key"]], "").size).to eq([1080, 1920])
      expect(DeleteSpacesObjects.jobs).to be_empty
    end

    it "uploads public files cached for five minutes, so a withdrawn card leaves the CDN soon" do
      store(published_recap)

      expect(SpacesUpload.default_client.api_requests.map { _1[:params] }).to all(
        include(
          acl: "public-read",
          content_type: "image/png",
          cache_control: "public, max-age=300",
          metadata: {
            "max-age" => "300"
          }
        )
      )
    end

    it "renders the share card through ShareCard, with the member's choices" do
      captured = svgs
      store(published_recap)

      expect(captured.size).to eq(2)
      expect(captured).to all(include("Diamine Shared Blue", "#1a2b3c", "Lamy Safari"))
      expect(captured).to all(exclude("Ink Fan"))
    end

    it "stores the digest of each image without the avatar, so the pages can tell it is current" do
      stub_gravatar
      recap = published_recap(share_options: { "pen" => true, "name" => true })
      store(recap)

      share = YearInReview::ShareCard.new(recap.reload)
      YearInReview::ShareImage::SIZES.each_key do |size|
        expect(recap.share_images[size]["preview"]).to eq(
          YearInReview::ShareImage.new(share, size:).digest
        )
      end
      expect(recap.share_images["landscape"]["key"]).not_to include(
        YearInReview::ShareImage.new(share, size: "landscape").digest
      )
    end

    it "uploads nothing again while what the images show is unchanged" do
      recap = published_recap
      store(recap)
      stored = recap.share_images
      uploads = SpacesUpload.default_client.api_requests.size

      expect(store(recap)).to be(true)

      expect(recap.share_images.except("run")).to eq(stored.except("run"))
      expect(SpacesUpload.default_client.api_requests.size).to eq(uploads)
      expect(DeleteSpacesObjects.jobs).to be_empty
    end

    %w[private deleted].each do |what|
      it "renders new images without an ink once it is #{what}, then deletes the old ones" do
        recap = published_recap
        store(recap)
        old_keys = stored_keys(recap)
        what == "private" ? ink.update!(private: true) : ink.destroy!
        captured = svgs

        expect(store(recap)).to be(true)

        new_keys = stored_keys(recap)
        expect(new_keys & old_keys).to be_empty
        expect(captured.size).to eq(2)
        captured.each do |svg|
          expect(svg).not_to include("Shared Blue")
          expect(svg).not_to include("Diamine")
          expect(svg).not_to include("#1a2b3c")
        end
        expect(deleted_keys).to match_array(old_keys)
        DeleteSpacesObjects.drain
        expect(objects.keys).to match_array(new_keys)
      end
    end
  end

  describe "the member's name and avatar" do
    it "fetches no avatar and shows no name while the name is off" do
      gravatar = stub_gravatar
      captured = svgs

      store(published_recap)

      expect(gravatar).not_to have_been_requested
      expect(captured).to all(exclude("Ink Fan", %(class="avatar"), "gravatar"))
    end

    it "embeds the Gravatar next to the name as a data URI, never its address" do
      gravatar = stub_gravatar(body: SpacesHelpers::PNG_SIGNATURE + "avatar bytes")
      captured = svgs

      store(published_recap(share_options: { "pen" => true, "name" => true }))

      expect(gravatar).to have_been_requested.once
      data_uri =
        "data:image/png;base64,#{Base64.strict_encode64(SpacesHelpers::PNG_SIGNATURE + "avatar bytes")}"
      expect(captured).to all(include("by Ink Fan", %(href="#{data_uri}")))
      hash = Digest::MD5.hexdigest("ink.fan@example.com")
      expect(captured).to all(exclude("gravatar", hash))
    end

    it "draws the name without an avatar when the Gravatar cannot be fetched" do
      stub_request(:get, /gravatar\.com/).to_timeout
      captured = svgs
      recap = published_recap(share_options: { "pen" => true, "name" => true })

      expect(store(recap)).to be(true)

      expect(captured).to all(include("by Ink Fan"))
      expect(captured).to all(exclude(%(class="avatar")))
      expect(recap.share_images.keys).to contain_exactly("landscape", "story", "run")
    end

    it "fetches no avatar for a member without a name, who shows up as Anonymous" do
      user.update!(name: "")
      gravatar = stub_gravatar
      captured = svgs

      store(published_recap(share_options: { "pen" => true, "name" => true }))

      expect(gravatar).not_to have_been_requested
      expect(captured).to all(include("by Anonymous"))
      expect(captured).to all(exclude(%(class="avatar")))
    end

    it "renders new images once the name is turned off" do
      stub_gravatar
      recap = published_recap(share_options: { "pen" => true, "name" => true })
      store(recap)
      old_keys = stored_keys(recap)
      recap.update!(share_options: { "pen" => true, "name" => false })
      captured = svgs

      store(recap)

      expect(captured).to all(exclude("Ink Fan", %(class="avatar")))
      expect(deleted_keys).to match_array(old_keys)
    end

    it "keeps the images it stores when a choice comes back while the old files are being deleted" do
      stub_gravatar
      recap = published_recap(share_options: { "pen" => true, "name" => true })
      store(recap)
      recap.update!(share_options: { "pen" => true, "name" => false })
      store(recap)
      recap.update!(share_options: { "pen" => true, "name" => true })
      allow(SpacesUpload).to receive(:new).and_wrap_original do |original, **args|
        upload = original.call(**args)
        allow(upload).to receive(:perform).and_wrap_original do |perform|
          perform.call.tap { DeleteSpacesObjects.drain }
        end
        upload
      end

      store(recap)

      DeleteSpacesObjects.drain
      expect(objects.keys).to match_array(stored_keys(recap))
    end
  end

  it "stores the images of a member whose spam and bot flags are not set, as the population counts them" do
    recap = published_recap
    User.where(id: user.id).update_all(spam: nil, bot: nil)

    expect(store(YearInReview.includes(:user).find(recap.id))).to be(true)

    expect(YearInReview.find(recap.id).share_images.keys).to contain_exactly(
      "landscape",
      "story",
      "run"
    )
  end

  describe "a recap that is not shared" do
    it "deletes the stored images and clears their URLs once sharing stopped" do
      recap = published_recap
      store(recap)
      keys = stored_keys(recap)
      recap.update!(share_token: nil, published_at: nil)

      expect(store(recap)).to be(true)

      expect(recap.share_images).to eq({})
      expect(deleted_keys).to match_array(keys)
      DeleteSpacesObjects.drain
      expect(objects).to be_empty
    end

    it "deletes the stored images of a member marked as spam" do
      recap = published_recap
      store(recap)
      user.update!(spam: true)

      store(recap)

      expect(recap.share_images).to eq({})
      expect(deleted_keys.size).to eq(2)
    end

    it "does nothing without stored images" do
      recap = create(:year_in_review, user:, cohort:, share_data:)

      expect(store(recap)).to be(true)

      expect(SpacesUpload.default_client.api_requests).to be_empty
      expect(DeleteSpacesObjects.jobs).to be_empty
    end

    it "renders new images under the new token when published again" do
      recap = published_recap
      store(recap)
      old_keys = stored_keys(recap)
      recap.update!(share_token: "N3wTok3n")

      store(recap)

      expect(stored_keys(recap)).to all(include("/share/N3wTok3n-"))
      expect(deleted_keys).to match_array(old_keys)
    end
  end

  describe "a run that fails" do
    it "deletes what it uploaded when a later upload fails" do
      recap = published_recap
      uploads = 0
      allow(SpacesUpload).to receive(:new).and_wrap_original do |original, **args|
        uploads += 1
        raise Aws::S3::Errors::ServiceUnavailable.new(nil, "down") if uploads == 2

        original.call(**args)
      end

      expect { store(recap) }.to raise_error(Aws::S3::Errors::ServiceUnavailable)

      expect(recap.reload.share_images).to eq({})
      expect(deleted_keys.size).to eq(2)
      DeleteSpacesObjects.drain
      expect(objects).to be_empty
    end

    it "deletes what it uploaded when it cannot store the result" do
      recap = published_recap
      allow_any_instance_of(ActiveRecord::Relation).to receive(:update_all).and_raise(
        ActiveRecord::ConnectionFailed
      )

      expect { store(recap) }.to raise_error(ActiveRecord::ConnectionFailed)

      expect(deleted_keys.size).to eq(2)
      DeleteSpacesObjects.drain
      expect(objects).to be_empty
    end
  end

  describe "a recap that changed while the images were rendered" do
    it "keeps what the other change stored, deletes only its own uploads and says so" do
      recap = published_recap
      operation = described_class.new(recap)
      YearInReview.where(id: recap.id).update_all(share_token: nil, published_at: nil)

      expect(operation.perform).to be(false)

      expect(recap.reload.share_images).to eq({})
      expect(objects.keys).to match_array(deleted_keys)
      expect(deleted_keys.size).to eq(2)
    end

    it "does not store what an older state showed over what a newer run found unchanged" do
      stub_gravatar
      recap = published_recap
      store(recap)
      hidden = recap.share_images.except("run")
      recap.update!(share_options: { "pen" => true, "name" => true })
      older = described_class.new(YearInReview.find(recap.id))
      recap.update!(share_options: { "pen" => true, "name" => false })
      newer = described_class.new(YearInReview.find(recap.id))

      expect(newer.perform).to be(true)
      expect(older.perform).to be(false)

      expect(recap.reload.share_images.except("run")).to eq(hidden)
      DeleteSpacesObjects.drain
      expect(objects.keys).to match_array(stored_keys(recap))
    end

    it "stores nothing for a member marked as spam while it rendered" do
      recap = published_recap
      operation = described_class.new(YearInReview.includes(:user).find(recap.id))
      User.find(user.id).update!(spam: true)

      expect(operation.perform).to be(false)

      expect(recap.reload.share_images).to eq({})
      expect(deleted_keys.size).to eq(2)
      DeleteSpacesObjects.drain
      expect(objects).to be_empty
    end

    it "deletes only its own uploads, never the images another run stored for the same state" do
      recap = published_recap
      other = YearInReview.find(recap.id)
      operation = described_class.new(recap)
      described_class.new(other).perform

      expect(operation.perform).to be(false)

      expect(deleted_keys.size).to eq(2)
      expect(deleted_keys).to exclude(*stored_keys(recap.reload))
      DeleteSpacesObjects.drain
      expect(objects.keys).to match_array(stored_keys(recap))
    end
  end
end
