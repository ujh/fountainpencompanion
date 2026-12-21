require "rails_helper"

describe YearInReview::HumanEdits do
  include ActiveSupport::Testing::TimeHelpers

  let(:from) { Time.utc(2026) }
  let(:to) { Time.utc(2027) }
  let(:editor) { create(:user) }
  let(:in_year) { Time.utc(2026, 6, 1) }

  subject(:human_edits) { described_class.new(from:, to:) }

  def edit(record, by: editor, at: in_year, **attributes)
    travel_to(at) { PaperTrail.request(whodunnit: by&.id&.to_s) { record.update!(**attributes) } }
  end

  def counts_for(user)
    human_edits.counts_by_user.fetch(user.id)
  end

  describe "#counts_by_user" do
    it "sorts ink edits into descriptions, first descriptions, name fixes and colours" do
      described = create(:macro_cluster, description: "Old text")
      undescribed = create(:macro_cluster)
      renamed = create(:macro_cluster)
      recoloured = create(:macro_cluster)

      edit(described, description: "Better text")
      edit(undescribed, description: "First text")
      edit(renamed, manual_ink_name: "Fixed name")
      edit(recoloured, ignored_colors: ["#000000"])

      expect(counts_for(editor)).to eq(
        "all" => 4,
        "ink_descriptions" => 2,
        "first_ink_descriptions" => 1,
        "brand_descriptions" => 0,
        "first_brand_descriptions" => 0,
        "name_fixes" => 1,
        "colour_cleanups" => 1
      )
    end

    it "counts every manual name field and the empty line name flag as name fixes" do
      clusters = create_list(:macro_cluster, 4)

      edit(clusters[0], manual_brand_name: "Brand")
      edit(clusters[1], manual_line_name: "Line")
      edit(clusters[2], manual_ink_name: "Ink")
      edit(clusters[3], line_name_is_empty: true)

      expect(counts_for(editor)["name_fixes"]).to eq(4)
    end

    it "sorts brand descriptions apart from ink descriptions" do
      described = create(:brand_cluster, description: "Old text")
      undescribed = create(:brand_cluster)

      edit(described, description: "Better text")
      edit(undescribed, description: "First text")

      expect(counts_for(editor)).to include(
        "all" => 2,
        "ink_descriptions" => 0,
        "brand_descriptions" => 2,
        "first_brand_descriptions" => 1
      )
    end

    it "counts a description that replaced a NULL description as a first description" do
      cluster = create(:macro_cluster)
      cluster.update_column(:description, nil)

      edit(cluster, description: "First text")

      expect(counts_for(editor)["first_ink_descriptions"]).to eq(1)
    end

    it "does not count a description containing a line that looks like another field" do
      cluster = create(:macro_cluster, description: "Old text")

      edit(cluster, description: "Line one\nmanual_ink_name: fake\nignored_colors: fake")

      expect(counts_for(editor)).to include(
        "ink_descriptions" => 1,
        "name_fixes" => 0,
        "colour_cleanups" => 0
      )
    end

    describe "removed descriptions" do
      it "counts an edit that empties or removes a description, but not as a description" do
        emptied = create(:macro_cluster, description: "Old text")
        removed = create(:macro_cluster, description: "Old text")
        brand = create(:brand_cluster, description: "Old text")

        edit(emptied, description: "")
        edit(removed, description: nil)
        edit(brand, description: "")

        expect(counts_for(editor)).to include(
          "all" => 3,
          "ink_descriptions" => 0,
          "first_ink_descriptions" => 0,
          "brand_descriptions" => 0
        )
      end

      it "recognises the removal of a multi-line description with blank and dash lines" do
        removed = create(:macro_cluster, description: "Line one\n\n- a list item\n-\nLast line")
        replaced = create(:macro_cluster, description: "Line one\n\n- a list item\n-\nLast line")

        edit(removed, description: "")
        edit(replaced, description: "New text")

        expect(counts_for(editor)).to include("all" => 2, "ink_descriptions" => 1)
      end

      it "counts a new description whose lines look like empty list items" do
        cluster = create(:macro_cluster)

        edit(cluster, description: "Text\n-\n- ''")

        expect(counts_for(editor)).to include(
          "ink_descriptions" => 1,
          "first_ink_descriptions" => 1
        )
      end

      it "still counts the other fields of an edit that removed the description" do
        cluster = create(:macro_cluster, description: "Old text")

        edit(cluster, description: "", manual_ink_name: "Fixed", ignored_colors: ["#000000"])

        expect(counts_for(editor)).to include(
          "all" => 1,
          "ink_descriptions" => 0,
          "name_fixes" => 1,
          "colour_cleanups" => 1
        )
      end

      it "leaves removals out of the description totals" do
        cluster = create(:macro_cluster, description: "Old text")

        edit(cluster, description: "")

        expect(human_edits.totals["all"]).to eq("versions" => 1, "editors" => 1, "items" => 1)
        expect(human_edits.totals["ink_descriptions"]).to eq(
          "versions" => 0,
          "editors" => 0,
          "items" => 0
        )
      end
    end

    it "counts an edit that changes several fields in each of their categories once" do
      cluster = create(:macro_cluster)

      edit(
        cluster,
        description: "First text",
        manual_ink_name: "Fixed",
        ignored_colors: ["#000000"]
      )

      expect(counts_for(editor)).to include(
        "all" => 1,
        "ink_descriptions" => 1,
        "first_ink_descriptions" => 1,
        "name_fixes" => 1,
        "colour_cleanups" => 1
      )
    end

    it "counts distinct items, not versions" do
      cluster = create(:macro_cluster)

      edit(cluster, description: "First text")
      edit(cluster, description: "Second text")
      edit(cluster, manual_ink_name: "Fixed")
      edit(cluster, manual_ink_name: "Fixed again")

      expect(counts_for(editor)).to include(
        "all" => 1,
        "ink_descriptions" => 1,
        "first_ink_descriptions" => 1,
        "name_fixes" => 1
      )
    end

    it "keeps a macro and a brand cluster with the same id apart" do
      brand = create(:brand_cluster)
      ink = create(:macro_cluster)
      ink.update_column(:id, brand.id)
      ink = MacroCluster.find(brand.id)

      edit(brand, description: "Brand text")
      edit(ink, description: "Ink text")

      expect(counts_for(editor)["all"]).to eq(2)
    end

    it "still counts edits on clusters that were destroyed later" do
      cluster = create(:macro_cluster)
      edit(cluster, description: "First text")

      cluster.destroy!

      expect(counts_for(editor)).to include("all" => 1, "first_ink_descriptions" => 1)
    end

    it "counts each editor separately, keyed by integer user id" do
      other = create(:user)
      cluster = create(:macro_cluster)

      edit(cluster, description: "First text")
      edit(cluster, description: "Second text", by: other)

      counts = human_edits.counts_by_user

      expect(counts.keys).to contain_exactly(editor.id, other.id)
      expect(counts[editor.id]["first_ink_descriptions"]).to eq(1)
      expect(counts[other.id]).to include("ink_descriptions" => 1, "first_ink_descriptions" => 0)
    end

    it "only counts edits inside the window" do
      cluster = create(:macro_cluster)

      edit(cluster, description: "Last year", at: Time.utc(2025, 12, 31, 23, 59, 59))
      edit(cluster, description: "First second", at: Time.utc(2026, 1, 1))
      edit(cluster, manual_ink_name: "Next year", at: Time.utc(2027, 1, 1))

      expect(counts_for(editor)).to include("all" => 1, "ink_descriptions" => 1, "name_fixes" => 0)
    end

    it "limits the result to the given users" do
      other = create(:user)
      cluster = create(:macro_cluster)
      edit(cluster, description: "First text")
      edit(cluster, description: "Second text", by: other)

      scoped = described_class.new(from:, to:, user_ids: [other.id]).counts_by_user

      expect(scoped).to eq(other.id => human_edits.counts_by_user[other.id])
    end

    describe "system and non-human edits" do
      let(:cluster) { create(:macro_cluster) }

      it "ignores edits without a whodunnit" do
        edit(cluster, description: "System text", by: nil)

        expect(cluster.versions.where(event: "update").count).to eq(1)
        expect(human_edits.counts_by_user).to be_empty
      end

      it "ignores edits by spam users" do
        spammer = create(:user, spam: true)

        edit(cluster, description: "Spam text", by: spammer)

        expect(human_edits.counts_by_user).to be_empty
      end

      it "counts edits by users whose spam flag is NULL" do
        unflagged = create(:user).tap { |user| user.update_column(:spam, nil) }

        edit(cluster, description: "Text", by: unflagged)

        expect(human_edits.counts_by_user.keys).to eq([unflagged.id])
      end

      it "counts edits by admins made through the public edit form" do
        admin = create(:user, :admin)

        edit(cluster, description: "Admin text", by: admin)

        expect(human_edits.counts_by_user.keys).to eq([admin.id])
      end

      it "ignores edits by deleted users" do
        edit(cluster, description: "Text")

        editor.destroy!

        expect(human_edits.counts_by_user).to be_empty
      end

      it "ignores a whodunnit that is not a plain user id" do
        travel_to(in_year) do
          PaperTrail.request(whodunnit: "#{editor.id} console") do
            cluster.update!(description: "Text")
          end
          PaperTrail.request(whodunnit: "0#{editor.id}") { cluster.update!(description: "More") }
        end

        expect(human_edits.counts_by_user).to be_empty
      end

      it "ignores create and destroy events" do
        travel_to(in_year) do
          PaperTrail.request(whodunnit: editor.id.to_s) do
            create(:macro_cluster, description: "Created").destroy!
          end
        end

        expect(human_edits.counts_by_user).to be_empty
      end

      it "ignores versions of other item types" do
        PaperTrail::Version.create!(
          item_type: "CollectedInk",
          item_id: 1,
          event: "update",
          whodunnit: editor.id.to_s,
          object_changes: "---\ndescription:\n- ''\n- Text\n",
          created_at: in_year
        )

        expect(human_edits.counts_by_user).to be_empty
      end
    end
  end

  describe "#totals" do
    it "counts versions, editors and distinct items per category" do
      other = create(:user)
      ink = create(:macro_cluster)
      brand = create(:brand_cluster)

      edit(ink, description: "First text")
      edit(ink, description: "Second text", by: other)
      edit(ink, ignored_colors: ["#000000"], by: other)
      edit(brand, description: "Brand text")

      totals = human_edits.totals

      expect(totals["all"]).to eq("versions" => 4, "editors" => 2, "items" => 2)
      expect(totals["ink_descriptions"]).to eq("versions" => 2, "editors" => 2, "items" => 1)
      expect(totals["first_ink_descriptions"]).to eq("versions" => 1, "editors" => 1, "items" => 1)
      expect(totals["brand_descriptions"]).to eq("versions" => 1, "editors" => 1, "items" => 1)
      expect(totals["first_brand_descriptions"]).to eq(
        "versions" => 1,
        "editors" => 1,
        "items" => 1
      )
      expect(totals["name_fixes"]).to eq("versions" => 0, "editors" => 0, "items" => 0)
      expect(totals["colour_cleanups"]).to eq("versions" => 1, "editors" => 1, "items" => 1)
    end

    it "returns zeros when nobody edited anything" do
      expect(human_edits.totals.values).to all(eq("versions" => 0, "editors" => 0, "items" => 0))
    end
  end
end
