# frozen_string_literal: true

# Boots a minimal Rails app with Avo and checks the rbplot_chart field end to end: chart on
# the show page, sparkline on the index, nothing on the edit form. Run by the CI
# integrations job:  bundle exec ruby -Ilib test/integration/avo_app.rb
require "tmpdir"
require "rails"
require "active_record/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "sqlite3"
require "rbplot"
require "avo"

ROOT = Dir.mktmpdir("rbplot-avo")
%w[config log tmp].each { |d| Dir.mkdir(File.join(ROOT, d)) }
File.write(File.join(ROOT, "config/database.yml"), "development:\n  adapter: sqlite3\n  database: #{File.join(ROOT, 'tmp/app.sqlite3')}\n")

class AvoCheckApp < Rails::Application
  config.root = ROOT
  config.eager_load = false
  config.secret_key_base = "x" * 64
  config.logger = Logger.new(nil)
  config.hosts.clear
end

class Shop < ActiveRecord::Base
  def sales_by_month = { "Jan" => 12, "Feb" => 18, "Mar" => 15 }
end

AvoCheckApp.initialize!
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define { create_table(:shops, force: true) { |t| t.string :name } }

class Avo::Resources::Shop < Avo::BaseResource
  self.model_class = ::Shop

  def fields
    field :id, as: :id
    field :name, as: :text
    field :sales, as: :rbplot_chart, chart: :bar, title: "Sales by month", interactive: false do
      record.sales_by_month
    end
  end
end

class Avo::ShopsController < Avo::ResourcesController; end
AvoCheckApp.routes.draw { mount Avo::Engine, at: "/avo" }
Shop.create!(name: "Pune")

session = ActionDispatch::Integration::Session.new(AvoCheckApp)
check = lambda do |path, ok, what|
  session.get(path)
  body = session.response.body
  passed = session.response.status == 200 && ok.call(body)
  puts "#{passed ? 'ok  ' : 'FAIL'} #{path}: #{what}"
  passed
end
results = [
  check.call("/avo/resources/shops/1", ->(b) { b.include?("Sales by month") && b.include?("<svg") }, "chart on show"),
  check.call("/avo/resources/shops", ->(b) { b.include?('viewBox="0 0 120 28"') }, "sparkline on index"),
  check.call("/avo/resources/shops/1/edit", ->(b) { !b.include?("Sales by month") }, "hidden on edit")
]
FileUtils.rm_rf(ROOT)
exit(results.all? ? 0 : 1)
