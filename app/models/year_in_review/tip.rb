class YearInReview::Tip
  LANES = %w[collection community yours].freeze

  Link = Data.define(:label, :path)

  CLUSTER = %w[brand_cluster_id macro_cluster_id].freeze

  DEFINITIONS = {
    "add_pens" => {
      lane: "collection",
      check: "pens",
      title: "Add your pens",
      text:
        "Your inks are lonely! Add the pens you fill them with and FPC can show which " \
          "pairings you love.",
      links: [{ label: "Add a pen", route: :new_collected_pen_path }]
    },
    "add_inks" => {
      lane: "collection",
      check: "inks",
      title: "Add your inks",
      text: "Got pens? Add your inks too: it takes a minute and unlocks fill tracking.",
      links: [{ label: "Add an ink", route: :new_collected_ink_path }]
    },
    "first_fill" => {
      lane: "collection",
      check: "fills",
      title: "Log your first fill",
      text:
        "Inked a pen today? Log it under Currently inked and next year's recap gets your " \
          "favourite pairings.",
      links: [{ label: "Log a fill", route: :new_currently_inked_path }]
    },
    "usage_logging" => {
      lane: "collection",
      check: "usage",
      title: "Track your writing days",
      text:
        "Writing with your %{pen}? Tap “Used today” under Currently inked and next year's " \
          "recap counts your writing days.",
      links: [{ label: "Currently inked", route: :currently_inked_index_path }]
    },
    "clean_pen" => {
      lane: "collection",
      check: "cleans",
      title: "Clean a pen",
      text:
        "Done with a fill? Clean the pen under Currently inked: the fill moves to your " \
          "archive and keeps its history.",
      links: [{ label: "Currently inked", route: :currently_inked_index_path }]
    },
    "refill" => {
      lane: "collection",
      check: "refills",
      title: "Refill in one click",
      text:
        "Pen ran dry? Refill re-inks the same pen with the same ink in one click, so your " \
          "favourite pairings add up.",
      links: [{ label: "Currently inked", route: :currently_inked_index_path }]
    },
    "suggester" => {
      lane: "collection",
      check: "suggester",
      title: "Ask the suggester",
      text: "Can't decide what to ink next? Ask the pen & ink suggester on your dashboard.",
      links: [{ label: "Dashboard", route: :dashboard_path }]
    },
    "tags" => {
      lane: "collection",
      check: "tags",
      title: "Tag your inks",
      text:
        "%{inks} inks is a lot to scroll through. Tag them (shimmer, sheen, favourites…) and " \
          "filter in a click.",
      links: [{ label: "Your inks", route: :collected_inks_path }]
    },
    "archive_inks" => {
      lane: "collection",
      check: "archived_inks",
      title: "Archive finished inks",
      text:
        "Finished a sample or gave a bottle away? Archive it and your active collection " \
          "stays tidy.",
      links: [{ label: "Your inks", route: :collected_inks_path }]
    },
    "archive_pens" => {
      lane: "collection",
      check: "archived_pens",
      title: "Archive pens you no longer use",
      text: "Sold or retired a pen? Archive it and your pen list shows the ones you write with.",
      links: [{ label: "Your pens", route: :collected_pens_path }]
    },
    "write_description" => {
      lane: "community",
      check: "descriptions",
      title: "Describe an ink",
      text:
        "%{ink} doesn't have a description yet. You know it, so why not add a few lines " \
          "for everyone else?",
      links: [
        { label: "Write a description", route: :edit_brand_ink_path, args: CLUSTER },
        { label: "More of your inks without one", route: :my_missing_descriptions_path }
      ]
    },
    "submit_review" => {
      lane: "community",
      check: "reviews",
      title: "Share a review",
      text:
        "Seen a good review of %{ink}? Paste the link and help everyone who's curious " \
          "about it.",
      links: [
        { label: "Add a review", route: :brand_ink_path, args: CLUSTER },
        { label: "More of your inks without one", route: :my_missing_reviews_path }
      ]
    },
    "fix_ink_data" => {
      lane: "community",
      check: "ink_data",
      title: "Fix an ink's details",
      text: "Spot a wrong name or a muddy average colour on %{ink}? You can fix it for everyone.",
      links: [
        { label: "Fix the name", route: :edit_name_brand_ink_path, args: CLUSTER },
        { label: "Fix the colours", route: :edit_colors_brand_ink_path, args: CLUSTER }
      ]
    },
    "public_name" => {
      lane: "yours",
      check: "public_name",
      title: "Add a public name",
      text:
        "Want to show off your collection? Add a name and a short blurb to your public " \
          "profile. Private inks stay private.",
      links: [{ label: "Your account", route: :account_path }]
    },
    "dashboard" => {
      lane: "yours",
      check: "dashboard",
      title: "Make the dashboard yours",
      text: "Hide, add and reorder the widgets on your dashboard.",
      links: [{ label: "Dashboard", route: :dashboard_path }]
    },
    "hidden_columns" => {
      lane: "yours",
      check: "hidden_columns",
      title: "Hide columns",
      text: "Too many columns? Hide the ones you don't need in the table or card view.",
      links: [{ label: "Your inks", route: :collected_inks_path }]
    },
    "api" => {
      lane: "yours",
      check: "api_tokens",
      title: "Use the API",
      text: "Like spreadsheets or scripts? Create an API token and pull your collection as JSON.",
      links: [{ label: "API tokens", route: :authentication_tokens_path }]
    },
    "love_reviews" => {
      lane: "yours",
      check: "loves",
      title: "Love a review",
      text: "New: love the ink reviews you found useful. It helps the best ones rise to the top.",
      links: [{ label: "Browse inks", route: :brands_path }]
    },
    "report_problem" => {
      lane: "yours",
      check: "error_reports",
      title: "Report a problem",
      text: "New: see something wrong on an ink or pen page? Report it right from the page.",
      links: [{ label: "Browse inks", route: :brands_path }]
    },
    "csv_export" => {
      lane: "yours",
      check: nil,
      title: "Export your data",
      text: "Did you know? Your data is yours: export your inks, pens and fills as CSV any time.",
      links: [
        { label: "Inks (CSV)", route: :collected_inks_path, format: :csv },
        { label: "Pens (CSV)", route: :collected_pens_path, format: :csv },
        { label: "Fills (CSV)", route: :currently_inked_index_path, format: :csv }
      ]
    }
  }.freeze

  attr_accessor :key, :lane, :values, :check

  def self.build(key, values = {})
    definition = DEFINITIONS.fetch(key)
    new(key:, lane: definition[:lane], values: values.stringify_keys, check: definition[:check])
  end

  def self.from_stored(hash)
    return unless DEFINITIONS.key?(hash["key"])

    new(key: hash["key"], lane: hash["lane"], values: hash["values"] || {}, check: hash["check"])
  end

  def initialize(key:, lane:, values:, check:)
    self.key = key
    self.lane = lane
    self.values = values
    self.check = check
  end

  def title = definition[:title]

  def text = format(definition[:text], **values.symbolize_keys)

  def links
    definition[:links].map do |link|
      arguments = values.values_at(*link.fetch(:args, []))
      options = link.slice(:format)
      Link.new(link[:label], routes.public_send(link[:route], *arguments, **options))
    end
  end

  def as_json(*) = { "key" => key, "lane" => lane, "values" => values.as_json, "check" => check }

  private

  def definition = DEFINITIONS.fetch(key)

  def routes = Rails.application.routes.url_helpers
end
