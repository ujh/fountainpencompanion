source "https://rubygems.org"

ruby file: ".ruby-version"

git_source(:github) do |repo_name|
  repo_name = "#{repo_name}/#{repo_name}" unless repo_name.include?("/")
  "https://github.com/#{repo_name}.git"
end

gem "rails", "~> 8.1.4"

gem "after_commit_everywhere"
gem "apipie-rails"
gem "aws-sdk-s3", require: false
gem "bcrypt"
gem "bootsnap"
gem "breadcrumbs_on_rails"
gem "color"
gem "csv"
gem "devise"
gem "devise-passwordless"
gem "faraday"
gem "faraday-follow_redirects"
gem "feedjira", "~> 4.1"
gem "font-awesome-rails"
gem "google-apis-youtube_v3"
gem "gutentag", "~> 3.0"
gem "honeybadger"
gem "jbuilder"
gem "jsbundling-rails"
# json 3.0 removed the positional options argument of JSON.parse (which
# ActiveSupport::JSON.decode still uses) and JSON.fast_generate (which
# @prettier/plugin-ruby still uses). Unpin once both are fixed upstream.
gem "json", "< 4"
gem "jsonapi-rails"
gem "jsonapi-serializer"
gem "json-schema"
gem "kaminari"
gem "neighbor"
gem "newrelic_rpm"
gem "nokogiri"
gem "paper_trail"
gem "pg"
gem "pghero"
gem "pg_query", ">= 2"
gem "pg_search"
gem "puma"
gem "puma_worker_killer"
gem "rack-attack"
gem "rack-timeout"
gem "redis"
gem "resolv", ">= 0.7.2"
gem "ruby_llm"
gem "ruby-progressbar"
gem "ruby-vips", require: false
gem "sanitize", "~> 7.0.4"
gem "sass-rails"
gem "scenic"
gem "sidekiq", "8.1.8"
gem "sidekiq-scheduler"
gem "sidekiq-throttled"
gem "sidekiq_alive"
gem "simple_form"
gem "slim"
gem "slodown"
gem "sprockets-rails"
gem "ssrf_filter"
gem "strong_migrations"

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "byebug", platform: :mri
  gem "factory_bot_rails"
  gem "letter_opener"
  gem "letter_opener_web"
  gem "parallel_tests"
  gem "rspec-rails"
end

group :development do
  gem "derailed"
  gem "listen"
  gem "prettier_print", "~> 1.2"
  gem "ruby-lsp"
  gem "syntax_tree", "~> 6.3"
  gem "syntax_tree-haml", "~> 4.0"
  gem "syntax_tree-rbs", "~> 1.0.0"
  gem "web-console"
end

group :test do
  gem "rails-controller-testing"
  gem "simplecov", require: false
  gem "simplecov-lcov", require: false
  gem "webmock"
end
