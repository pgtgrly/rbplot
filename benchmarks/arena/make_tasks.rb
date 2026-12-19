# frozen_string_literal: true

# Writes tasks.json: the charts every Arena adapter draws. Seeded, so the file is stable.
require "json"
require "date"

rng = Random.new(20_261_218)
months = (0...24).map { |i| (Date.new(2024, 1, 1) >> i).iso8601 }
regions = %w[North South East West Central]
tasks = []

tasks << { id: "bar", kind: "bar", title: "Orders by day of week", xlabel: "Day", ylabel: "Orders",
           x: %w[Mon Tue Wed Thu Fri Sat Sun], y: [61, 39, 70, 26, 29, 88, 32] }
tasks << { id: "bar-near-max", kind: "bar", title: "Uptime by service (%)", xlabel: "Service", ylabel: "Uptime (%)",
           x: %w[API Web Jobs Search Mail], y: [99.2, 98.7, 97.9, 99.6, 98.1] }
tasks << { id: "barh-ranked", kind: "barh", title: "Revenue by product", xlabel: "Revenue (USD)", ylabel: "",
           x: ["Enterprise analytics suite", "Starter plan", "Data connectors add-on", "Premium support",
               "Training & certification", "Professional services", "Marketplace apps", "Hardware appliances"],
           y: [482_000, 391_500, 210_250, 188_000, 96_400, 88_900, 41_200, 12_700] }
tasks << { id: "line-dates", kind: "line", title: "Monthly active users", xlabel: "", ylabel: "Users",
           x: months, y: months.each_index.map { |i| (12_000 * 1.035**i + rng.rand(-600..600)).round } }
tasks << { id: "multi-line", kind: "multi_line", title: "Revenue by region", xlabel: "", ylabel: "Revenue (USD)",
           x: months, series: regions.each_with_index.to_h { |r, k| [r, months.each_index.map { |i| (40_000 + k * 9000 + i * (600 + k * 220) + rng.rand(-2500..2500)).round }] } }
tasks << { id: "line-gaps", kind: "line", title: "Sensor temperature (two outages)", xlabel: "", ylabel: "°C",
           x: (0...48).map { |h| (DateTime.new(2024, 6, 1) + h / 24r).iso8601 },
           y: (0...48).map { |h| [10, 11, 12, 30, 31, 32].include?(h) ? nil : (21 + 4 * Math.sin(h / 3.8) + rng.rand(-0.6..0.6)).round(2) } }
tasks << { id: "scatter", kind: "scatter", title: "Height and weight", xlabel: "Height (cm)", ylabel: "Weight (kg)",
           x: (0...300).map { 150 + rng.rand * 45 }.map { |v| v.round(1) } }
tasks.last[:y] = tasks.last[:x].map { |h| (h * 0.9 - 85 + rng.rand(-12.0..12.0)).round(1) }
tasks << { id: "scatter-dense", kind: "scatter", title: "20,000 transactions", xlabel: "Basket size", ylabel: "Value (USD)",
           x: (0...20_000).map { (rng.rand**2 * 40).round(2) } }
tasks.last[:y] = tasks.last[:x].map { |b| (b * 18 + rng.rand * 120 * (1 + b / 10)).round(2) }
tasks << { id: "histogram", kind: "hist", title: "Response time", xlabel: "Milliseconds", ylabel: "Requests",
           values: (0...2000).map { (Math.exp(4.6 + 0.45 * Math.sqrt(-2 * Math.log(rng.rand)) * Math.cos(2 * Math::PI * rng.rand))).round(1) } }
tasks << { id: "stacked", kind: "stacked_bar", title: "Tickets by priority per quarter", xlabel: "", ylabel: "Tickets",
           categories: %w[Q1 Q2 Q3 Q4], series: { "Low" => [120, 135, 128, 150], "Medium" => [80, 92, 101, 96], "High" => [24, 31, 22, 40], "Urgent" => [6, 9, 4, 12] } }
tasks << { id: "grouped", kind: "grouped_bar", title: "Signups by channel, 2023 vs 2024", xlabel: "", ylabel: "Signups",
           categories: %w[Search Social Email Referral Direct], series: { "2023" => [420, 310, 180, 95, 260], "2024" => [460, 240, 210, 150, 255] } }
tasks << { id: "pie", kind: "pie", title: "Traffic share by device", labels: %w[Mobile Desktop Tablet], values: [58.2, 36.1, 5.7] }
tasks << { id: "heatmap", kind: "heatmap", title: "Orders by weekday and hour", xlabel: "Hour", ylabel: "",
           xlabels: (8..20).map { |h| format("%02d:00", h) }, ylabels: %w[Mon Tue Wed Thu Fri Sat Sun],
           z: (0...7).map { |d| (8..20).map { |h| (40 + 30 * Math.sin((h - 8) / 4.0) + (d >= 5 ? -15 : 10) + rng.rand(0..12)).round } } }
tasks << { id: "area", kind: "area", title: "Storage used", xlabel: "", ylabel: "TB",
           x: months, y: months.each_index.map { |i| (2.1 + i * 0.31 + rng.rand * 0.2).round(2) } }
tasks << { id: "negative-bar", kind: "bar", title: "Profit by store", xlabel: "Store", ylabel: "Profit (USD)",
           x: ["Lisbon", "Osaka", "Nairobi", "Toronto", "São Paulo", "Melbourne"], y: [42_000, 38_500, -12_400, 8_100, -3_900, 15_600] }
tasks << { id: "log-scatter", kind: "scatter_log", title: "Company size and revenue", xlabel: "Employees", ylabel: "Revenue (USD)",
           x: (0...120).map { (10**(1 + rng.rand * 4)).round } }
tasks.last[:y] = tasks.last[:x].map { |e| (e * 180_000 * (0.4 + rng.rand)).round }
tasks << { id: "boxplot", kind: "boxplot", title: "Delivery time by courier", xlabel: "", ylabel: "Hours",
           labels: %w[Swift Parcelo ShipIt Kurier], groups: [[30, 3], [26, 6], [41, 4], [35, 9]].map { |m, s| (0...80).map { (m + s * Math.sqrt(-2 * Math.log(rng.rand)) * Math.cos(2 * Math::PI * rng.rand)).round(1) } } }
tasks << { id: "line-dense", kind: "line", title: "CPU load, one week at 10 s resolution", xlabel: "", ylabel: "Load (%)",
           x: (0...60_480).map { |i| i * 10 }, y: (0...60_480).map { |i| (35 + 20 * Math.sin(i / 8640.0 * 2 * Math::PI) + rng.rand * 8 + (rng.rand < 0.0004 ? 40 : 0)).round(1) },
           x_is_seconds: true }

File.write(File.join(__dir__, "tasks.json"), JSON.generate({ version: 1, tasks: tasks }))
puts "#{tasks.length} tasks"
