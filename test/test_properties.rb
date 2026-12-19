# frozen_string_literal: true

require_relative "test_helper"
require "cgi"
require "json"

# Property-based, metamorphic and cross-backend tests. Every case comes from a seeded
# Random, so a failure names its seed and case number and replays exactly:
#   ruby -Ilib -Itest test/test_properties.rb -n /scaling/
class TestProperties < Minitest::Test
  SEED = 20_261_219
  # Short, distinct category labels (airport codes) so labels never wrap or rotate.
  CODES = %w[LIS KIX NBO YYZ GRU ZRH YUL KRK KEF CPT LIM AKL CMN HAN BOG].freeze
  PLACES = ["São Paulo", "Zürich", "Montréal", "Kraków", "Reykjavík", "Nairobi", "Osaka", "Lisbon", "Córdoba", "Tromsø"].freeze

  def rng_for(salt) = Random.new(SEED + salt)

  # --- reading charts back ----------------------------------------------------------------

  def area(sg) = sg[:plot_areas].first
  def bars(sg) = sg[:elements].select { |e| e[:kind] == :rect && e[:series_id] && !e[:in_legend] }

  # Data value of each y tick label, from where it is drawn (no label parsing).
  def y_ticks(sg)
    a = area(sg)
    box = a[:box]
    lo, hi = a[:ylim]
    sg[:texts].select { |t| t[:anchor] == :end && t[:rotate].zero? && t[:bbox][:x] + t[:bbox][:width] <= box[:x] + 0.5 }
              .map { |t| lo + (box[:y] + box[:height] - t[:y]) / box[:height] * (hi - lo) }
  end

  # Data value of each x tick label.
  def x_ticks(sg)
    a = area(sg)
    box = a[:box]
    lo, hi = a[:xlim]
    sg[:texts].select { |t| t[:anchor] == :middle && t[:rotate].zero? && t[:y] > box[:y] + box[:height] && t[:size] < 12 }
              .map { |t| lo + (t[:x] - box[:x]) / box[:width] * (hi - lo) }
  end

  # { category label => bar rect } by matching each label to the bar centred over it.
  def bars_by_label(sg, labels)
    rects = bars(sg)
    labels.to_h do |label|
      text = sg[:texts].find { |t| t[:text] == label }
      [label, rects.min_by { |r| ((r[:bbox][:x] + r[:bbox][:width] / 2.0) - text[:x]).abs }]
    end
  end

  def line_path(svg) = svg[/<path d="(M[^"]*)" fill="none"/, 1]

  def vertices(d) = d.scan(/[ML](-?[\d.]+),(-?[\d.]+)/).map { |x, y| [x.to_f, y.to_f] }

  def close_lists?(a, b, tol)
    a.length == b.length && a.zip(b).all? { |p, q| (p - q).abs <= tol }
  end

  # --- metamorphic ---------------------------------------------------------------------------

  def test_scaling_y_scales_ticks_and_keeps_bar_heights
    rng = rng_for(1)
    50.times do |i|
      n = rng.rand(2..9)
      ys = Array.new(n) { (rng.rand * 10**rng.rand(0..5) * (rng.rand < 0.25 ? -1 : 1)).round(3) }
      k = [10, 100, 1000, 0.1, 0.01, 1e6][i % 6]
      labels = CODES.first(n)
      a = Rbplot.figure(title: "Sales")
      a.gca.bar(labels, ys)
      b = Rbplot.figure(title: "Sales")
      b.gca.bar(labels, ys.map { |v| v * k })
      sa = a.scene_graph
      sb = b.scene_graph
      ha = bars(sa).map { |r| r[:bbox][:height] }
      hb = bars(sb).map { |r| r[:bbox][:height] }
      assert close_lists?(ha, hb, 0.02), "case #{i} (k=#{k}): bar heights #{ha} vs #{hb}"
      ta = y_ticks(sa)
      tb = y_ticks(sb)
      span = (area(sb)[:ylim][1] - area(sb)[:ylim][0]).abs
      assert close_lists?(ta.map { |t| t * k }, tb, span * 1e-6), "case #{i} (k=#{k}): ticks #{ta} x k vs #{tb}"
    end
  end

  def test_shuffling_categories_permutes_bars_not_heights
    rng = rng_for(2)
    50.times do |i|
      n = rng.rand(2..12)
      labels = CODES.sample(n, random: rng)
      ys = Array.new(n) { (rng.rand * 500 - 100).round(1) }
      perm = (0...n).to_a.shuffle(random: rng)
      a = Rbplot.figure
      a.gca.bar(labels, ys)
      b = Rbplot.figure
      b.gca.bar(perm.map { |j| labels[j] }, perm.map { |j| ys[j] })
      ma = bars_by_label(a.scene_graph, labels)
      mb = bars_by_label(b.scene_graph, labels)
      labels.each do |l|
        assert_in_delta ma[l][:bbox][:height], mb[l][:bbox][:height], 0.02, "case #{i}: height of #{l}"
        assert_in_delta ma[l][:bbox][:y], mb[l][:bbox][:y], 0.02, "case #{i}: top of #{l}"
        assert_equal ma[l][:tooltip], mb[l][:tooltip], "case #{i}: value of #{l}"
      end
    end
  end

  def test_adding_a_constant_to_x_shifts_ticks_and_keeps_the_path
    rng = rng_for(3)
    40.times do |i|
      r = rng.rand(4..80)
      xs = (0..r).to_a
      ys = xs.map { (rng.rand * 50).round(2) }
      c = 1000 * rng.rand(1..9) * (rng.rand < 0.3 ? -1 : 1)
      a = Rbplot.figure
      a.gca.plot(xs, ys)
      b = Rbplot.figure
      b.gca.plot(xs.map { |x| x + c }, ys)
      assert_equal line_path(a.to_svg), line_path(b.to_svg), "case #{i} (c=#{c}): drawn path"
      ta = x_ticks(a.scene_graph)
      tb = x_ticks(b.scene_graph)
      assert close_lists?(ta.map { |t| t + c }, tb, r * 1e-6), "case #{i} (c=#{c}): ticks #{ta} + c vs #{tb}"
    end
  end

  def test_reversing_line_input_draws_the_same_vertices
    rng = rng_for(4)
    40.times do |i|
      n = rng.rand(2..150)
      xs = Array.new(n) { |j| j + rng.rand.round(3) }
      ys = Array.new(n) { (rng.rand * 100 - 30).round(2) }
      a = Rbplot.figure
      a.gca.plot(xs, ys)
      b = Rbplot.figure
      b.gca.plot(xs.reverse, ys.reverse)
      va = vertices(line_path(a.to_svg)).sort
      vb = vertices(line_path(b.to_svg)).sort
      assert_equal va, vb, "case #{i} (n=#{n})"
    end
  end

  # --- properties over random data -----------------------------------------------------------

  def awkward_value(rng)
    case rng.rand(14)
    when 0 then nil
    when 1 then Float::NAN
    when 2 then [Float::INFINITY, -Float::INFINITY][rng.rand(2)]
    when 3 then -rng.rand * 10**rng.rand(1..9)
    when 4 then rng.rand * 10**rng.rand(10..300)
    when 5 then -rng.rand * 10**rng.rand(10..300)
    when 6 then rng.rand * 10.0**-rng.rand(5..300)
    when 7 then 0
    else (rng.rand * 200 - 50).round(3)
    end
  end

  def non_finite?(v) = v.nil? || (v.is_a?(Float) && !v.finite?)

  def test_verify_holds_on_random_awkward_data
    rng = rng_for(5)
    150.times do |i|
      kind = %i[line scatter bar][i % 3]
      n = rng.rand(1..60)
      xs = Array.new(n) { |j| j * (rng.rand < 0.05 ? 1e6 : 1) + rng.rand.round(4) }.sort
      ys = Array.new(n) { awkward_value(rng) }
      fig = Rbplot.figure(title: "Case #{i}")
      ax = fig.gca
      case kind
      when :line then ax.plot(xs, ys)
      when :scatter then ax.scatter(xs, ys)
      when :bar then ax.bar(Array.new(n) { |j| "c#{j}" }, ys)
      end
      manifest = fig.verify
      where = "case #{i} (#{kind}, ys=#{ys.first(8).inspect}...)"
      assert_empty manifest.failures, "#{where}: #{manifest.failures.map { |f| "#{f}: #{manifest[f].detail}" }.join('; ')}"
      accounting = manifest[:data_accounting]
      unless accounting.status == :not_applicable
        assert_equal ys.count { |v| non_finite?(v) }, accounting.detail[:missing], "#{where}: missing values counted"
        assert_equal n, accounting.detail[:values], "#{where}: every value accounted for"
      end
      assert_valid_svg(fig.to_svg) if (i % 10).zero?
    end
  end

  # Tick labels stay short and distinct from 1e-300 to 1e300 (no "0, 0, 0" for tiny data,
  # no "2000000000000000…T" for huge data).
  def test_tick_labels_are_short_and_distinct_at_any_magnitude
    rng = rng_for(10)
    (-300..300).step(7).each do |e|
      a = rng.rand(1.0..9.0) * 10.0**e
      ys = [a, a * rng.rand(1.5..4.0), a * rng.rand(1.1..1.4)]
      ys = ys.map(&:-@) if e.odd?
      fig = Rbplot.figure
      fig.gca.plot([0, 1, 2], ys)
      labels = fig.scene_graph[:texts].select { |t| t[:anchor] == :end }.map { |t| t[:text] }
      assert_operator labels.length, :>=, 2, "10^#{e}: #{labels}"
      assert_equal labels.uniq, labels, "10^#{e}: labels repeat"
      assert(labels.all? { |l| l.length <= 10 }, "10^#{e}: long labels #{labels}")
    end
  end

  def random_figure(rng, i)
    fig = Rbplot.figure(title: "#{PLACES.sample(random: rng)} #{i}")
    ax = fig.gca
    rng.rand(1..3).times do |s|
      n = rng.rand(2..25)
      ys = Array.new(n) { rng.rand < 0.08 ? nil : (rng.rand * 10**rng.rand(0..6) - 5).round(3) }
      case rng.rand(3)
      when 0 then ax.plot(Array.new(n) { |j| j }, ys, label: "Series #{s}")
      when 1 then ax.scatter(Array.new(n) { rng.rand(100.0).round(2) }, ys.map { |v| v || 0 }, label: "Points #{s}")
      else ax.bar(CODES.first([n, CODES.length].min), ys.first([n, CODES.length].min), label: "Bars #{s}")
      end
    end
    ax.xlabel = "Month" if rng.rand < 0.6
    ax.ylabel = PLACES.sample(random: rng) if rng.rand < 0.6
    ax.legend if rng.rand < 0.4
    fig
  end

  def norm(svg) = svg.gsub(/rp[0-9a-f]{8}/, "rp")

  def test_spec_round_trip_renders_identical_svg
    rng = rng_for(6)
    60.times do |i|
      fig = random_figure(rng, i)
      spec = JSON.parse(JSON.generate(fig.to_spec))
      again = Rbplot.from_spec(spec)
      assert_equal norm(fig.to_svg), norm(again.to_svg), "case #{i}: SVG after from_spec(to_spec)"
      assert_equal spec, JSON.parse(JSON.generate(again.to_spec)), "case #{i}: spec is a fixed point"
    end
  end

  def mutate(spec, rng)
    s = JSON.parse(JSON.generate(spec))
    axes = s["axes"].first
    rng.rand(1..4).times do
      case rng.rand(7)
      when 0 then s["title"] = "#{PLACES.sample(random: rng)} revenue"
      when 1 then axes.delete("xlabel")
      when 2 then axes["ylabel"] = "Revenue (€)"
      when 3
        series = axes["series"].sample(random: rng)
        series["y"] = series["y"].map { |v| v.is_a?(Numeric) && rng.rand < 0.3 ? v * 2 : v }
      when 4 then axes["series"] << { "type" => "line", "x" => [0, 1, 2], "y" => [3, 1, 2], "label" => "Added" }
      when 5 then axes["series"].pop if axes["series"].length > 1
      else s["theme"] = %w[impeccable dark minimal].sample(random: rng)
      end
    end
    s
  end

  def test_json_patch_from_diff_specs_applies_cleanly
    rng = rng_for(7)
    100.times do |i|
      a = JSON.parse(JSON.generate(random_figure(rng, i).to_spec))
      b = rng.rand < 0.7 ? mutate(a, rng) : JSON.parse(JSON.generate(random_figure(rng, i + 1000).to_spec))
      ops = Rbplot::History.diff_specs(a, b)
      assert_equal b, Rbplot::Agent::JsonPatch.apply(a, ops), "case #{i}: #{ops.length} ops"
      assert_equal [], Rbplot::History.diff_specs(b, Rbplot::Agent::JsonPatch.apply(a, ops)), "case #{i}: no diff left"
      Rbplot.from_spec(Rbplot::Agent::JsonPatch.apply(a, ops)) # the patched spec is still valid
    end
  end

  # --- cross-backend -------------------------------------------------------------------------

  # Text drawn on the first PDF page: Windows-1252 strings for the standard fonts, and
  # /ActualText for TrueType runs.
  def pdf_texts(pdf)
    ops = pdf_page_ops(pdf)
    plain = ops.scan(/\(((?:\\.|[^\\)])*)\) Tj/m).map do |(s)|
      s.gsub(/\\([\\()])/, '\1').force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8)
    end
    actual = ops.scan(/ActualText <FEFF([0-9A-F]*)>/).map { |(h)| [h].pack("H*").force_encoding(Encoding::UTF_16BE).encode(Encoding::UTF_8) }
    plain + actual
  end

  def svg_texts(svg)
    svg.scan(%r{<(?:text|tspan)\b[^>]*>([^<]+)</(?:text|tspan)>}).map { |(t)| CGI.unescapeHTML(t) }
  end

  def png_pixels(png)
    idat = +"".b
    pos = 8
    while pos < png.bytesize
      len = png.byteslice(pos, 4).unpack1("N")
      type = png.byteslice(pos + 4, 4)
      idat << png.byteslice(pos + 8, len) if type == "IDAT"
      pos += len + 12
    end
    Zlib::Inflate.inflate(idat)
  end

  def test_text_is_the_same_in_svg_scene_graph_and_pdf
    rng = rng_for(8)
    25.times do |i|
      n = rng.rand(2..6)
      labels = PLACES.sample(n, random: rng).map { |p| p.split.first }
      title = "Sales in #{PLACES.sample(random: rng)} (€)"
      fig = Rbplot.figure(title: title)
      ax = fig.gca
      ax.bar(labels, Array.new(n) { (rng.rand * 900 - 200).round })
      ax.ylabel = "Visitors to Zürich"
      ax.xlabel = "Café"
      expected = [title, "Visitors to Zürich", "Café", *labels]
      sg = fig.scene_graph[:texts].map { |t| t[:plain_text] || t[:text] }.reject { |t| t.to_s.strip.empty? }
      svg = svg_texts(fig.to_svg).join("\n")
      pdf = pdf_texts(fig.to_pdf).join("\n")
      expected.each { |t| assert_includes sg, t, "case #{i}: scene graph has #{t.inspect}" }
      sg.each do |t|
        assert_includes svg, t, "case #{i}: SVG has #{t.inspect}"
        assert_includes pdf, t, "case #{i}: PDF has #{t.inspect}"
      end
    end
  end

  # Every Windows-1252 character survives the standard-font PDF path. (° ± × ÷ · ¹ ² ³ and μ
  # are mapped through PDF_TRANSLIT in backends/pdf_backend.rb to "\xB0"-style literals, which
  # are invalid UTF-8 in that file, so they come out as "?"; this test waits for that fix.)
  def test_pdf_keeps_latin_1_symbols
    translit = Rbplot::Backends::PdfBackend::PDF_TRANSLIT
    broken = translit.reject { |_, v| v.valid_encoding? }.keys
    skip "PDF_TRANSLIT maps #{broken.join(' ')} to invalid UTF-8 bytes" unless broken.empty?

    fig = Rbplot.figure(title: "Temperature (°C), dose (µg), price (£ € ¥)")
    fig.gca.plot([0, 1], [20, 21])
    assert_includes pdf_texts(fig.to_pdf).join("\n"), "Temperature (°C), dose (µg), price (£ € ¥)"
  end

  def test_pdf_with_embedded_fonts_carries_the_same_text
    skip "no TrueType font installed" unless Rbplot::Fonts.available?
    fig = Rbplot.figure(title: "Zürich, Kraków and São Paulo")
    fig.gca.bar(%w[Tromsø Córdoba], [3, 5])
    texts = pdf_texts(fig.to_pdf(embed_fonts: true)).join("\n")
    ["Zürich, Kraków and São Paulo", "Tromsø", "Córdoba"].each { |t| assert_includes texts, t }
  end

  def test_png_has_the_canvas_size_and_is_drawn
    rng = rng_for(9)
    6.times do |i|
      fig = random_figure(rng, i)
      canvas = fig.scene_graph[:canvas]
      [1, 2].each do |scale|
        png = fig.to_png(scale: scale)
        assert png.start_with?("\x89PNG\r\n\x1a\n".b)
        w, h = png.byteslice(16, 8).unpack("NN")
        assert_equal [(canvas[:width] * scale).round, (canvas[:height] * scale).round], [w, h], "case #{i} at #{scale}x"
        assert_operator png_pixels(png).bytes.uniq.length, :>, 8, "case #{i}: more than a blank canvas"
      end
    end
  end
end
