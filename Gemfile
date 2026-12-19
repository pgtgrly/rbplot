# frozen_string_literal: true

source "https://rubygems.org"

gemspec

# The extension gems, from this repository (released in lockstep with rbplot).
gem "rbplot-maps", path: "gems/rbplot-maps"
gem "rbplot-admin", path: "gems/rbplot-admin"

group :development, :test do
  gem "minitest", "~> 5.20"
  gem "rake", "~> 13.2"
  gem "rexml", "~> 3.3"
end

# Optional libraries exercised by test/test_integrations.rb, test/test_admin.rb,
# test/integration/avo_app.rb and test/integration/chartkick_app.rb.
#   BUNDLE_WITH=integrations bundle install
group :integrations, optional: true do
  gem "numo-narray", "~> 0.9"
  gem "polars-df", ">= 0.10"
  gem "railties", ">= 7.1"
  gem "actionmailer", ">= 7.1"
  gem "activerecord", ">= 7.1"
  gem "sqlite3", ">= 1.6"
  gem "arbre", ">= 1.6"
  gem "administrate", ">= 0.20"
  gem "blazer", ">= 3.0"
  gem "avo", ">= 3.0"
  gem "ruby-units", ">= 4.0"
  gem "unitwise", ">= 2.3"
  # The Anthropic SDK needs Ruby 3.2; test/test_vision.rb skips without it.
  gem "anthropic", ">= 2.0" if RUBY_VERSION >= "3.2"
end
