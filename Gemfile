# frozen_string_literal: true

source "https://rubygems.org"

gemspec

group :development, :test do
  gem "minitest", "~> 5.20"
  gem "rake", "~> 13.2"
  gem "rexml", "~> 3.3"
end

# Optional data libraries exercised by test/test_integrations.rb.
#   BUNDLE_WITH=integrations bundle install
group :integrations, optional: true do
  gem "numo-narray", "~> 0.9"
  gem "polars-df", ">= 0.10"
  gem "railties", ">= 7.1"
  gem "activerecord", ">= 7.1"
  gem "sqlite3", ">= 1.6"
end
