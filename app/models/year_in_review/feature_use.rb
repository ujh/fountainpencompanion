class YearInReview::FeatureUse
  ATTRIBUTE_CHECKS = {
    "public_name" => ->(user) { user.name.present? },
    "dashboard" => ->(user) { user.preferences.key?("dashboard_widgets") },
    "hidden_columns" => ->(user) do
      user.preferences.keys.any? { |key| key.end_with?("_hidden_fields") }
    end
  }.freeze

  CLUSTER_CHECKS = {
    "descriptions" => -> { MacroCluster.without_description },
    "reviews" => -> { MacroCluster.without_review },
    "ink_data" => -> { MacroCluster.all }
  }.freeze

  class << self
    def query_checks
      %w[
        pens
        inks
        fills
        cleans
        refills
        usage
        suggester
        tags
        archived_inks
        archived_pens
        descriptions
        reviews
        ink_data
        loves
        error_reports
        api_tokens
      ]
    end

    def checks = [*query_checks, *ATTRIBUTE_CHECKS.keys]

    def users(check, user_ids)
      return Set.new if user_ids.empty?

      relation, user_id = usage(check)
      relation.where(user_id.in(user_ids)).distinct.pluck(user_id).to_set
    end

    def attribute_used?(check, user) = ATTRIBUTE_CHECKS.fetch(check).call(user)

    def stale(check, user, values)
      relation, user_id = usage(check)
      used = Arel::Nodes::Exists.new(relation.where(user_id.eq(user.id)).select(Arel.sql("1")).arel)
      open_cluster = CLUSTER_CHECKS[check]
      return used unless open_cluster

      cluster = open_cluster.call.where(id: values["macro_cluster_id"]).select(Arel.sql("1")).arel
      Arel::Nodes::Grouping.new(used.or(Arel::Nodes::Not.new(Arel::Nodes::Exists.new(cluster))))
    end

    private

    def usage(check)
      case check
      when "pens"
        owned(CollectedPen.all)
      when "inks"
        owned(CollectedInk.all)
      when "fills"
        owned(CurrentlyInked.all)
      when "cleans"
        owned(CurrentlyInked.where.not(archived_on: nil))
      when "refills"
        owned(CurrentlyInked.where(Arel::Nodes::Exists.new(earlier_fill)))
      when "usage"
        [UsageRecord.joins(:currently_inked), CurrentlyInked.arel_table[:user_id]]
      when "suggester"
        suggester_runs
      when "tags"
        [CollectedInk.joins(:taggings), CollectedInk.arel_table[:user_id]]
      when "archived_inks"
        owned(CollectedInk.where.not(archived_on: nil))
      when "archived_pens"
        owned(CollectedPen.where.not(archived_on: nil))
      when "descriptions"
        edits(YearInReview::HumanEdits::DESCRIPTION)
      when "reviews"
        owned(InkReviewSubmission.by_people)
      when "ink_data"
        ink_data_edits
      when "loves"
        owned(InkReviewLove.all)
      when "error_reports"
        owned(ErrorReport.all)
      when "api_tokens"
        owned(AuthenticationToken.all)
      else
        raise ArgumentError, "unknown feature check #{check.inspect}"
      end
    end

    def owned(relation) = [relation, relation.arel_table[:user_id]]

    def earlier_fill
      fills = CurrentlyInked.arel_table
      earlier = fills.alias("earlier_fills")
      Arel::SelectManager
        .new(earlier)
        .project(Arel.sql("1"))
        .where(
          earlier[:collected_ink_id]
            .eq(fills[:collected_ink_id])
            .and(earlier[:collected_pen_id].eq(fills[:collected_pen_id]))
            .and(earlier[:id].lt(fills[:id]))
        )
    end

    def suggester_runs
      logs = AgentLog.arel_table
      [
        AgentLog.where(owner_type: "User", name: YearInReview::Population::SUGGESTER),
        logs[:owner_id]
      ]
    end

    def edits(pattern)
      changes = PaperTrail::Version.arel_table[:object_changes]
      [
        YearInReview::HumanEdits.relation.where(changes.matches_regexp(pattern)),
        User.arel_table[:id]
      ]
    end

    def ink_data_edits
      versions = PaperTrail::Version.arel_table
      changes = versions[:object_changes]
      fixes =
        changes.matches_regexp(YearInReview::HumanEdits::NAME_FIX).or(
          changes.matches_regexp(YearInReview::HumanEdits::COLOURS)
        )
      [
        YearInReview::HumanEdits.relation.where(item_type: "MacroCluster").where(fixes),
        User.arel_table[:id]
      ]
    end
  end
end
