# frozen_string_literal: true

module Rbplot
  # How a chart reads for people with colour-vision deficiencies or low vision.
  #
  #   fig.simulate(:deuteranopia).save("as_deuteranope.png")   # also :protanopia, :tritanopia, :achromatopsia
  #   report = fig.contrast_report
  #   report.failures           # text and marks below WCAG contrast
  #   report.confusable         # series pairs that look alike under each deficiency
  #   puts report.to_markdown
  module Accessibility
    TYPES = %i[deuteranopia protanopia tritanopia achromatopsia].freeze
    # Below this OKLab distance two series colours are hard to tell apart.
    CONFUSABLE_DELTA_E = 0.055

    Check = Struct.new(:role, :label, :color, :background, :ratio, :required, keyword_init: true) do
      def passes?
        ratio >= required
      end

      def to_h
        { role: role, label: label, color: color, background: background, ratio: ratio.round(2), required: required, passes: passes? }
      end
    end

    Report = Struct.new(:checks, :confusable, keyword_init: true) do
      def failures
        checks.reject(&:passes?)
      end

      def passed?
        failures.empty? && confusable.values.all?(&:empty?)
      end

      def to_h
        { checks: checks.map(&:to_h), confusable: confusable, passed: passed? }
      end

      def to_markdown
        lines = ["| Element | Colour | Contrast | Needs | |", "|---|---|---:|---:|---|"]
        checks.each do |c|
          lines << "| #{c.role}#{c.label ? " (#{c.label})" : ''} | #{c.color} on #{c.background} | #{c.ratio.round(2)}:1 | #{c.required}:1 | #{c.passes? ? 'pass' : 'FAIL'} |"
        end
        confusable.each do |type, pairs|
          pairs.each { |a, b, d| lines << "\n#{type}: #{a} and #{b} look alike (ΔE #{d.round(3)})" }
        end
        lines.join("\n")
      end
    end

    # The rendered chart as seen with a colour-vision deficiency.
    Simulation = Struct.new(:figure, :type) do
      def to_svg
        Accessibility.recolor_svg(figure.to_svg, type)
      end

      def to_png(scale: 1)
        backend = Backends.build(:png, figure)
        backend.native = false if backend.respond_to?(:native=)
        backend.scale = scale.to_f if backend.respond_to?(:scale=)
        figure.render_to(backend)
        w = backend.instance_variable_get(:@width)
        h = backend.instance_variable_get(:@height)
        Raster.encode_png(w, h, Accessibility.recolor_rgba(backend.rgba_buffer, type))
      end

      def save(path)
        File.extname(path).casecmp(".png").zero? ? File.binwrite(path, to_png) : File.write(path, to_svg)
        path
      end
    end

    module_function

    def simulate(figure, type)
      t = type.to_sym
      raise InvalidStyleError, "type must be one of #{TYPES.join(', ')}" unless TYPES.include?(t)

      Simulation.new(figure, t)
    end

    def convert(hex, type)
      return grey(hex) if type == :achromatopsia

      Color.simulate_cvd(hex, type)
    end

    def grey(hex)
      v = (Color.relative_luminance(hex)**(1 / 2.2) * 255).round.clamp(0, 255)
      Color.rgb_to_hex(v, v, v)
    end

    def recolor_svg(svg, type)
      cache = {}
      svg.gsub(/#[0-9a-fA-F]{6}\b/) { |hex| cache[hex] ||= convert(hex.downcase, type) }
    end

    def recolor_rgba(rgba, type)
      cache = {}
      out = rgba.b.dup
      (0...(out.bytesize / 4)).each do |i|
        px = out.byteslice(4 * i, 3)
        mapped = cache[px] ||= begin
          r, g, b = px.unpack("C3")
          Color.hex_to_rgb(convert(Color.rgb_to_hex(r, g, b), type)).pack("C3")
        end
        out[4 * i, 3] = mapped
      end
      out
    end

    def report(figure)
      t = figure.theme
      bg = Color.resolve(t.figure_facecolor)
      plot_bg = t.axes_facecolor.to_s == "none" ? bg : Color.resolve(t.axes_facecolor)
      checks = []
      { title: t.title_color, text: t.text_color, "tick labels": t.axis_color, subtitle: t.subtitle_color }.each do |role, color|
        next unless color

        hex = Color.resolve(color)
        checks << Check.new(role: role, color: hex, background: bg, ratio: Color.contrast_ratio(hex, bg), required: 4.5)
      end
      series_colors = []
      figure.axes.each do |ax|
        ax.series.each do |s|
          next unless s.respond_to?(:color) && s.color.is_a?(String) && s.color.start_with?("#")

          hex = Color.resolve(s.color)
          series_colors << [s.label&.to_s || "series", hex]
          # WCAG 1.4.11: graphical objects need 3:1 against what they sit on.
          checks << Check.new(role: :series, label: s.label&.to_s, color: hex, background: plot_bg,
                              ratio: Color.contrast_ratio(hex, plot_bg), required: 3.0)
        end
      end
      distinct = series_colors.uniq { |_, hex| hex }
      confusable = TYPES.to_h do |type|
        mapped = distinct.map { |name, hex| [name, convert(hex, type)] }
        pairs = mapped.combination(2).filter_map do |(n1, c1), (n2, c2)|
          d = Color.delta_e(c1, c2)
          [n1, n2, d] if d < CONFUSABLE_DELTA_E
        end
        [type, pairs]
      end
      Report.new(checks: checks, confusable: confusable)
    end
  end
end
