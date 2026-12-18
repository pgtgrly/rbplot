# frozen_string_literal: true

require "date"
require_relative "test_helper"

class TestRailsSaas3dSeabornAnimations < Minitest::Test
  class DummyRailsView
    include Rbplot::Rails::Helpers
  end

  class DummyController
    include Rbplot::Rails::ControllerHelpers

    attr_reader :sent

    def send_data(data, **opts)
      @sent = { data: data, opts: opts }
    end
  end

  # Minimal duck-typed ActiveRecord::Relation test double verifying single-query #pluck
  class MockRelation
    attr_reader :pluck_calls

    def initialize(rows)
      @rows = rows
      @pluck_calls = 0
    end

    def pluck(*cols)
      @pluck_calls += 1
      @rows.map { |r| cols.length == 1 ? r[cols.first] : cols.map { |c| r[c] } }
    end
  end

  # Minimal duck-typed Polars/Rover DataFrame test double
  class MockDataFrame
    def initialize(hash)
      @hash = hash
    end

    def columns
      @hash.keys
    end

    def [](col)
      @hash[col] || @hash[col.to_s] || @hash[col.to_sym]
    end
  end

  OrderRecord = Struct.new(:month, :mrr, :tier, keyword_init: true)

  def test_tidy_adapters_activerecord_dataframe_and_structs_with_hue
    # 1. ActiveRecord::Relation uses #pluck directly
    rel = MockRelation.new([
      { created_at: Date.new(2026, 1, 1), revenue: 100 },
      { created_at: Date.new(2026, 2, 1), revenue: 140 },
      { created_at: Date.new(2026, 3, 1), revenue: 195 }
    ])
    fig, ax = Rbplot.subplots
    ax.plot(rel, x: :created_at, y: :revenue, smooth: true, label: "AR Revenue")
    assert_equal 1, rel.pluck_calls
    assert_valid_svg(fig.to_svg)

    # 2. DataFrame-like object with hue: and size:
    df = MockDataFrame.new(
      "age" => [24, 29, 34, 41, 27, 38],
      "ltv" => [420, 680, 910, 1250, 520, 1100],
      "plan" => %w[Starter Pro Pro Enterprise Starter Enterprise],
      "seats" => [2, 8, 12, 40, 3, 25]
    )
    fig2, ax2 = Rbplot.subplots
    ax2.scatter(df, x: :age, y: :ltv, hue: :plan, size: :seats)
    svg2 = fig2.to_svg
    assert_valid_svg(svg2)
    assert_includes svg2, "Starter"
    assert_includes svg2, "Enterprise"

    # 3. Array of Ruby Structs with hue: on line plot
    records = [
      OrderRecord.new(month: "Jan", mrr: 10, tier: "Pro"),
      OrderRecord.new(month: "Feb", mrr: 18, tier: "Pro"),
      OrderRecord.new(month: "Jan", mrr: 25, tier: "Enterprise"),
      OrderRecord.new(month: "Feb", mrr: 39, tier: "Enterprise")
    ]
    fig3, ax3 = Rbplot.subplots
    ax3.plot(records, x: :month, y: :mrr, hue: :tier)
    svg3 = fig3.to_svg
    assert_valid_svg(svg3)
    assert_includes svg3, "Enterprise"
  end

  def test_lttb_downsampling_and_monotone_cubic_splines
    # LTTB preserves endpoints and keeps 50k points fast & compact
    n = 50_000
    xs = Array.new(n) { |i| i.to_f }
    ys = Array.new(n) { |i| Math.sin(i * 0.002) * 100.0 + (i == 25_000 ? 400.0 : 0.0) }

    dx, dy = Rbplot::Data.downsample_lttb(xs, ys, threshold: 400)
    assert_equal 400, dx.length
    assert_equal xs.first, dx.first
    assert_equal xs.last, dx.last
    assert_operator dy.max, :>, 350.0, "LTTB should preserve prominent outlier peak"

    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    fig, ax = Rbplot.subplots
    ax.plot(xs, ys, downsample: 800, label: "50k Telemetry")
    svg = fig.to_svg
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    assert_valid_svg(svg)
    assert_operator elapsed, :<, 1.5, "50k LTTB render should complete rapidly"
    assert_operator svg.bytesize, :<, 60_000, "Downsampled SVG should remain compact"

    # Fritsch-Carlson monotone spline never overshoots flat/monotonic steps
    pts = [[0.0, 0.0], [1.0, 0.0], [2.0, 10.0], [3.0, 10.0]]
    spline = Rbplot::Data.monotone_spline(pts, samples_per_segment: 8)
    assert_operator spline.length, :>, pts.length
    spline_ys = spline.map(&:last)
    assert_operator spline_ys.min, :>=, -1e-9, "Monotone spline must not undershoot 0"
    assert_operator spline_ys.max, :<=, 10.0 + 1e-9, "Monotone spline must not overshoot 10"
  end

  def test_saas_charts_sparklines_turbo_and_controller_helpers
    # Waterfall MRR Bridge
    fig_w, ax_w = Rbplot.subplots
    ax_w.title = "Q4 MRR Bridge"
    ax_w.yformatter = :currency
    ax_w.waterfall({ "Start" => 120_000, "New" => 42_000, "Expansion" => 18_500, "Churn" => -14_200 }, total_label: "Ending")
    svg_w = fig_w.to_svg
    assert_valid_svg(svg_w)
    assert_includes svg_w, "Ending"

    # Calendar Heatmap
    start = Date.new(2026, 6, 1)
    activity = (0...120).each_with_object({}) { |d, h| h[start + d] = (d * 7) % 13 }
    fig_c, ax_c = Rbplot.subplots(width: 760, height: 220)
    ax_c.title = "Deploy Activity"
    ax_c.calendar_heatmap(activity, cmap: :greens)
    assert_valid_svg(fig_c.to_svg)

    # Conversion Funnel
    fig_f, ax_f = Rbplot.subplots
    ax_f.title = "Signup Funnel"
    ax_f.funnel({ "Visited" => 18_000, "Signed Up" => 5_400, "Activated" => 2_700, "Paid" => 810 })
    svg_f = fig_f.to_svg
    assert_valid_svg(svg_f)
    assert_includes svg_f, "Activated"
    assert_includes svg_f, "50%"

    # Sparkline & Rails helpers
    spark_svg = Rbplot.sparkline([12, 18, 15, 22, 29, 27, 34], smooth: true).to_svg
    assert_valid_svg(spark_svg)

    view = DummyRailsView.new
    assert_includes view.rbplot_sparkline([1, 4, 2, 7, 5]), "rbplot-sparkline"
    assert_includes view.rbplot_waterfall_chart({ "Base" => 50, "Add" => 20, "Loss" => -8 }), "<svg "
    assert_includes view.rbplot_calendar_heatmap(activity), "<svg "
    assert_includes view.rbplot_funnel_chart({ "A" => 100, "B" => 40, "C" => 15 }), "<svg "

    turbo = view.rbplot_turbo_frame("mrr_chart", src: "/charts/mrr") { |_f, ax| ax.plot([1, 2, 3], [5, 8, 12]) }
    assert_includes turbo, '<turbo-frame id="mrr_chart" src="/charts/mrr">'
    assert_includes turbo, "<svg "

    # ControllerHelpers streaming PDF / PNG / SVG
    ctrl = DummyController.new
    ctrl.send_rbplot_pdf(fig_w, filename: "mrr.pdf")
    assert ctrl.sent[:data].start_with?("%PDF-1.4".b)
    assert_equal "application/pdf", ctrl.sent[:opts][:type]

    ctrl.send_rbplot_png(fig_w, filename: "mrr.png", native: false)
    assert ctrl.sent[:data].start_with?("\x89PNG\r\n\x1A\n".b)
    assert_equal "image/png", ctrl.sent[:opts][:type]

    ctrl.send_rbplot_svg(fig_w, filename: "mrr.svg")
    assert_equal "image/svg+xml", ctrl.sent[:opts][:type]
  end

  def test_pure_ruby_3d_projection_surface_wireframe_scatter_and_line
    xs = (-6..6).map { |i| i * 0.5 }
    ys = (-6..6).map { |i| i * 0.5 }
    z = ys.map { |y| xs.map { |x| r = Math.hypot(x, y); r < 1e-6 ? 1.0 : Math.sin(r) / r } }

    fig, (ax1, ax2) = Rbplot.subplots(1, 2, projection: :"3d", figsize: [10.4, 4.8])
    ax1.title = "Sinc 3D Surface"
    ax1.view_init(elev: 30, azim: -55)
    ax1.plot_surface(xs, ys, z, cmap: :viridis, colorbar_label: "z")
    ax1.xlabel = "X"
    ax1.ylabel = "Y"
    ax1.zlabel = "Z"

    ax2.title = "Helix & Wireframe"
    ts = (0..40).map { |i| i * 0.25 }
    ax2.plot3d(ts.map { |t| Math.cos(t) }, ts.map { |t| Math.sin(t) }, ts, label: "Helix")
    ax2.scatter3d(ts.map { |t| Math.cos(t) }, ts.map { |t| Math.sin(t) }, ts, c: ts, cmap: :plasma, s: 3.5)

    svg = fig.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Sinc 3D Surface"
    assert_includes svg, "<polygon "

    # Also verify 3D renders cleanly via pure-Ruby PNG & PDF
    assert fig.to_pdf.start_with?("%PDF-1.4".b)
    assert fig.to_png(native: false).start_with?("\x89PNG\r\n\x1A\n".b)
  end

  def test_seaborn_jointplot_pairplot_ridgeline_and_rk4_streamplot
    rng = Random.new(99)
    n = 80
    a = Array.new(n) { 10.0 + (rng.rand - 0.5) * 6.0 }
    b = a.map { |v| 1.4 * v + (rng.rand - 0.5) * 4.0 }
    c = a.map { |v| -0.6 * v + 20.0 + (rng.rand - 0.5) * 3.0 }
    hues = Array.new(n) { |i| i.even? ? "Alpha" : "Beta" }

    # Jointplot (scatter & hex)
    jfig = Rbplot.jointplot(a, b, kind: :reg, xlabel: "Latency", ylabel: "CPU", title: "Joint Regplot")
    assert_valid_svg(jfig.to_svg)
    jhex = Rbplot.jointplot(a, b, kind: :hex, title: "Joint Hexbin")
    assert_valid_svg(jhex.to_svg)

    # Pairplot with hue
    pfig = Rbplot.pairplot({ "Latency" => a, "CPU" => b, "Errors" => c, "Cluster" => hues }, hue: "Cluster", title: "Metrics Matrix")
    psvg = pfig.to_svg
    assert_valid_svg(psvg)
    assert_includes psvg, "Latency"
    assert_includes psvg, "Alpha"
    assert_includes psvg, "Beta"

    # Ridgeline + RK4 Streamplot
    fig, (ax1, ax2) = Rbplot.subplots(1, 2, figsize: [10.0, 4.4])
    ax1.title = "Monthly Ridgeline"
    ax1.ridgeline({
      "Q1" => a,
      "Q2" => a.map { |v| v + 2.0 },
      "Q3" => a.map { |v| v + 4.5 }
    }, cmap: :mako)

    sxs = (-5..5).map { |i| i * 0.5 }
    sys = (-5..5).map { |i| i * 0.5 }
    su = sys.map { |y| sxs.map { |x| -y - 0.1 * x } }
    sv = sys.map { |y| sxs.map { |x| x - 0.1 * y } }
    ax2.title = "Vortex Streamlines (RK4)"
    ax2.streamplot(sxs, sys, su, sv, cmap: :viridis, colorbar: true)
    assert_valid_svg(fig.to_svg)
  end

  def test_pure_ruby_svg_and_gif89a_animations
    xs = (0..20).map { |i| i * 0.3 }
    anim = Rbplot.animate(frames: 0..3, fps: 6, width: 320, height: 200, theme: :impeccable) do |_fig, ax, i|
      ax.title = "Phase #{i}"
      ax.plot(xs, xs.map { |x| Math.sin(x + i * 0.6) })
      ax.set_ylim(-1.2, 1.2)
    end

    # CSS @keyframes animated SVG (zero JS)
    svg_anim = anim.to_svg
    assert_valid_svg(svg_anim)
    assert_includes svg_anim, "@keyframes"
    refute_includes svg_anim, "<script"

    # Pure-Ruby GIF89a with LZW compression + NETSCAPE2.0 loop
    gif = anim.to_gif
    assert_equal Encoding::BINARY, gif.encoding
    assert gif.start_with?("GIF89a".b), "GIF must start with GIF89a header"
    assert_includes gif, "NETSCAPE2.0".b, "GIF should include NETSCAPE2.0 loop extension"
    assert_equal 0x3B, gif.getbyte(gif.bytesize - 1), "GIF must end with 0x3B trailer"
    assert anim.to_gif_data_uri.start_with?("data:image/gif;base64,")

    Dir.mktmpdir do |dir|
      gpath = File.join(dir, "wave.gif")
      anim.save(gpath)
      assert File.binread(gpath).start_with?("GIF89a".b)
    end
  end

  def test_mobile_width_tick_thinning_and_dynamic_tight_layout
    # 320px narrow viewport with 40 categories and wide currency y-values
    cats = (1..40).map { |i| "Day #{i}" }
    vals = (1..40).map { |i| 1_000_000 + i * 25_000 }
    fig, ax = Rbplot.subplots(width: 320, height: 240)
    ax.title = "Mobile Revenue"
    ax.yformatter = :currency
    ax.plot(cats, vals)
    svg = fig.to_svg
    assert_valid_svg(svg)
    # Automatic thinning ensures not all 40 "Day N" labels are crammed into 320px
    rendered_day_labels = svg.scan(/>Day \d+</).length
    assert_operator rendered_day_labels, :<=, 12, "Dense x-tick labels should thin automatically on narrow viewports"
    assert_operator rendered_day_labels, :>=, 2
  end
end
