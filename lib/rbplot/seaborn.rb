# frozen_string_literal: true

require_relative "artist/figure"
require_relative "artist/advanced_primitives"
require_relative "data"

module Rbplot
  # High-level Seaborn-inspired multi-panel statistical layouts (`jointplot`, `pairplot`).
  module Seaborn
    module_function

    # Bivariate joint distribution with marginal top & right KDE panels.
    # Supports `kind: :scatter | :hex | :reg` and tidy tabular inputs (`x:, y:` columns).
    def jointplot(x_or_data, y = nil, x: nil, y_col: nil, kind: :scatter,
                  color: nil, cmap: :mako, xlabel: nil, ylabel: nil,
                  title: nil, subtitle: nil, caption: nil,
                  figsize: [6.8, 6.2], theme: nil)
      if x && (y_col || y.is_a?(Symbol) || y.is_a?(String))
        yc = y_col || y
        cols = Data.extract_columns(x_or_data, x, yc)
        xs = cols[x].map(&:to_f)
        ys = cols[yc].map(&:to_f)
        xlabel ||= x.to_s
        ylabel ||= yc.to_s
      else
        norm = Data.normalize_xy(x_or_data, y)
        xs = norm[:x]
        ys = norm[:y]
      end

      fig = Figure.new(figsize: figsize, theme: theme, title: title, subtitle: subtitle, caption: caption)
      gs = fig.add_gridspec(5, 5, wspace: 0.04, hspace: 0.04)

      ax_joint = fig.add_subplot(gs[1..4, 0..3])
      ax_top   = fig.add_subplot(gs[0, 0..3])
      ax_right = fig.add_subplot(gs[1..4, 4])

      accent = color || fig.theme.color_at(0)

      case kind.to_sym
      when :hex, :hexbin
        ax_joint.hexbin(xs, ys, gridsize: 14, cmap: cmap, colorbar: false)
      when :reg, :regression
        ax_joint.regplot(xs, ys, order: 1, ci: true, show_r2: true, color: accent)
      else
        ax_joint.scatter(xs, ys, color: accent, alpha: 0.72, s: 4.5)
      end

      ax_joint.xlabel = xlabel if xlabel
      ax_joint.ylabel = ylabel if ylabel
      j_xlim = ax_joint.compute_limits(:x)
      j_ylim = ax_joint.compute_limits(:y)
      ax_joint.set_xlim(j_xlim)
      ax_joint.set_ylim(j_ylim)

      # Top marginal KDE aligned to joint xlim
      ax_top.kde(xs, color: accent, fill: true, linewidth: 1.8)
      ax_top.set_xlim(j_xlim)
      ax_top.hide_xticklabels = true
      ax_top.hide_yticklabels = true
      ax_top.grid(false)
      %i[top right left].each { |s| ax_top.spine(s, visible: false) }

      # Right marginal rotated KDE aligned to joint ylim
      y_kde = Artist::MathHelpers.gaussian_kde(ys, gridsize: 64, range: j_ylim)
      ax_right.fill_between(y_kde[:y], y_kde[:x], y_kde[:x], color: accent, alpha: 0.0) # bounds hint
      ax_right.series.clear
      # Plot rotated curve (density on X, variable on Y) + shaded fill back to x = 0
      poly_x = [0.0] + y_kde[:y] + [0.0]
      poly_y = [y_kde[:x].first] + y_kde[:x] + [y_kde[:x].last]
      ax_right.fill(poly_x, poly_y, color: accent, edgecolor: accent, linewidth: 1.7, alpha: 0.22)
      ax_right.set_ylim(j_ylim)
      ax_right.set_xlim(0.0, y_kde[:y].max * 1.12)
      ax_right.hide_xticklabels = true
      ax_right.hide_yticklabels = true
      ax_right.grid(false)
      %i[top right bottom].each { |s| ax_right.spine(s, visible: false) }
      ax_right.spine(:left, visible: true)

      fig
    end

    # N x N Pairwise Scatter & Diagonal KDE Matrix (Seaborn `sns.pairplot`).
    def pairplot(data, columns: nil, hue: nil, figsize: nil, theme: nil, title: nil, subtitle: nil, caption: nil)
      cols = infer_numeric_columns(data, columns, hue)
      raise InvalidDataError, "pairplot requires at least 2 numeric columns" if cols.length < 2

      n = cols.length
      size = figsize || [n * 2.5 + 0.8, n * 2.3 + 0.8]
      fig = Figure.new(figsize: size, theme: theme, title: title, subtitle: subtitle, caption: caption)
      gs = fig.add_gridspec(n, n, wspace: 0.08, hspace: 0.08)

      extracted = Data.extract_columns(data, *(cols + [hue]).compact)
      hue_vals = hue ? extracted[hue] : nil
      hue_keys = hue_vals ? hue_vals.map { |v| v.nil? ? "nil" : v.to_s }.uniq : [nil]

      n.times do |r|
        n.times do |c|
          ax = fig.add_subplot(gs[r, c])
          x_col = cols[c]
          y_col = cols[r]
          xs_all = extracted[x_col].map(&:to_f)
          ys_all = extracted[y_col].map(&:to_f)

          if r == c
            hue_keys.each_with_index do |hk, hi|
              subset = filter_by_hue(xs_all, hue_vals, hk)
              next if subset.length < 2

              ax.kde(subset, color: fig.theme.color_at(hi), fill: true, linewidth: 1.6,
                     label: (r.zero? && c.zero? && hk) ? hk : nil)
            end
          else
            hue_keys.each_with_index do |hk, hi|
              px, py = filter_xy_by_hue(xs_all, ys_all, hue_vals, hk)
              next if px.empty?

              ax.scatter(px, py, color: fig.theme.color_at(hi), s: 3.4, alpha: 0.72,
                         label: (r.zero? && c == n - 1 && hk) ? hk : nil)
            end
          end

          ax.hide_xticklabels = (r < n - 1)
          ax.hide_yticklabels = (c > 0)
          ax.xlabel = x_col.to_s if r == n - 1
          ax.ylabel = y_col.to_s if c.zero?
          ax.x_tick_count = 4
          ax.y_tick_count = 4
          ax.legend(false) unless (r.zero? && c == n - 1 && hue)
        end
      end

      fig
    end

    def infer_numeric_columns(data, columns, hue)
      return columns if columns

      candidates = if data.is_a?(Hash)
                     data.keys
                   elsif data.respond_to?(:columns)
                     data.columns
                   elsif data.is_a?(Array) && data.first.is_a?(Hash)
                     data.first.keys
                   else
                     raise InvalidDataError, "Pass `columns: [...]` for pairplot on #{data.class}"
                   end

      candidates.reject { |k| hue && k.to_s == hue.to_s }
    end

    def filter_by_hue(vals, hue_vals, key)
      return vals unless hue_vals

      vals.each_with_index.filter_map { |v, i| v if (hue_vals[i].nil? ? "nil" : hue_vals[i].to_s) == key }
    end

    def filter_xy_by_hue(xs, ys, hue_vals, key)
      return [xs, ys] unless hue_vals

      ox = []
      oy = []
      xs.each_with_index do |xv, i|
        next unless (hue_vals[i].nil? ? "nil" : hue_vals[i].to_s) == key

        ox << xv
        oy << ys[i]
      end
      [ox, oy]
    end
  end
end
