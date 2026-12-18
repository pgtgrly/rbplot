# frozen_string_literal: true

require "json"

module Rbplot
  # Themes from an app's design tokens, so charts match the rest of the product.
  #
  #   Rbplot::Theme.from_tailwind("app/assets/tailwind/application.css")   # v4 @theme, or tailwind.config.js
  #   Rbplot::Theme.from_css("app/assets/stylesheets/tokens.css", dark: true)  # :root / .dark custom properties
  #   Rbplot::Theme.from_tokens("design/tokens.json")                       # W3C Design Tokens / Tokens Studio
  #
  # Recognised names: primary/brand/accent (the first series colour), background/surface,
  # foreground/text, muted, border, and chart-1..chart-N (shadcn/ui), which become the
  # palette as given. Anything missing is derived from the primary colour (Theme.from_brand).
  module DesignTokens
    module_function

    # name => hex from CSS custom properties. dark: true reads `.dark` / [data-theme=dark]
    # blocks over :root, as a dark scheme would.
    def from_css_text(css, dark: false)
      tokens = {}
      blocks = css.scan(/([^{}]+)\{([^{}]*)\}/m)
      blocks.each do |selector, body|
        sel = selector.strip
        is_dark = sel.match?(/\.dark\b|data-theme=["']?dark|prefers-color-scheme:\s*dark/)
        next if is_dark && !dark

        body.scan(/--([\w-]+)\s*:\s*([^;]+);/).each do |name, value|
          hex = parse_color(value.strip, tokens)
          tokens[name.sub(/\Acolor-/, "")] = hex if hex
        end
      end
      tokens
    end

    # name => hex from a Tailwind v3 config (colors under theme / theme.extend).
    def from_js_text(js)
      tokens = {}
      stack = []
      js.scan(/(['"]?[\w-]+['"]?)\s*:\s*(\{|['"][^'"]+['"])|(\})/) do |key, value, close|
        if close
          stack.pop
          next
        end
        name = key.delete("'\"")
        if value == "{"
          stack << name
        else
          hex = parse_color(value.delete("'\""), tokens)
          next unless hex

          path = (stack.drop_while { |s| !%w[colors color].include?(s) }.drop(1) + [name]).reject { |s| s == "DEFAULT" }
          tokens[path.join("-")] = hex
        end
      end
      tokens
    end

    # name => hex from W3C Design Tokens JSON ($value/$type) or Tokens Studio (value/type),
    # with {group.token} references resolved.
    def from_json(data)
      flat = {}
      walk = lambda do |node, path|
        next unless node.is_a?(Hash)

        if node.key?("$value") || (node.key?("value") && !node["value"].is_a?(Hash))
          type = node["$type"] || node["type"]
          flat[path.join(".")] = node["$value"] || node["value"] if type.nil? || type.to_s == "color"
        else
          node.each do |k, v|
            next if k.to_s.start_with?("$")

            # Plain { "background" => "#0e2240" } maps work as well as W3C $value tokens.
            v.is_a?(String) ? flat[(path + [k.to_s]).join(".")] = v : walk.call(v, path + [k.to_s])
          end
        end
      end
      walk.call(data, [])
      resolved = {}
      resolve = lambda do |v, depth = 0|
        if v.is_a?(String) && (m = v.match(/\A\{([^}]+)\}\z/)) && depth < 10
          resolve.call(flat[m[1]], depth + 1)
        else
          v
        end
      end
      flat.each do |k, v|
        hex = parse_color(resolve.call(v).to_s, {})
        resolved[k.tr(".", "-").sub(/\Acolors?-/, "")] = hex if hex
      end
      resolved
    end

    # hex for a CSS colour: #rgb, #rrggbb(aa), rgb(), hsl(), oklch(), bare "H S% L%"
    # (shadcn) or var(--name) of an already-read token.
    def parse_color(value, tokens)
      v = value.strip.downcase.sub(/\s*!important\z/, "")
      if (m = v.match(/\Avar\(--(?:color-)?([\w-]+)\)\z/)) then tokens[m[1]]
      elsif v.match?(/\A#\h{3}\z/) then "##{v[1] * 2}#{v[2] * 2}#{v[3] * 2}"
      elsif v.match?(/\A#\h{6}(\h{2})?\z/) then v[0, 7]
      elsif (m = v.match(/\Argba?\(\s*([\d.]+)[\s,]+([\d.]+)[\s,]+([\d.]+)/)) then Color.rgb_to_hex(*m.captures.map(&:to_f))
      elsif (m = v.match(/\Aoklch\(\s*([\d.]+)(%?)\s+([\d.]+)\s+([\d.]+)/))
        l = m[1].to_f / (m[2] == "%" ? 100.0 : 1.0)
        Color.oklch(l, m[3].to_f, m[4].to_f)
      elsif (m = v.match(/\A(?:hsla?\()?\s*([\d.]+)(?:deg)?[\s,]+([\d.]+)%[\s,]+([\d.]+)%/)) then hsl(*m.captures.map(&:to_f))
      elsif Color::CSS4.key?(v) then Color::CSS4[v]
      end
    end

    def hsl(h, s, l)
      s /= 100.0
      l /= 100.0
      c = (1 - (2 * l - 1).abs) * s
      x = c * (1 - ((h / 60.0) % 2 - 1).abs)
      m = l - c / 2
      r, g, b = case (h % 360) / 60
                when 0...1 then [c, x, 0]
                when 1...2 then [x, c, 0]
                when 2...3 then [0, c, x]
                when 3...4 then [0, x, c]
                when 4...5 then [x, 0, c]
                else [c, 0, x]
                end
      Color.rgb_to_hex((r + m) * 255, (g + m) * 255, (b + m) * 255)
    end

    def pick(tokens, *patterns)
      patterns.each do |pat|
        hit = tokens.keys.select { |k| k.match?(pat) }
        next if hit.empty?

        best = hit.min_by { |k| [k.match?(/-\d+\z/) ? (k.match?(/-(500|600)\z/) ? 1 : 2) : 0, k.length] }
        return tokens[best]
      end
      nil
    end

    def build_theme(tokens, name:, dark: nil)
      raise InvalidStyleError, "No colours found in the design tokens" if tokens.empty?

      primary = pick(tokens, /\A(primary|brand)(-\d+)?\z/, /\A(primary|brand)/, /accent/) || tokens.values.first
      bg = pick(tokens, /\A(background|bg)\z/, /\A(surface|canvas|base)\z/, /background/)
      dark = bg ? Color.relative_luminance(bg) < 0.25 : false if dark.nil?
      theme = Theme.from_brand(primary, dark: dark)
      fg = pick(tokens, /\A(foreground|text|ink|fg)\z/, /\A(text|foreground)-?(primary|default)?\z/)
      muted = pick(tokens, /\Amuted-foreground\z/, /\A(muted|subtle|secondary)(-foreground|-text)?\z/)
      border = pick(tokens, /\A(border|line|divider)\z/, /border/)
      charts = tokens.select { |k, _| k.match?(/\Achart-\d+\z/) }.sort_by { |k, _| k[/\d+/].to_i }.map(&:last)
      overrides = {}
      overrides.merge!(figure_facecolor: bg, axes_facecolor: bg, legend_facecolor: bg) if bg
      overrides.merge!(text_color: fg, title_color: fg) if fg
      overrides.merge!(subtitle_color: muted, caption_color: muted, axis_color: muted) if muted
      overrides.merge!(grid_color: border, minor_grid_color: border, spine_color: border, legend_edgecolor: border) if border
      overrides[:palette] = charts if charts.length >= 2
      theme = theme.with(**overrides) if theme.respond_to?(:with)
      Theme.register(name, theme) if name
      theme
    end
  end

  class Theme
    class << self
      def from_tokens(source, name: nil, dark: nil)
        data = source.is_a?(Hash) ? source : JSON.parse(File.exist?(source.to_s) ? File.read(source) : source)
        DesignTokens.build_theme(DesignTokens.from_json(data), name: name, dark: dark)
      end

      def from_css(source, name: nil, dark: false)
        css = File.exist?(source.to_s) ? File.read(source) : source.to_s
        DesignTokens.build_theme(DesignTokens.from_css_text(css, dark: dark), name: name, dark: dark ? true : nil)
      end

      # Tailwind v4 CSS (@theme / :root custom properties) or a v3 tailwind.config.js.
      def from_tailwind(source, name: nil, dark: false)
        text = File.exist?(source.to_s) ? File.read(source) : source.to_s
        tokens = if source.to_s.match?(/\.(c|m)?js\z/) || text.match?(/module\.exports|export default/)
                   DesignTokens.from_js_text(text)
                 else
                   DesignTokens.from_css_text(text, dark: dark)
                 end
        DesignTokens.build_theme(tokens, name: name, dark: dark ? true : nil)
      end
    end
  end
end
