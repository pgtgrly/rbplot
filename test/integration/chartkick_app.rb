# frozen_string_literal: true

# Boots a Rails app with config.rbplot.chartkick = true and renders Chartkick-style
# views, a URL data source endpoint and a mailer. Run by the CI integrations job:
#   bundle exec ruby -Ilib test/integration/chartkick_app.rb
require "tmpdir"
require "fileutils"
require "rails"
require "action_controller/railtie"
require "action_view/railtie"
require "action_mailer/railtie"
require "rbplot"

ROOT = Dir.mktmpdir("rbplot-chartkick")
files = {
  "config/routes.rb" => <<~RUBY,
    Rails.application.routes.draw do
      get "dashboard" => "charts#dashboard"
      get "charts/signups" => "charts#signups", as: :signups_chart
    end
  RUBY
  "app/controllers/application_controller.rb" => "class ApplicationController < ActionController::Base; end\n",
  "app/controllers/charts_controller.rb" => <<~RUBY,
    class ChartsController < ApplicationController
      def dashboard
        @daily = (0...14).to_h { |i| [Date.new(2026, 1, 1) + i, 10 + i * 2] }
        @by_plan = {}
        %w[Free Pro].each { |p| (0...7).each { |i| @by_plan[[p, Time.utc(2026, 1, 1) + i * 86_400]] = i + p.length } }
      end

      def signups
        render_chartkick({ "Mon" => 4, "Tue" => 9, "Wed" => 7 })
      end
    end
  RUBY
  "app/views/layouts/application.html.erb" => "<!doctype html><html><body><%= yield %></body></html>\n",
  "app/views/charts/dashboard.html.erb" => <<~ERB,
    <%= line_chart @daily, title: "Daily signups", prefix: "$", thousands: "," %>
    <%= line_chart @by_plan, legend: "bottom" %>
    <%= column_chart({ "<script>alert(1)</script>" => 3, "b" => 5 }, stacked: true) %>
    <%= pie_chart({ "Chrome" => 6, "Safari" => 3 }, donut: true) %>
    <%= bar_chart({}, empty: "Nothing yet") %>
    <%= area_chart signups_chart_path, refresh: 30, height: "200px" %>
  ERB
  "app/mailers/report_mailer.rb" => <<~RUBY,
    class ReportMailer < ActionMailer::Base
      default from: "reports@example.com"

      def weekly
        @daily = (0...7).to_h { |i| [Date.new(2026, 1, 1) + i, i * 3] }
        mail(to: "team@example.com", subject: "Weekly")
      end
    end
  RUBY
  "app/views/report_mailer/weekly.html.erb" => "<h1>Signups</h1>\n<%= line_chart @daily, title: \"This week\" %>\n",
  "app/views/report_mailer/weekly.text.erb" => "Signups this week\n"
}
files.each do |path, body|
  FileUtils.mkdir_p(File.dirname(File.join(ROOT, path)))
  File.write(File.join(ROOT, path), body)
end
%w[config log tmp].each { |d| FileUtils.mkdir_p(File.join(ROOT, d)) }

class ChartkickCheckApp < Rails::Application
  config.root = ROOT
  config.eager_load = false
  config.secret_key_base = "x" * 64
  config.logger = Logger.new(nil)
  config.hosts.clear
  config.action_mailer.delivery_method = :test
  config.rbplot.chartkick = true
end
ChartkickCheckApp.initialize!
load File.join(ROOT, "config/routes.rb")
Dir[File.join(ROOT, "app/**/*.rb")].each { |f| require f }

ok = true
check = lambda do |what, cond|
  puts "#{cond ? 'ok  ' : 'FAIL'} #{what}"
  ok &&= cond
end

check.call("helpers in views", ActionView::Base.method_defined?(:line_chart))
check.call("render_chartkick in controllers", ActionController::Base.method_defined?(:render_chartkick))
check.call("Chartkick.options shim", defined?(::Chartkick) && ::Chartkick.options.equal?(Rbplot::Chartkick.options))

session = ActionDispatch::Integration::Session.new(ChartkickCheckApp)
session.get "/dashboard"
body = session.response.body
check.call("page renders (#{session.response.status})", session.response.status == 200)
check.call("four inline SVG charts", body.scan("<svg ").length == 4)
check.call("chart ids", %w[chart-1 chart-2 chart-3 chart-4 chart-5 chart-6].all? { |id| body.include?(%(id="#{id}")) })
check.call("prefix and thousands on the axis", body.include?(">$30<") || body.include?(">$40<"))
check.call("array-key series in the legend", body.include?(">Free<") && body.include?(">Pro<"))
check.call("labels escaped", !body.include?("<script>alert") && body.include?("&lt;script&gt;alert"))
check.call("empty message", body.include?("Nothing yet"))
frame = body[%r{<turbo-frame id="chart-6-data" src="([^"]+)"}, 1]
check.call("URL data source becomes a turbo-frame", !frame.nil?)
check.call("refresh script", body.include?("f.reload()"))

session.get CGI.unescapeHTML(frame.to_s), headers: { "Turbo-Frame" => "chart-6-data" }
fbody = session.response.body
check.call("frame endpoint draws the chart (#{session.response.status})",
           session.response.status == 200 && fbody.start_with?(%(<turbo-frame id="chart-6-data">)) && fbody.include?("<svg "))
check.call("frame keeps the page's options", fbody.include?(%(viewBox="0 0 #{Rbplot::Chartkick::NOMINAL_WIDTH} 200")))
session.get "/charts/signups"
check.call("endpoint still answers JSON", session.response.media_type == "application/json" &&
                                          JSON.parse(session.response.body) == [["Mon", 4], ["Tue", 9], ["Wed", 7]])
tampered = CGI.unescapeHTML(frame.to_s).sub(/\.\h+\z/, ".#{'0' * 64}")
session.get tampered
check.call("tampered token answered with JSON", session.response.media_type == "application/json")

mail = ReportMailer.weekly
html = mail.html_part.body.to_s
inline = mail.attachments.select(&:inline?)
check.call("mailer view renders the chart as an inline PNG", inline.length == 1 && inline.first.mime_type == "image/png")
check.call("img points at the attachment", html.include?(%(src="cid:#{inline.first&.cid}")))
check.call("alt text", html.match?(/<img [^>]*alt="[^"]+"/))
check.call("no SVG in the email", !html.include?("<svg"))
mail.deliver_now
check.call("mail delivers", ActionMailer::Base.deliveries.length == 1)

FileUtils.rm_rf(ROOT)
exit(ok ? 0 : 1)
