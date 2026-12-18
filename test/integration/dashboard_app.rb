# frozen_string_literal: true

# Generates a dashboard with `rbplot:dashboard` into a fresh Rails app, seeds data and
# requests the page. Run by the CI integrations job:
#   bundle exec ruby -Ilib test/integration/dashboard_app.rb
require "tmpdir"
require "fileutils"
require "rails"
require "active_record/railtie"
require "action_controller/railtie"
require "action_view/railtie"
require "sqlite3"
require "rbplot"
require "rails/generators"
require_relative "../../lib/generators/rbplot/dashboard/dashboard_generator"

ROOT = Dir.mktmpdir("rbplot-dash")
%w[config log tmp app/controllers app/views/layouts].each { |d| FileUtils.mkdir_p(File.join(ROOT, d)) }
File.write(File.join(ROOT, "config/database.yml"), "development:\n  adapter: sqlite3\n  database: #{File.join(ROOT, 'tmp/app.sqlite3')}\n")
File.write(File.join(ROOT, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
File.write(File.join(ROOT, "app/controllers/application_controller.rb"), "class ApplicationController < ActionController::Base; end\n")
File.write(File.join(ROOT, "app/views/layouts/application.html.erb"), "<!doctype html><html><body><%= yield %></body></html>\n")
$stdout, real = StringIO.new, $stdout
Rbplot::Generators::DashboardGenerator.start(%w[Order created_at total --group plan], destination_root: ROOT)
$stdout = real

class DashboardCheckApp < Rails::Application
  config.root = ROOT
  config.eager_load = false
  config.secret_key_base = "x" * 64
  config.logger = Logger.new(nil)
  config.hosts.clear
  config.cache_store = :memory_store
end
class Order < ActiveRecord::Base; end
DashboardCheckApp.initialize!
ActiveRecord::Schema.verbose = false
ActiveRecord::Schema.define do
  create_table(:orders, force: true) do |t|
    t.float :total
    t.string :plan
    t.datetime :created_at
  end
end
rng = Random.new(1)
Order.insert_all(Array.new(400) { |i| { total: 20 + rng.rand * 200, plan: %w[free pro team][i % 3], created_at: Time.current - rng.rand * 25 * 86_400 } })
load File.join(ROOT, "config/routes.rb")

session = ActionDispatch::Integration::Session.new(DashboardCheckApp)
ok = true
check = lambda do |what, cond|
  puts "#{cond ? 'ok  ' : 'FAIL'} #{what}"
  ok &&= cond
end
session.get "/orders_dashboard"
body = session.response.body
check.call("page renders (#{session.response.status})", session.response.status == 200)
check.call("three charts", body.scan("<svg").length >= 3)
check.call("headline total", body.include?(Order.sum(:total).round.to_s.reverse.scan(/\d{1,3}/).join(",").reverse))
check.call("breakdown by plan", body.include?(">team<"))
session.get "/orders_dashboard", params: { from: (Date.current - 6).iso8601, to: Date.current.iso8601 }
check.call("date range filter", session.response.status == 200 && session.response.body.include?((Date.current - 6).strftime("%b %-d, %Y")))
session.get "/orders_dashboard"
check.call("second render served", session.response.status == 200)
FileUtils.rm_rf(ROOT)
exit(ok ? 0 : 1)
