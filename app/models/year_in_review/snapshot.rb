class YearInReview::Snapshot
  Ink =
    Data.define(
      :id,
      :brand_name,
      :line_name,
      :ink_name,
      :kind,
      :private,
      :hex,
      :created_at,
      :archived_on,
      :simplified_brand_name,
      :macro_cluster_id,
      :cluster_name,
      :brand_cluster_id,
      :brand_cluster_name
    ) do
      def public? = private == false

      def name = cluster_name.presence || [brand_name, line_name, ink_name].compact_blank.join(" ")

      def brand_key
        brand_cluster_id ? [:brand_cluster, brand_cluster_id] : [:brand, simplified_brand_name]
      end
    end

  Pen =
    Data.define(
      :id,
      :brand,
      :model,
      :nib,
      :created_at,
      :archived_on,
      :pens_model_id,
      :model_name,
      :pens_brand_id
    ) do
      def name = [brand, model].compact_blank.join(" ")

      def brand_key = brand.to_s.strip.downcase
    end

  attr_accessor :user, :window

  def initialize(user:, window:)
    self.user = user
    self.window = window
  end

  def inks
    @inks ||= ink_rows.map { |row| ink_from(row) }
  end

  def pens
    @pens ||=
      pen_rows.map do |*values, model_name, pens_brand_id|
        Pen.new(*values, model_name.presence, pens_brand_id)
      end
  end

  def ink(id) = inks_by_id[id]

  def pen(id) = pens_by_id[id]

  def collection_inks
    @collection_inks ||= inks.select { |ink| in_collection?(ink) }
  end

  def collection_pens
    @collection_pens ||= pens.select { |pen| in_collection?(pen) }
  end

  def added_before_cutoff(items) = items.select { |item| item.created_at < window.times.end }

  def fills
    @fills ||=
      CurrentlyInked
        .where(user_id: user.id, inked_on: window.dates)
        .group(:collected_ink_id, :collected_pen_id)
        .count
  end

  def public_top_pairing
    fills_table = CurrentlyInked.arel_table
    days = Arel::Nodes::Count.new([UsageRecord.arel_table[:used_on]], true)
    ink_id, pen_id, pair_days =
      UsageRecord
        .joins(currently_inked: :collected_ink)
        .where(currently_inked: { user_id: user.id }, used_on: window.dates)
        .where(collected_inks: { private: false })
        .group(fills_table[:collected_ink_id], fills_table[:collected_pen_id])
        .pluck(fills_table[:collected_ink_id], fills_table[:collected_pen_id], days)
        .min_by { |ink, pen, count| [-count, ink, pen] }
    { collected_ink_id: ink_id, collected_pen_id: pen_id, days: pair_days } if ink_id
  end

  def ink_owners(macro_cluster_ids)
    return {} if macro_cluster_ids.empty?

    (@ink_owners ||= {})[macro_cluster_ids.sort] ||= count_ink_owners(macro_cluster_ids)
  end

  def pen_model_owners(model_ids) = pen_owners(Pens::Model.arel_table[:id], model_ids)

  def pen_brand_owners(brand_ids) = pen_owners(Pens::Model.arel_table[:pens_brand_id], brand_ids)

  def pen_brand_id(pen) = pen.pens_brand_id || brand_ids_by_text[pen.brand_key]

  def pen_brand_names(brand_ids)
    return {} if brand_ids.empty?

    Pens::Brand.where(id: brand_ids).pluck(:id, :name).to_h
  end

  def catalogue_reach
    @catalogue_reach ||= count_catalogue_reach
  end

  private

  def count_ink_owners(macro_cluster_ids)
    macro_cluster_id = MicroCluster.arel_table[:macro_cluster_id]
    YearInReview::Activity
      .clustered_inks
      .where(private: false, created_at: ...window.times.end)
      .where(micro_clusters: { macro_cluster_id: macro_cluster_ids })
      .group(macro_cluster_id)
      .pluck(macro_cluster_id, distinct_count(CollectedInk.arel_table[:user_id]))
      .to_h
  end

  def count_catalogue_reach
    edited =
      YearInReview::HumanEdits
        .new(from: window.times.begin, to: window.times.end, user_ids: [user.id])
        .versions
        .where(item_type: "MacroCluster")
        .select(:item_id)
    YearInReview::Activity
      .clustered_inks
      .where(private: false, created_at: ...window.times.end)
      .where(micro_clusters: { macro_cluster_id: edited })
      .where.not(user_id: user.id)
      .pluck(distinct_count(CollectedInk.arel_table[:user_id]))
      .first
  end

  def in_collection?(item)
    item.created_at < window.times.end &&
      (item.archived_on.nil? || item.archived_on >= window.cutoff)
  end

  def inks_by_id
    @inks_by_id ||= inks.index_by(&:id)
  end

  def pens_by_id
    @pens_by_id ||= pens.index_by(&:id)
  end

  def ink_rows
    inks = CollectedInk.arel_table
    micro_clusters = MicroCluster.arel_table
    columns = {
      id: inks[:id],
      brand_name: inks[:brand_name],
      line_name: inks[:line_name],
      ink_name: inks[:ink_name],
      kind: inks[:kind],
      private: inks[:private],
      color: inks[:color],
      cluster_color: inks[:cluster_color],
      created_at: inks[:created_at],
      archived_on: inks[:archived_on],
      simplified_brand_name: inks[:simplified_brand_name],
      ignored: micro_clusters[:ignored],
      macro_cluster_id: micro_clusters[:macro_cluster_id],
      cluster_brand: MacroCluster.effective_column(:brand_name),
      cluster_line: MacroCluster.effective_column(:line_name),
      cluster_ink: MacroCluster.effective_column(:ink_name),
      brand_cluster_id: MacroCluster.arel_table[:brand_cluster_id],
      brand_cluster_name: BrandCluster.arel_table[:name]
    }
    CollectedInk
      .where(user_id: user.id)
      .left_joins(micro_cluster: { macro_cluster: :brand_cluster })
      .order(inks[:id])
      .pluck(*columns.values)
      .map { |values| columns.keys.zip(values).to_h }
  end

  def ink_from(row)
    clustered = row[:macro_cluster_id] && row[:ignored] != true
    cluster_name =
      row.values_at(:cluster_brand, :cluster_line, :cluster_ink).compact_blank.join(" ")
    Ink.new(
      **row.slice(
        :id,
        :brand_name,
        :line_name,
        :ink_name,
        :created_at,
        :archived_on,
        :simplified_brand_name
      ),
      kind: row[:kind].presence,
      private: row[:private] != false,
      hex: hex_of(row[:color], row[:cluster_color]),
      macro_cluster_id: (row[:macro_cluster_id] if clustered),
      cluster_name: (cluster_name if clustered),
      brand_cluster_id: (row[:brand_cluster_id] if clustered),
      brand_cluster_name: (row[:brand_cluster_name] if clustered)
    )
  end

  def hex_of(*colors)
    hex = colors.find { |color| color.to_s.strip.match?(ColorProfile::HEX_FORMAT) }
    ColorProfile.from_hex(hex).hex if hex
  end

  def pen_rows
    pens = CollectedPen.arel_table
    models = Pens::Model.arel_table
    CollectedPen
      .where(user_id: user.id)
      .left_joins(pens_micro_cluster: { model_variant: { model_micro_cluster: :model } })
      .order(pens[:id])
      .pluck(
        pens[:id],
        pens[:brand],
        pens[:model],
        pens[:nib],
        pens[:created_at],
        pens[:archived_on],
        models[:id],
        Arel::Nodes::NamedFunction.new(
          "CONCAT_WS",
          [Arel::Nodes.build_quoted(" "), models[:brand], models[:model]]
        ),
        models[:pens_brand_id]
      )
  end

  def brand_ids_by_text
    @brand_ids_by_text ||=
      begin
        texts = pens.reject(&:pens_brand_id).map(&:brand_key).uniq
        texts.empty? ? {} : brand_ids_for(texts)
      end
  end

  def brand_ids_for(texts)
    models = Pens::Model.arel_table
    text =
      Arel::Nodes::NamedFunction.new(
        "LOWER",
        [Arel::Nodes::NamedFunction.new("TRIM", [models[:brand]])]
      )
    Pens::Model
      .where.not(pens_brand_id: nil)
      .where(text.in(texts))
      .group(text, models[:pens_brand_id])
      .pluck(text, models[:pens_brand_id], Arel::Nodes::Count.new([Arel.star]))
      .group_by(&:first)
      .transform_values { |rows| rows.min_by { |_, brand_id, count| [-count, brand_id] }[1] }
  end

  def pen_owners(column, ids)
    return {} if ids.empty?

    CollectedPen
      .joins(:user, pens_micro_cluster: { model_variant: { model_micro_cluster: :model } })
      .where(column.in(ids))
      .where(created_at: ...window.times.end)
      .where(User.arel_table[:spam].is_distinct_from(true))
      .group(column)
      .pluck(column, distinct_count(CollectedPen.arel_table[:user_id]))
      .to_h
  end

  def distinct_count(column) = Arel::Nodes::Count.new([column], true)
end
