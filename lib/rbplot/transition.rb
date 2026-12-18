# frozen_string_literal: true

module Rbplot
  # Animated SVG transition between two states of a chart (SMIL, no JavaScript).
  #
  #   svg = Rbplot.transition(before_fig, after_fig, duration: 0.8)
  #
  # When both figures draw the same kinds of elements in the same order (the usual
  # case for "same chart, new data"), each shape tweens its geometry and changed
  # labels cross-fade. Otherwise the whole chart cross-fades.
  module Transition
    ATTR_RE = /([\w:-]+)="([^"]*)"/.freeze
    GEOMETRY = %w[x y width height cx cy r rx ry x1 y1 x2 y2 d points opacity fill-opacity].freeze

    module_function

    def svg(fig_a, fig_b, duration: 0.8, delay: 0.0, repeat: false)
      a = fig_a.is_a?(String) ? fig_a : fig_a.to_svg
      b = fig_b.is_a?(String) ? fig_b : fig_b.to_svg
      timing = %(begin="#{delay}s" dur="#{duration}s" fill="freeze"#{repeat ? ' repeatCount="indefinite"' : ''})
      tween(a, b, timing) || crossfade(a, b, timing)
    end

    SERIES_RE = %r{<g class="rp-series"[^>]*>(.*?)</g>}m.freeze
    ELEMENT_RE = %r{<([a-zA-Z]+)((?:\s+[\w:-]+="[^"]*")*)\s*(?:/>|>(.*?)</\1>)}m.freeze

    # Series tween strategy: axes, ticks and labels cross-fade (their values change),
    # while each series' shapes move from their old geometry to the new one.
    def tween(a, b, timing)
      series_a = a.scan(SERIES_RE).flatten
      series_b = b.scan(SERIES_RE).flatten
      return nil if series_a.empty? || series_a.length != series_b.length

      root = a[/<svg\b[^>]*>/]
      body = ->(svg) { svg.sub(/\A.*?<svg\b[^>]*>/m, "").sub(%r{</svg>\s*\z}, "").gsub(SERIES_RE, "") }
      ease = %(calcMode="spline" keyTimes="0;1" keySplines="0.4 0 0.2 1")
      groups = series_a.zip(series_b).map do |ga, gb|
        %(<g class="rp-series">#{tween_group(ga, gb, ease, timing)}</g>)
      end
      "#{root}<g>#{body.call(a)}#{fade(1, 0, timing)}</g><g opacity=\"0\">#{body.call(b)}#{fade(0, 1, timing)}</g>" \
        "#{groups.join}</svg>"
    end

    def fade(from, to, timing)
      %(<animate attributeName="opacity" from="#{from}" to="#{to}" #{timing}/>)
    end

    def tween_group(ga, gb, ease, timing)
      ea = ga.scan(ELEMENT_RE)
      eb = gb.scan(ELEMENT_RE)
      unless ea.length == eb.length && ea.map(&:first) == eb.map(&:first)
        return "<g>#{ga}#{fade(1, 0, timing)}</g><g opacity=\"0\">#{gb}#{fade(0, 1, timing)}</g>"
      end

      ea.zip(eb).map do |(tag, attrs_a, inner_a), (_, attrs_b, inner_b)|
        if tag == "text" && inner_a != inner_b
          %(<text#{attrs_a}>#{inner_a}#{fade(1, 0, timing)}</text><text#{attrs_b} opacity="0">#{inner_b}#{fade(0, 1, timing)}</text>)
        else
          anims = animations(attrs_a, attrs_b, ease, timing)
          inner = inner_a.to_s
          anims.empty? && inner.empty? ? "<#{tag}#{attrs_a}/>" : "<#{tag}#{attrs_a}>#{anims}#{inner}</#{tag}>"
        end
      end.join
    end

    def animations(attrs_a, attrs_b, ease, timing)
      ha = attrs_a.scan(ATTR_RE).to_h
      hb = attrs_b.scan(ATTR_RE).to_h
      GEOMETRY.filter_map do |key|
        from = ha[key]
        to = hb[key]
        next if from.nil? || to.nil? || from == to
        next if %w[d points].include?(key) && from.gsub(/[-\d.e]+/, "#") != to.gsub(/[-\d.e]+/, "#")

        %(<animate attributeName="#{key}" from="#{from}" to="#{to}" #{ease} #{timing}/>)
      end.join
    end

    def crossfade(a, b, timing)
      root = a[/<svg\b[^>]*>/]
      inner_a = a.sub(/\A.*?<svg\b[^>]*>/m, "").sub(%r{</svg>\s*\z}, "")
      <<~SVG.strip
        #{root}<g>#{inner_a}<animate attributeName="opacity" from="1" to="0" #{timing}/></g><g opacity="0">#{b}<animate attributeName="opacity" from="0" to="1" #{timing}/></g></svg>
      SVG
    end
  end

  def self.transition(fig_a, fig_b, **opts)
    Transition.svg(fig_a, fig_b, **opts)
  end
end
