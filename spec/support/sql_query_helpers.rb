module SqlQueryHelpers
  def sql_queries
    queries = []
    callback =
      lambda do |*, payload|
        queries << payload[:sql] unless payload[:cached] || payload[:name] == "SCHEMA"
      end
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    queries
  end
end
