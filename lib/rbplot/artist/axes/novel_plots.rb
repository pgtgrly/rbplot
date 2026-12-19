# frozen_string_literal: true

require "date"

module Rbplot
  module Artist
    # Bars that show how sure we are: solid up to the lower bound of the interval, then fading
    # out across the interval, with a tick at the estimate. A bar with a wide interval looks
    # tentative; a bar backed by lots of data looks solid.
    class EvidenceBarSeries < Base
      SLICES = 32

      attr_reader :positions, :values, :lower, :upper, :color, :width, :orientation

      def initialize(positions, values, lower:, upper:, color:, width: 0.66, orientation: :vertical,
                     alpha: 0.95, label: nil, zorder: 2)
        super(zorder: zorder, alpha: alpha, label: label)
        @positions = positions.map(&:to_f)
        @values = values.map(&:to_f)
        @lower = lower.map(&:to_f)
        @upper = upper.map(&:to_f)
        @color = Color.resolve(color)
        @width = width.to_f
        @orientation = orientation.to_sym
      end

      def data_bounds
        return nil if @positions.empty?

        half = @width / 2.0
        lo, hi = Data.finite_minmax(@upper + @lower + @values + [0.0])
        return nil unless lo

        if @orientation == :horizontal
          { xmin: lo, xmax: hi, ymin: @positions.min - half, ymax: @positions.max + half }
        else
          { xmin: @positions.min - half, xmax: @positions.max + half, ymin: lo, ymax: hi }
        end
      end

      def legend_entries
        return [] if @label.nil? || @label.to_s.empty?

        [{ label: @label.to_s, kind: :patch, color: @color }]
      end

      def draw(renderer, transform)
        return unless @visible

        half = @width / 2.0
        @positions.each_with_index do |pos, i|
          v = @values[i]
          lo = [@lower[i], v].min
          hi = [@upper[i], v].max
          next unless [pos, v, lo, hi].all?(&:finite?)

          solid_to = v.negative? ? [hi, 0.0].min : [lo, 0.0].max
          rect(renderer, transform, pos, half, 0.0, solid_to, @alpha)
          # The interval fades from the solid part outwards.
          far = v.negative? ? lo : hi
          # Overlapping layers from the solid edge outwards: opacity falls smoothly with no seams.
          layer_alpha = 1.0 - (1.0 - 0.8 * @alpha)**(1.0 / SLICES)
          SLICES.times do |k|
            b = solid_to + (far - solid_to) * (k + 1) / SLICES.to_f
            rect(renderer, transform, pos, half, solid_to, b, layer_alpha)
          end
          if @orientation == :horizontal
            x, y1 = transform.data_to_px(v, pos - half)
            _, y2 = transform.data_to_px(v, pos + half)
            renderer.draw_line(x, y1, x, y2, stroke: transform.theme.text_color, stroke_width: 2.0)
          else
            x1, y = transform.data_to_px(pos - half, v)
            x2, = transform.data_to_px(pos + half, v)
            renderer.draw_line(x1, y, x2, y, stroke: transform.theme.text_color, stroke_width: 2.0)
          end
        end
      end

      private

      def rect(renderer, transform, pos, half, from, to, alpha)
        return if (to - from).abs < 1e-12

        if @orientation == :horizontal
          x1, y1 = transform.data_to_px([from, to].min, pos + half)
          x2, y2 = transform.data_to_px([from, to].max, pos - half)
        else
          x1, y1 = transform.data_to_px(pos - half, [from, to].max)
          x2, y2 = transform.data_to_px(pos + half, [from, to].min)
        end
        renderer.draw_rect([x1, x2].min, [y1, y2].min, (x2 - x1).abs, (y2 - y1).abs, fill: @color, alpha: alpha.clamp(0.0, 1.0))
      end
    end
  end

  class Axes
    # Chart forms rbplot introduced. Each is built from ordinary marks, exports to Chart Spec
    # and renders in every backend.
    module NovelPlots
      # Revision chart: how a published series changed between releases (GDP estimates,
      # restated revenue, backfilled metrics). `vintages` maps a release (date or label) to
      # that release's values, either an Array aligned with `x` or a Hash x => value.
      # Older releases fade; the latest is solid; the gap between the first and the latest
      # release is shaded and labelled with the total revision.
      def vintage(x_vals, vintages, color: :default, label: nil, shade: true)
        xs = Data.to_array(x_vals)
        raise InvalidDataError, "vintage needs a Hash of release => values" unless vintages.is_a?(Hash) && vintages.length >= 2

        releases = vintages.keys.sort_by { |k| k.is_a?(String) ? (Date.parse(k) rescue k) : k }
        rows = releases.map do |r|
          vals = vintages[r]
          vals.is_a?(Hash) ? xs.map { |x| vals.fetch(x) { vals[x.to_s] } } : Data.to_array(vals)
        end
        rows.each { |r| raise InvalidDataError, "each release needs #{xs.length} values" unless r.length == xs.length }
        resolved = (color == :default || color.nil?) ? next_color : color
        first = rows.first.map { |v| v&.to_f }
        last = rows.last.map { |v| v&.to_f }

        if shade
          both = xs.each_index.select { |i| first[i] && last[i] }
          fill_between(both.map { |i| xs[i] }, both.map { |i| first[i] }, both.map { |i| last[i] },
                       color: resolved, alpha: 0.12, linewidth: 0, gradient: false)
        end
        rows[0...-1].each_with_index do |r, i|
          fade = 0.18 + 0.4 * i / [rows.length - 2, 1].max
          plot(xs, r.map { |v| v&.to_f }, color: resolved, alpha: fade, linewidth: 1.1,
                                           linestyle: i.zero? ? :dashed : :solid,
                                           label: i.zero? ? "First release (#{short(releases.first)})" : nil)
        end
        plot(xs, last, color: resolved, linewidth: 2.4, label: label || "Latest (#{short(releases.last)})")

        both = xs.each_index.select { |i| first[i] && last[i] }
        if both.any?
          f = both.sum { |i| first[i] }
          l = both.sum { |i| last[i] }
          pct = f.zero? ? 0.0 : (l - f) / f.abs * 100
          @subtitle ||= "Revised #{pct >= 0 ? "up" : "down"} #{pct.abs.round(1)}% in total across #{rows.length} releases"
        end
        { releases: releases, revision_pct: pct }
      end

      # Before/after chart: the earlier values as ghost outlines, the new ones solid, and the
      # biggest changes labelled. `kind: :bar` (categories) or `:line` (ordered x).
      def delta(x_vals, before, after, kind: :auto, color: :default, label: nil, top: 3, before_label: "Before", after_label: "After")
        xs = Data.to_array(x_vals)
        clean = ->(v) { v.nil? || (v.is_a?(Float) && !v.finite?) ? nil : v.to_f }
        b = Data.to_array(before).map(&clean)
        a = Data.to_array(after).map(&clean)
        raise InvalidDataError, "delta needs before and after of the same length as x" unless b.length == xs.length && a.length == xs.length

        kind = xs.all? { |v| v.is_a?(String) || v.is_a?(Symbol) } ? :bar : :line if kind == :auto
        resolved = (color == :default || color.nil?) ? next_color : color
        changes = xs.each_index.select { |i| a[i] && b[i] }.map { |i| [i, a[i] - b[i]] }.sort_by { |_, d| -d.abs }.first(top.to_i)
        if kind.to_sym == :bar
          bar(xs.map(&:to_s), b, color: "none", edgecolor: theme.text_color, alpha: 0.55, label: before_label, zorder: 3)
          bar(xs.map(&:to_s), a, color: resolved, alpha: 0.85, width: 0.5, label: label || after_label, zorder: 2)
          lift = 0.07 * (a + b).compact.max.to_f
          changes.each do |i, d|
            text(i, [a[i], b[i]].max + lift, signed(d, b[i]), ha: :center, size: 10.5, weight: 600,
                                                              color: d.negative? ? "#be123c" : "#0f766e")
          end
        else
          plot(xs, b, color: theme.text_color, alpha: 0.45, linewidth: 1.3, linestyle: :dashed, label: before_label)
          plot(xs, a, color: resolved, linewidth: 2.2, label: label || after_label)
          changes.each do |i, d|
            annotate(signed(d, b[i]), xy: [xs[i], a[i]], color: d.negative? ? "#be123c" : "#0f766e", size: 10.0)
          end
        end
        changes.map { |i, d| { x: xs[i], change: d } }
      end

      # Rank probability strips: for each item, the probability of finishing at each rank,
      # from samples or from (mean, sd). Shows when a league table's order is mostly noise.
      #   rank_probabilities({ "A" => [mean, sd], ... }) or ({ "A" => [samples...], ... })
      def rank_probabilities(items, draws: 4000, seed: 42, higher_is_better: true, cmap: :blues, annotate: true)
        raise InvalidDataError, "rank_probabilities needs a Hash of item => [mean, sd] or samples" unless items.is_a?(Hash) && items.length >= 2

        names = items.keys.map(&:to_s)
        rng = Random.new(seed)
        samplers = items.values.map do |v|
          vals = Data.to_array(v).map(&:to_f)
          if vals.length == 2
            mean, sd = vals
            -> { mean + sd * gaussian(rng) }
          else
            -> { vals[rng.rand(vals.length)] }
          end
        end
        n = names.length
        counts = Array.new(n) { Array.new(n, 0) }
        draws.to_i.clamp(100, 100_000).times do
          scores = samplers.map(&:call)
          order = (0...n).sort_by { |i| higher_is_better ? -scores[i] : scores[i] }
          order.each_with_index { |item, rank| counts[item][rank] += 1 }
        end
        total = counts.first.sum.to_f
        probs = counts.map { |row| row.map { |c| c / total } }
        expected = probs.map { |row| row.each_with_index.sum { |p, r| p * (r + 1) } }
        sorted = (0...n).sort_by { |i| expected[i] }
        matrix = sorted.map { |i| probs[i].map { |p| (p * 100).round(1) } }
        heatmap(matrix, cmap: cmap, vmin: 0, vmax: 100, xticklabels: (1..n).map { |r| "##{r}" },
                        yticklabels: sorted.map { |i| names[i] }, annotate: annotate, fmt: "%.0f",
                        colorbar_label: "Probability of rank (%)")
        @xlabel ||= "Rank"
        sorted.map { |i| { item: names[i], expected_rank: expected[i].round(2), p_top: probs[i][0].round(3) } }
      end

      # Evidence bars: the estimate with its uncertainty drawn into the bar itself.
      # Give `lower:`/`upper:` bounds, or `error:` (half-width), or `n:` with `sd:` for a
      # 95% interval of a mean.
      def evidence_bar(categories, values, lower: nil, upper: nil, error: nil, n: nil, sd: nil,
                       color: :default, horizontal: false, label: nil, width: 0.66)
        cats = Data.to_array(categories).map(&:to_s)
        vals = Data.to_array(values).map(&:to_f)
        if lower.nil? || upper.nil?
          half = if error then Data.to_array(error).map(&:to_f)
                 elsif n && sd
                   ns = Data.to_array(n).map(&:to_f)
                   sds = Data.to_array(sd).map(&:to_f)
                   ns.each_index.map { |i| 1.96 * sds[i] / Math.sqrt([ns[i], 1.0].max) }
                 else raise InvalidDataError, "evidence_bar needs lower:/upper:, error:, or n: with sd:"
                 end
          lower = vals.each_index.map { |i| vals[i] - half[i] }
          upper = vals.each_index.map { |i| vals[i] + half[i] }
        end
        pos = (0...cats.length).map(&:to_f)
        artist = Artist::EvidenceBarSeries.new(pos, vals, lower: Data.to_array(lower), upper: Data.to_array(upper),
                                                          color: (color == :default || color.nil?) ? next_color : color,
                                                          width: width, orientation: horizontal ? :horizontal : :vertical, label: label)
        if horizontal
          @custom_yticks = pos
          @custom_yticklabels = cats
        else
          @custom_xticks = pos
          @custom_xticklabels = cats
        end
        @series << artist
        @caption ||= "Solid to the lower bound of the 95% interval, fading to the upper bound; the line marks the estimate."
        artist
      end

      # Driver bridge: splits a change in revenue into volume, mix and price effects
      # (price-volume-mix) and draws it as a waterfall whose steps add up exactly.
      #   driver_bridge(before: { "A" => { units: 100, price: 9.5 }, ... }, after: { ... })
      def driver_bridge(before:, after:, labels: %w[Before After], detail: false, value_fmt: nil)
        seg = (before.keys | after.keys)
        get = ->(h, k, f) { (h[k] || h[k.to_s] || {}).then { |r| (r[f] || r[f.to_s]).to_f } }
        u0 = seg.sum { |s| get.(before, s, :units) }
        u1 = seg.sum { |s| get.(after, s, :units) }
        r0 = seg.sum { |s| get.(before, s, :units) * get.(before, s, :price) }
        r1 = seg.sum { |s| get.(after, s, :units) * get.(after, s, :price) }
        p0_avg = u0.zero? ? 0.0 : r0 / u0
        # New segments have no old price; value them at the old average so mix captures them.
        p0 = ->(s) { get.(before, s, :units).positive? ? get.(before, s, :price) : p0_avg }
        volume = (u1 - u0) * p0_avg
        mix = seg.sum { |s| get.(after, s, :units) * p0.(s) } - u1 * p0_avg
        price_by = seg.to_h { |s| [s, get.(after, s, :units) * (get.(after, s, :price) - p0.(s))] }
        steps = { labels[0] => r0, "Volume" => volume, "Mix" => mix }
        if detail
          price_by.each { |s, v| steps["Price: #{s}"] = v }
        else
          steps["Price"] = price_by.values.sum
        end
        waterfall(steps, total: true, total_label: labels[1], value_fmt: value_fmt)
        residual = r0 + steps.values.drop(1).sum - r1
        raise Rbplot::Error, "driver bridge does not add up (residual #{residual})" if residual.abs > 1e-6 * [r1.abs, 1.0].max

        { before: r0, after: r1, volume: volume, mix: mix, price: price_by.values.sum, price_by_segment: price_by }
      end

      # Bars with a magnifier: when a few large bars dwarf the rest, an inset redraws the
      # small ones on their own scale, so they stay readable without breaking the main axis.
      def lens_bar(categories, values, color: :default, ratio: 12.0, label: nil)
        cats = Data.to_array(categories).map(&:to_s)
        vals = Data.to_array(values).map(&:to_f)
        resolved = (color == :default || color.nil?) ? next_color : color
        bar(cats, vals, color: resolved, label: label)
        big = vals.max.to_f
        small = vals.each_index.select { |i| vals[i].positive? && vals[i] * ratio < big }
        return { lens: [] } if small.length < 2

        zoom = (big / vals.values_at(*small).max).floor
        inset_axes([0.42, 0.08, 0.54, 0.46]) do |inset|
          inset.instance_variable_set(:@generated_by, :lens_bar)
          inset.bar(small.map { |i| cats[i] }, small.map { |i| vals[i] }, color: resolved, show_values: true)
          inset.title = "Small values, ×#{zoom} scale"
        end
        { lens: small.map { |i| cats[i] }, zoom: zoom }
      end

      # Agent trace: what an AI agent did over time. One lane per step kind (model, tool,
      # retrieval...), a bar per call from start to end, red for failures, and token use as
      # the marker size at each call's end.
      #   agent_trace([{ name: "search", kind: "tool", start: 0.0, end: 1.2, tokens: 340, status: "ok" }, ...])
      def agent_trace(events, ok_color: nil, error_color: "#be123c")
        evs = Data.to_array(events).map { |e| e.transform_keys(&:to_sym) }
        raise InvalidDataError, "agent_trace needs events with start and end (or duration)" if evs.empty?

        evs.each { |e| e[:end] ||= e[:start].to_f + e[:duration].to_f }
        lanes = evs.map { |e| (e[:kind] || "step").to_s }.uniq
        base = ok_color || theme.color_at(0)
        lanes.each_with_index do |lane, li|
          mine = evs.select { |e| (e[:kind] || "step").to_s == lane }
          ok, bad = mine.partition { |e| e[:status].to_s != "error" }
          broken_barh(ok.map { |e| [e[:start].to_f, e[:end].to_f - e[:start].to_f] }, [li - 0.32, 0.64],
                      color: base, bar_labels: ok.map { |e| e[:name].to_s }) unless ok.empty?
          broken_barh(bad.map { |e| [e[:start].to_f, e[:end].to_f - e[:start].to_f] }, [li - 0.32, 0.64],
                      color: error_color, bar_labels: bad.map { |e| "#{e[:name]} ✕" }) unless bad.empty?
        end
        with_tokens = evs.select { |e| e[:tokens].to_f.positive? }
        unless with_tokens.empty?
          biggest = with_tokens.map { |e| e[:tokens].to_f }.max
          scatter(with_tokens.map { |e| e[:end].to_f }, with_tokens.map { |e| lanes.index((e[:kind] || "step").to_s) + 0.42 },
                  s: with_tokens.map { |e| 4.0 + 10.0 * Math.sqrt(e[:tokens].to_f / biggest) },
                  color: theme.text_color, alpha: 0.6, label: "Tokens (area)")
        end
        @custom_yticks = (0...lanes.length).map(&:to_f)
        @custom_yticklabels = lanes
        @xlabel ||= "Seconds"
        total = evs.map { |e| e[:end].to_f }.max - evs.map { |e| e[:start].to_f }.min
        @subtitle ||= "#{evs.length} steps in #{total.round(1)} s, #{evs.count { |e| e[:status].to_s == "error" }} failed, " \
                      "#{evs.sum { |e| e[:tokens].to_i }.to_s.reverse.scan(/\d{1,3}/).join(",").reverse} tokens"
        { lanes: lanes, seconds: total }
      end

      private

      def short(release)
        case release
        when ::Date, ::Time then release.strftime("%b %-d, %Y")
        when /\A\d{4}-\d{2}-\d{2}\z/ then ::Date.parse(release).strftime("%b %-d, %Y")
        else release.to_s
        end
      end

      def signed(d, base)
        pct = base && !base.zero? ? " (#{d.positive? ? "+" : ""}#{(d / base.abs * 100).round}%)" : ""
        "#{d.positive? ? "+" : ""}#{Ticker.format_number(d, style: :auto)}#{pct}"
      end

      def gaussian(rng)
        u1 = rng.rand
        u2 = rng.rand
        Math.sqrt(-2.0 * Math.log([u1, 1e-300].max)) * Math.cos(2 * Math::PI * u2)
      end
    end
  end
end
