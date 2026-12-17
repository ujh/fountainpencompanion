class YearInReview::Population
  SUGGESTER = "PenAndInkSuggester".freeze

  Event = Struct.new(:relation, :user_id, :date)

  attr_accessor :window, :user_ids

  def self.base_users(window)
    users = User.arel_table
    User
      .where(users[:spam].is_distinct_from(true))
      .where(users[:bot].is_distinct_from(true))
      .where.not(confirmed_at: nil)
      .where(deletion_requested_at: nil)
      .where(created_at: ...window.year_end_time)
  end

  def initialize(window:, user_ids: nil)
    self.window = window
    self.user_ids = user_ids
  end

  def perform
    event_dates.keys.sort
  end

  def base_users
    scope = self.class.base_users(window)
    user_ids ? scope.where(id: user_ids) : scope
  end

  def events
    @events ||= {
      inks_added: timestamped(CollectedInk.all),
      pens_added: timestamped(CollectedPen.all),
      inks_archived: dated(CollectedInk.all, :archived_on),
      pens_archived: dated(CollectedPen.all, :archived_on),
      fills: dated(CurrentlyInked.all, :inked_on),
      pens_cleaned: dated(CurrentlyInked.all, :archived_on),
      usage: usage,
      review_submissions: timestamped(InkReviewSubmission.by_people),
      catalogue_edits: catalogue_edits,
      loves_given: timestamped(InkReviewLove.all),
      error_reports: timestamped(ErrorReport.all),
      suggester_runs: suggester_runs
    }
  end

  def dates_by_event
    @dates_by_event ||=
      events.transform_values do |event|
        event
          .relation
          .distinct
          .pluck(event.user_id, event.date)
          .each_with_object(
            Hash.new { |hash, key| hash[key] = Set.new }
          ) { |(user_id, date), dates| dates[user_id] << date }
      end
  end

  def event_dates
    @event_dates ||=
      dates_by_event
        .values
        .each_with_object({}) do |dates_by_user, all_dates|
          dates_by_user.each { |user_id, dates| (all_dates[user_id] ||= Set.new).merge(dates) }
        end
  end

  private

  def timestamped(relation)
    table = relation.arel_table
    event(relation.where(created_at: window.times), table[:user_id], utc_date(table[:created_at]))
  end

  def dated(relation, column)
    table = relation.arel_table
    event(relation.where(column => window.dates), table[:user_id], table[column])
  end

  def usage
    currently_inked = CurrentlyInked.arel_table
    event(
      UsageRecord.joins(:currently_inked).where(used_on: window.dates),
      currently_inked[:user_id],
      UsageRecord.arel_table[:used_on]
    )
  end

  def catalogue_edits
    versions =
      YearInReview::HumanEdits.new(
        from: window.times.begin,
        to: window.times.end,
        user_ids:
      ).versions
    event(versions, User.arel_table[:id], utc_date(PaperTrail::Version.arel_table[:created_at]))
  end

  def suggester_runs
    logs = AgentLog.arel_table
    relation =
      AgentLog
        .where(owner_type: "User", name: SUGGESTER, created_at: window.times)
        .where(logs[:state].is_distinct_from(AgentLog::REJECTED))
        .where.not(owner_id: User.admins.select(:id))
    event(relation, logs[:owner_id], utc_date(logs[:created_at]))
  end

  def event(relation, user_id, date)
    Event.new(relation.where(user_id.in(base_users.select(:id).arel)), user_id, date)
  end

  def utc_date(timestamp)
    Arel::Nodes::NamedFunction.new("CAST", [Arel::Nodes::As.new(timestamp, Arel.sql("date"))])
  end
end
