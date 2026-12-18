#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates a multi-backend, Impeccable-styled sample gallery demonstrating
# Rbplot's Matplotlib-parity charts and 6 zero-dependency backends.
#
# Run: ruby examples/rails_dashboard_gallery.rb [output_dir]

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "fileutils"
require "date"
require "rbplot"

out_dir = ARGV[0] || File.expand_path("../tmp/gallery", __dir__)
FileUtils.mkdir_p(out_dir)

# 1. Editorial SaaS MRR Growth with Direct End-of-Line Labels + Area Gradient
dates = (0...12).map { |i| Date.new(2026, i + 1, 1) }
fig1, ax1 = Rbplot.subplots(figsize: [7.6, 4.4], theme: :impeccable)
ax1.title = "Net Monthly Recurring Revenue by Tier"
ax1.subtitle = "Trailing 12 months, USD thousands · direct end-of-line series labels"
ax1.direct_labels = true
ax1.area(dates, [142, 158, 174, 192, 215, 238, 261, 289, 312, 344, 378, 416], label: "Enterprise")
ax1.plot(dates, [96, 104, 113, 121, 134, 146, 159, 171, 186, 202, 219, 238], "o-", markersize: 3.5, label: "Growth")
ax1.plot(dates, [54, 58, 61, 64, 68, 72, 75, 79, 83, 88, 92, 97], "--", label: "Starter")
ax1.yformatter = :currency
fig1.caption = "Source: Production billing ledger · USD thousands"

fig1.save(File.join(out_dir, "01_editorial_mrr.svg"))
fig1.save(File.join(out_dir, "01_editorial_mrr.pdf"))
fig1.save(File.join(out_dir, "01_editorial_mrr.png"))
fig1.save(File.join(out_dir, "01_editorial_mrr.html"))
fig1.save(File.join(out_dir, "01_editorial_mrr.txt"))

# 2. 2D Scalar Potential: Marching Squares Contourf + Contour + Quiver Field
xs = (-12..12).map { |i| i * 0.25 }
ys = (-12..12).map { |i| i * 0.25 }
z = ys.map do |y|
  xs.map do |x|
    Math.exp(-((x + 0.8)**2 + (y - 0.5)**2) * 0.55) -
      0.85 * Math.exp(-((x - 1.1)**2 + (y + 0.7)**2) * 0.65)
  end
end
fig2, ax2 = Rbplot.subplots(figsize: [7.4, 5.0], theme: :impeccable)
ax2.title = "Dipole Potential $\\Phi(x, y)$ & Vector Gradient"
ax2.subtitle = "Pure-Ruby 4-triangle Marching Squares contour bands + quiver field"
ax2.contourf(xs, ys, z, levels: 11, cmap: :rdylbu, colorbar_label: "Potential")
ax2.contour(xs, ys, z, levels: 7, colors: "#18181b", linewidths: 0.75, clabel: true)
qxs = (-4..4).map { |i| i * 0.65 }
qys = (-4..4).map { |i| i * 0.65 }
u = qys.map { |y| qxs.map { |x| -2 * (x + 0.8) * Math.exp(-((x + 0.8)**2 + (y - 0.5)**2) * 0.55) } }
v = qys.map { |y| qxs.map { |x| -2 * (y - 0.5) * Math.exp(-((x + 0.8)**2 + (y - 0.5)**2) * 0.55) } }
ax2.quiver(qxs, qys, u, v, color: "#18181b", alpha: 0.62)
ax2.xlabel = "x (cm)"
ax2.ylabel = "y (cm)"
fig2.save(File.join(out_dir, "02_contour_quiver.svg"))

# 3. Statistical Suite: Violinplot + OLS Regplot with 95% CI
rng = Random.new(2026)
norm_sample = ->(mu, sd, n) { Array.new(n) { mu + sd * (Array.new(6) { rng.rand }.sum - 3.0) } }
fig3, (ax3a, ax3b) = Rbplot.subplots(1, 2, figsize: [10.4, 4.4], theme: :impeccable)
ax3a.title = "API Response Distribution"
ax3a.subtitle = "Gaussian KDE violins with IQR box & median"
ax3a.violinplot({
  "Ruby 3.3" => norm_sample.call(38.0, 7.5, 90),
  "YJIT" => norm_sample.call(21.0, 4.2, 90),
  "ZJIT" => norm_sample.call(16.5, 3.4, 90)
})
ax3a.ylabel = "Latency (ms)"

rx = Array.new(45) { |i| 10.0 + i * 2.1 + (rng.rand - 0.5) * 4.0 }
ry = rx.map { |x| 12.0 + 0.68 * x + (rng.rand - 0.5) * 14.0 }
ax3b.title = "Throughput Scaling (OLS + 95% CI)"
ax3b.subtitle = "Pure-Ruby normal equations with Student-t confidence envelope"
ax3b.regplot(rx, ry, order: 1, ci: true, show_r2: true, label: "Linear OLS")
ax3b.xlabel = "Worker Threads"
ax3b.ylabel = "Jobs / sec"
fig3.save(File.join(out_dir, "03_violins_and_regplot.svg"))

puts "Generated Impeccable multi-backend gallery in #{out_dir}:"
Dir.glob(File.join(out_dir, "*")).sort.each { |f| puts "  #{File.basename(f)} (#{File.size(f)} bytes)" }
