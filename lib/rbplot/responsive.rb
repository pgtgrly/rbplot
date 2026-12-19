# frozen_string_literal: true

module Rbplot
  # Charts that reflow on small screens instead of shrinking.
  #
  #   fig.to_responsive_html                      # wide and narrow layouts in one block
  #   fig.to_responsive_html(breakpoint: 600)
  #   rbplot_chart(..., responsive: true)         # in a Rails view
  #
  # The narrow layout is the same chart rebuilt from its Chart Spec for a phone-sized canvas:
  # vertical category bars become horizontal bars (labels stay readable instead of rotating),
  # the legend moves under the plot, and the canvas gets taller. A CSS container query picks
  # the layout from the width the chart actually has, so it also works in a sidebar or a
  # card, and needs no JavaScript.
  module Responsive
    module_function

    def narrow_spec(spec, width: 400)
      s = deep_dup(spec)
      h0 = (s[:height] || 450).to_f
      s[:width] = width
      s[:height] = [(h0 * 1.15).round, 360].max
      flip = ->(series) { series.map { |ser| flip_bar(ser) } }
      s[:series] = flip.call(s[:series]) if s[:series].is_a?(Array)
      Array(s[:axes]).each { |ax| ax[:series] = flip.call(ax[:series]) if ax[:series].is_a?(Array) }
      s
    end

    def flip_bar(ser)
      return ser unless ser.is_a?(Hash) && ser[:type].to_s == "bar"

      cats = ser[:x]
      return ser unless cats.is_a?(Array) && cats.length >= 4 && cats.all? { |c| c.is_a?(String) }

      out = ser.reject { |k, _| %i[x y].include?(k) }
      out.merge(type: "barh", y: cats, x: ser[:y])
    end

    def multi_series?(s)
      Array(s[:series]).count { |x| x.is_a?(Hash) && x[:label] } > 1
    end

    def deep_dup(obj)
      case obj
      when Hash then obj.to_h { |k, v| [k.is_a?(String) ? k.to_sym : k, deep_dup(v)] }
      when Array then obj.map { |v| deep_dup(v) }
      else obj
      end
    end

    def html(figure, breakpoint: 560, narrow_width: 400)
      wide = figure.to_svg
      narrow = begin
        Agent::Spec.from_spec(narrow_spec(figure.to_spec, width: narrow_width), validate: false, allow_files: true).to_svg
      rescue Rbplot::Error, ArgumentError, NoMethodError
        nil
      end
      return %(<div class="rbplot-chart">#{wide}</div>) unless narrow

      id = "rpr#{figure.dom_seed}"
      <<~HTML.strip
        <div class="rbplot-responsive" id="#{id}" style="container-type:inline-size">
        <style>##{id} .rp-narrow{display:none}##{id} svg{max-width:100%;height:auto}@container (max-width:#{breakpoint.to_i}px){##{id} .rp-wide{display:none}##{id} .rp-narrow{display:block}}</style>
        <div class="rp-wide">#{wide}</div><div class="rp-narrow">#{narrow}</div>
        </div>
      HTML
    end
  end

  class Figure
    # The chart in two layouts, switched by the width it is shown at (see Rbplot::Responsive).
    def to_responsive_html(breakpoint: 560, narrow_width: 400)
      Responsive.html(self, breakpoint: breakpoint, narrow_width: narrow_width)
    end
  end
end
