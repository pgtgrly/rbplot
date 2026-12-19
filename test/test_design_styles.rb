# frozen_string_literal: true

require_relative "test_helper"
require "date"
require "json"

class TestDesignStyles < Minitest::Test
  C = Rbplot::Color
  STYLES = Rbplot::Theme.design_styles

  def chart(theme)
    fig, axes = Rbplot.subplots(1, 3, width: 900, height: 320, theme: theme, title: "Coffee exports")
    a, b, c = axes.flatten
    a.bar(%w[Brazil Vietnam Colombia], [3.9, 1.8, 0.8])
    a.title = "Million tonnes"
    b.plot([1, 2, 3, 4], [210, 230, 220, 240], label: "Arabica")
    b.plot([1, 2, 3, 4], [150, 160, 170, 165], label: "Robusta")
    c.pie([38, 17, 45], labels: %w[Brazil Vietnam Other])
    fig
  end

  def test_two_dozen_styles_are_available_everywhere
    assert_operator STYLES.length, :>=, 24
    %i[brutalist punk boho swiss bauhaus memphis art_deco synthwave terminal risograph wabi_sabi kawaii sketch].each do |s|
      assert_includes STYLES, s
      assert_includes Rbplot.style.available, s
      assert_includes Rbplot::Agent::Spec::VALID_THEMES, s.to_s
    end
    err = assert_raises(Rbplot::InvalidStyleError) { Rbplot::Theme.resolve(:vaporgoth) }
    assert_includes err.message, "brutalist"
  end

  def test_every_style_meets_contrast_and_colour_separation
    STYLES.each do |name|
      t = Rbplot::Theme.resolve(name)
      bg = t.figure_facecolor
      %i[text_color title_color subtitle_color caption_color axis_color].each do |role|
        assert_operator C.contrast_ratio(t.public_send(role), bg), :>=, 4.5, "#{name} #{role} must pass WCAG AA"
      end
      p4 = t.palette.first(4)
      assert_operator p4.combination(2).map { |x, y| C.delta_e(x, y) }.min, :>=, 0.04, "#{name}: first four colours too alike"
      cvd = p4.combination(2).map { |x, y| %i[deuteranopia protanopia].map { |ty| C.delta_e(C.simulate_cvd(x, ty), C.simulate_cvd(y, ty)) }.min }.min
      assert_operator cvd, :>=, 0.05, "#{name}: first four colours merge under colour blindness"
      next if t.effects&.dig(:outline)

      p4.each { |col| assert_operator C.contrast_ratio(col, bg), :>=, 2.99, "#{name}: #{col} needs 3:1 against #{bg}" }
    end
  end

  def test_every_style_renders_in_every_backend_and_is_deterministic
    STYLES.each do |name|
      fig = chart(name)
      svg = fig.to_svg
      assert_valid_svg svg
      assert_equal svg, chart(name).to_svg, "#{name}: same chart, same bytes (sketch wobble is seeded)"
      assert_operator fig.to_png.bytesize, :>, 1000
      assert fig.to_pdf.start_with?("%PDF")
      refute_empty fig.to_html
      assert_empty fig.critique.errors.map(&:code) - [:missing_axis_labels], "#{name}: critique errors"
    end
  end

  def test_effects_are_drawn
    plain = chart(:swiss).to_svg
    brut = chart(:brutalist).to_svg
    assert_includes brut, "COFFEE EXPORTS", "brutalist titles are upper case"
    assert_operator brut.scan("<rect").length, :>, plain.scan("<rect").length, "hard shadows add rectangles"
    assert_includes chart(:terminal).to_svg, "coffee exports"
    assert_match(/rotate\(-2\.5/, chart(:punk).to_svg)
    assert_operator chart(:academic).to_svg.scan("<line").length, :>, chart(:monochrome).to_svg.scan("<line").length + 10, "hatching"
    assert_operator chart(:synthwave).to_svg.scan("<path").length, :>=, chart(:swiss).to_svg.scan("<path").length + 4, "glow halos under each line"
    assert_operator chart(:memphis).to_svg.scan("<circle").length, :>, 200, "dot texture"
  end

  def test_effects_leave_plain_themes_and_the_scene_graph_alone
    fig = chart(:impeccable)
    sg = Rbplot::Backends::SceneGraphBackend.new(fig)
    assert_same sg, Rbplot::Backends::Effects.wrap(sg, Rbplot::Theme.resolve(:brutalist))
    svg_backend = Rbplot::Backends::SvgBackend.new(fig)
    assert_same svg_backend, Rbplot::Backends::Effects.wrap(svg_backend, Rbplot::Theme.resolve(:impeccable))
    brut = chart(:brutalist)
    plain_rects = Rbplot::Backends::SceneGraphBackend.new(brut).tap { |s| brut.render_to(s) }.elements.count { |e| e[:kind] == :rect }
    assert_operator plain_rects, :<, brut.to_svg.scan("<rect").length, "verification reads the data marks, not decoration"
    assert brut.verify[:bar_lengths_proportional].status == :passed
  end

  def test_spec_round_trip_keeps_the_style
    fig = chart(:risograph)
    spec = JSON.generate(fig.to_spec)
    assert_includes spec, %("theme":"risograph")
    assert_equal fig.to_svg, Rbplot.from_spec(spec).to_svg
  end

  def test_with_contrast_darkens_or_lightens_only_as_needed
    assert_equal "#0f766e", Rbplot::Theme.with_contrast("#0f766e", "#ffffff", 3.0)
    light = Rbplot::Theme.with_contrast("#ffe800", "#ffffff", 3.0)
    assert_operator C.contrast_ratio(light, "#ffffff"), :>=, 3.0
    dark = Rbplot::Theme.with_contrast("#1a1a40", "#000000", 3.0)
    assert_operator C.contrast_ratio(dark, "#000000"), :>=, 3.0
  end
end
