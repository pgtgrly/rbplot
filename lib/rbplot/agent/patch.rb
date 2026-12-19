# frozen_string_literal: true

require_relative "../color"
require_relative "../theme"
require_relative "spec"
require_relative "critique"

module Rbplot
  module Agent
    # Surgical Chart Patching (`fig.patch(ops)`) & Deterministic Auto-Storytelling (`fig.annotate_insights!`).
    # Lets AI agents and interactive workflows refine an existing Figure with a few short operations
    # (highlight focal series, switch theme, add target line, annotate anomalies/changepoints)
    # without ever re-emitting datasets or full specs.
    module Patch
      module_function

      # Applies an Array of patch operation hashes (or a single op hash) to a `Rbplot::Figure`.
      # Returns `{ figure:, applied: [...], audit: Critique::Report }`.
      def apply(figure, ops)
        list = ops.is_a?(Array) ? ops : [ops]
        applied = []

        list.each do |raw_op|
          op = Spec.deep_symbolize(raw_op)
          action = (op[:op] || op[:action]).to_s
          ax_idx = (op[:axes] || op[:axes_index] || 0).to_i
          ax = figure.axes[ax_idx] || figure.current_axes

          case action
          when "set_theme"
            figure.theme = op[:theme].to_sym
            applied << "Switched theme to :#{figure.theme.name}"
          when "set_title"
            if op[:figure]
              figure.suptitle(op[:title].to_s)
            else
              ax.title = op[:title].to_s
            end
            applied << "Updated title to #{op[:title].inspect}"
          when "set_subtitle"
            if op[:figure]
              figure.fig_subtitle(op[:subtitle].to_s)
            else
              ax.subtitle = op[:subtitle].to_s
            end
            applied << "Updated subtitle"
          when "set_caption"
            figure.caption = op[:caption].to_s
            applied << "Updated caption"
          when "set_labels"
            ax.xlabel = op[:xlabel].to_s if op.key?(:xlabel)
            ax.ylabel = op[:ylabel].to_s if op.key?(:ylabel)
            ax.zlabel = op[:zlabel].to_s if op.key?(:zlabel)
            applied << "Updated axis labels"
          when "set_limits"
            ax.set_xlim(op[:xlim]) if op[:xlim]
            ax.set_ylim(op[:ylim]) if op[:ylim]
            applied << "Updated axis limits"
          when "set_formatters"
            ax.xformatter = op[:xformatter].to_sym if op[:xformatter]
            ax.yformatter = op[:yformatter].to_sym if op[:yformatter]
            applied << "Updated tick formatters"
          when "set_direct_labels"
            ax.direct_labels = !!op.fetch(:enabled, true)
            applied << "Set direct_labels = #{ax.direct_labels}"
          when "resize"
            figure.resize!(width: op[:width], height: op[:height])
            applied << "Resized canvas to #{figure.width}x#{figure.height}"
          when "add_hline"
            ax.axhline(op[:y].to_f, color: op[:color] || "#64748b",
                                    linestyle: (op[:linestyle] || :dashed).to_sym,
                                    label: op[:label])
            applied << "Added horizontal reference line at y=#{op[:y]}"
          when "add_vline"
            ax.axvline(Spec.coerce_scalar(op[:x]), color: op[:color] || "#64748b",
                                                   linestyle: (op[:linestyle] || :dashed).to_sym,
                                                   label: op[:label])
            applied << "Added vertical reference line at x=#{op[:x]}"
          when "add_annotation"
            ax.annotate(
              op[:text].to_s,
              xy: [Spec.coerce_scalar(op[:xy][0]), op[:xy][1].to_f],
              xytext: op[:xytext] ? [Spec.coerce_scalar(op[:xytext][0]), op[:xytext][1].to_f] : nil,
              color: op[:color]
            )
            applied << "Added annotation #{op[:text].inspect}"
          when "add_series"
            Spec.add_series(ax, op[:series] || op)
            applied << "Added series (#{(op[:series] || op)[:type]})"
          when "remove_series"
            removed = remove_matching_series(ax, op[:label], op[:index])
            applied << "Removed #{removed} series" if removed > 0
          when "highlight_series"
            count = highlight_focal_series(
              ax,
              target: op[:label] || op[:series] || op[:index],
              color: op[:color] || "#be123c",
              mute_color: op[:mute_color] || "#94a3b8",
              mute_alpha: (op[:mute_alpha] || 0.35).to_f,
              mute_others: op.fetch(:mute_others, true)
            )
            applied << "Highlighted #{count} focal series (muted others: #{op.fetch(:mute_others, true)})"
          when "annotate_insights"
            added = annotate_insights!(figure, max_per_axes: (op[:max_per_axes] || 2).to_i)
            applied << "Auto-annotated #{added.length} statistical event(s)"
          when "auto_fix"
            res = Critique.auto_fix!(figure)
            applied.concat(res[:applied_fixes])
          else
            raise SpecError.new(
              "Unknown patch operation #{action.inspect}",
              diagnostics: [{
                path: "$.op",
                message: "Unknown patch op #{action.inspect}",
                suggestion: "Use set_theme, set_title, set_subtitle, set_caption, set_labels, set_limits, set_formatters, set_direct_labels, resize, add_hline, add_vline, add_annotation, add_series, remove_series, highlight_series, annotate_insights, or auto_fix"
              }]
            )
          end
        end

        { figure: figure, applied: applied, audit: Critique.audit(figure) }
      end

      # Editorial Auto-Storytelling: deterministically detects peaks, troughs, z-score anomalies,
      # and CUSUM step-change changepoints on 2D numeric series and places clean callout annotations.
      def annotate_insights!(figure, max_per_axes: 2, anomalies: true, changepoints: true, extrema: true)
        added = []
        figure.axes.each do |ax|
          next if ax.polar? || ax.three_d?

          primary = ax.series.find { |s| s.is_a?(Artist::Line2D) || s.is_a?(Artist::AreaSeries) }
          next unless primary

          xs = primary.x
          ys = primary.is_a?(Artist::AreaSeries) ? primary.y1 : primary.y
          pairs = xs.zip(ys).select { |x, y| x.is_a?(Numeric) && y.is_a?(Numeric) && x.finite? && y.finite? }
          next if pairs.length < 5

          vals = pairs.map(&:last)
          x_span = [pairs.last[0] - pairs.first[0], 1e-6].max
          y_lo, y_hi = vals.minmax
          y_span = [y_hi - y_lo, 1e-6].max

          dark_surface = Color.relative_luminance(ax.theme.axes_facecolor) < 0.25
          anom_color = dark_surface ? "#fb7185" : "#be123c"
          shift_color = dark_surface ? "#fbbf24" : "#b45309"

          events = []

          # 1. Z-score Anomalies (|z| >= 2.2)
          if anomalies
            mean = vals.sum / vals.length.to_f
            std = Math.sqrt(vals.sum { |v| (v - mean)**2 } / vals.length.to_f)
            if std > 1e-9
              best_anom = pairs.max_by { |_, y| (y - mean).abs / std }
              z = (best_anom[1] - mean) / std
              if z.abs >= 2.2
                events << { priority: 1, x: best_anom[0], y: best_anom[1],
                            text: format("Anomaly (%+.1fσ): %s", z, fmt_short(best_anom[1])),
                            color: anom_color }
              end
            end
          end

          # 2. CUSUM Step-Change Changepoint Detection (pure Ruby!)
          if changepoints && pairs.length >= 8
            cp_idx = detect_cusum_changepoint(vals)
            if cp_idx && cp_idx >= 2 && cp_idx <= pairs.length - 3
              before_m = vals[0...cp_idx].sum / cp_idx.to_f
              after_m = vals[cp_idx..].sum / (pairs.length - cp_idx).to_f
              shift_pct = before_m.abs > 1e-6 ? ((after_m - before_m) / before_m.abs * 100.0) : 0.0
              if shift_pct.abs >= 15.0
                cx, cy = pairs[cp_idx]
                events << { priority: 2, x: cx, y: cy,
                            text: format("Shift %+.0f%%", shift_pct),
                            color: shift_color }
              end
            end
          end

          # 3. Global Peak
          if extrema
            pk = pairs.max_by(&:last)
            events << { priority: 3, x: pk[0], y: pk[1],
                        text: "Peak: #{fmt_short(pk[1])}",
                        color: primary.color }
          end

          # Deduplicate close events along X so callouts never collide
          selected = []
          events.sort_by { |e| e[:priority] }.each do |ev|
            break if selected.length >= max_per_axes
            next if selected.any? { |s| ((s[:x] - ev[:x]).abs / x_span) < 0.16 }

            selected << ev
          end

          selected.each do |ev|
            # Place text cleanly away from right edge with matching horizontal anchor so arrow never crosses text
            rel_x = (ev[:x] - pairs.first[0]) / x_span
            place_left = rel_x > 0.62
            dx = place_left ? -x_span * 0.12 : x_span * 0.08
            dy = (ev[:y] > y_lo + y_span * 0.78) ? -y_span * 0.08 : y_span * 0.14
            ha = place_left ? :right : :left
            ax.annotate(ev[:text], xy: [ev[:x], ev[:y]], xytext: [ev[:x] + dx, ev[:y] + dy],
                                   color: ev[:color], size: 10.5, weight: 600, ha: ha)
            added << ev
          end
        end
        added
      end

      def detect_cusum_changepoint(vals)
        n = vals.length
        mean = vals.sum / n.to_f
        std = Math.sqrt(vals.sum { |v| (v - mean)**2 } / n.to_f)
        return nil if std < 1e-9

        cum = 0.0
        cusums = vals.map { |v| cum += (v - mean) }
        max_abs_idx = cusums.each_with_index.max_by { |c, _| c.abs }.last
        # Significance test: normalized CUSUM range > 1.35 * sqrt(n) * std
        range = cusums.max - cusums.min
        return nil if range < 1.35 * Math.sqrt(n) * std

        max_abs_idx
      end

      def highlight_focal_series(ax, target:, color:, mute_color:, mute_alpha:, mute_others:)
        matched = 0
        resolved_hi = Color.resolve(color)
        resolved_mute = Color.resolve(mute_color)

        ax.series.each_with_index do |s, idx|
          is_match = target.is_a?(Integer) ? (idx == target) : (s.label.to_s.casecmp?(target.to_s))
          if is_match
            s.color = resolved_hi if s.respond_to?(:color=)
            s.alpha = 1.0
            s.zorder = 10
            matched += 1
          elsif mute_others
            s.color = resolved_mute if s.respond_to?(:color=)
            s.alpha = mute_alpha
            s.zorder = 2
          end
        end
        matched
      end

      def remove_matching_series(ax, label, index)
        before = ax.series.length
        if index
          ax.series.delete_at(index.to_i)
        elsif label
          ax.series.reject! { |s| s.label.to_s.casecmp?(label.to_s) }
        end
        before - ax.series.length
      end

      def fmt_short(v)
        av = v.to_f.abs
        if av >= 1_000_000
          format("%.2fM", v / 1_000_000.0)
        elsif av >= 10_000
          format("%.1fk", v / 1_000.0)
        else
          v.to_f.round(2).to_s.sub(/\.0\z/, "")
        end
      end
    end
  end
end
