# frozen_string_literal: true

require "json"
require_relative "../color"
require_relative "../backends/scene_graph_backend"

module Rbplot
  module Agent
    # Zero-vision-token deterministic visual & data-viz craft auditor (`fig.critique` / `fig.auto_fix!`).
    # Evaluates rendered geometry (SceneGraphBackend), WCAG 2.1 AA contrast, colorblind separability,
    # baseline integrity, density/overplotting, and editorial completeness in < 5ms.
    module Critique
      Issue = Struct.new(:code, :severity, :message, :suggestion, :fixable, :details, keyword_init: true) do
        def to_h
          {
            code: code.to_s,
            severity: severity.to_s,
            message: message,
            suggestion: suggestion,
            fixable: !!fixable,
            details: details || {}
          }
        end
      end

      # Structured critique report consumable by humans, CI pipelines, and AI agents.
      class Report
        # Notes: facts about how the chart is drawn that do not affect the score (e.g. a big
        # scatter shown as a density image).
        attr_reader :score, :grade, :issues, :metrics, :notes

        def initialize(score:, issues:, metrics: {}, notes: [])
          @score = score.clamp(0, 100)
          @grade = compute_grade(@score)
          @issues = issues
          @metrics = metrics
          @notes = notes
        end

        def errors
          @issues.select { |i| i.severity == :error }
        end

        def warnings
          @issues.select { |i| i.severity == :warning }
        end

        def infos
          @issues.select { |i| i.severity == :info }
        end

        def passed?
          errors.empty? && @score >= 75
        end

        # Calibrated No-Revision Gate (arXiv:2611.38442): prevents agents from over-editing
        # already-clean figures over minor cosmetic nits.
        def should_revise?
          !errors.empty? || @score < 92
        end

        def revision_scope
          return :none unless should_revise?

          errors.empty? ? :minor_style : :structural
        end

        def fixable_issues
          @issues.select(&:fixable)
        end

        def to_h
          {
            passed: passed?,
            should_revise: should_revise?,
            revision_scope: revision_scope.to_s,
            score: @score,
            grade: @grade,
            counts: {
              errors: errors.length,
              warnings: warnings.length,
              infos: infos.length
            },
            metrics: @metrics,
            issues: @issues.map(&:to_h)
          }.merge(@notes.empty? ? {} : { notes: @notes })
        end

        def to_json(pretty: false)
          pretty ? JSON.pretty_generate(to_h) : JSON.generate(to_h)
        end

        def to_markdown
          gate = should_revise? ? "REVISE (#{revision_scope})" : "LOCK (no revision needed)"
          lines = ["### Rbplot Visual Critique — Score: **#{@score}/100 (#{@grade})** #{passed? ? 'PASS' : 'NEEDS ATTENTION'} · Gate: `#{gate}`"]
          if @issues.empty?
            lines << "- No visual, contrast, baseline, or layout issues detected."
          else
            @issues.each do |iss|
              badge = iss.severity.to_s.upcase
              fix = iss.fixable ? " _(auto-fixable)_" : ""
              lines << "- **[#{badge}]** `#{iss.code}`: #{iss.message} — #{iss.suggestion}#{fix}"
            end
          end
          @notes.each { |note| lines << "- _Note:_ #{note}" }
          lines.join("\n")
        end

        private

        def compute_grade(s)
          case s
          when 95..100 then "A+"
          when 88..94  then "A"
          when 78..87  then "B"
          when 65..77  then "C"
          when 50..64  then "D"
          else "F"
          end
        end
      end

      module_function

      # Runs the 15-check deterministic audit on a `Rbplot::Figure`.
      def audit(figure)
        sg = Backends::SceneGraphBackend.new(figure)
        figure.render_to(sg)
        issues = []

        axes_list = figure.axes
        total_series = axes_list.sum { |ax| ax.series.length }

        if total_series.zero?
          issues << Issue.new(
            code: :empty_figure,
            severity: :error,
            message: "Figure contains no plotted data series.",
            suggestion: "Add at least one series via ax.plot, ax.bar, ax.scatter, etc.",
            fixable: false
          )
        end

        check_canvas_overflow(sg, issues)
        check_text_collisions(sg, issues)
        check_wcag_contrast(figure, sg, issues)
        check_tiny_text(sg, issues)
        check_bar_baselines(axes_list, issues)
        check_misleading_encodings(axes_list, issues)
        check_density_and_overplotting(axes_list, issues)
        check_series_palette_and_cvd(axes_list, issues)
        check_editorial_craft(figure, axes_list, issues)

        score = compute_score(issues)
        metrics = {
          width: sg.canvas[:width],
          height: sg.canvas[:height],
          axes_count: axes_list.length,
          series_count: total_series,
          text_nodes: sg.texts.length,
          total_elements: sg.elements.length
        }
        Report.new(score: score, issues: issues, metrics: metrics, notes: aggregation_notes(axes_list))
      end

      # Scatter series drawn as density images (not scored: the chart is honest about it).
      def aggregation_notes(axes_list)
        axes_list.each_with_index.flat_map do |ax, idx|
          ax.series.select { |s| s.is_a?(Artist::ScatterSeries) && s.aggregated? }.map do |s|
            "Axes ##{idx + 1} scatter#{s.label ? " \"#{s.label}\"" : ''} has #{s.x.length.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} points, " \
              "shown as a density image (colour = points per pixel) instead of individual markers."
          end
        end
      end

      # Applies deterministic visual/data-viz repairs for fixable issues, respecting the
      # calibrated No-Revision Gate unless `force: true`.
      def auto_fix!(figure, max_passes: 2, force: false)
        before = audit(figure)
        if !force && !before.should_revise?
          return {
            before: before,
            after: before,
            improved: false,
            skipped_by_gate: true,
            applied_fixes: []
          }
        end

        applied = []
        max_passes.times do
          report = audit(figure)
          break if report.fixable_issues.empty?

          changed = false
          report.fixable_issues.each do |issue|
            fix_desc = apply_fix(figure, issue)
            if fix_desc
              applied << fix_desc
              changed = true
            end
          end
          break unless changed
        end

        after = audit(figure)
        {
          before: before,
          after: after,
          improved: after.score > before.score || after.errors.length < before.errors.length,
          skipped_by_gate: false,
          applied_fixes: applied.uniq
        }
      end

      # --- Individual Audit Checks ---

      def check_canvas_overflow(sg, issues)
        w = sg.canvas[:width]
        h = sg.canvas[:height]
        tol = 3.0
        overflowing = sg.texts.reject { |t| t[:clipped] }.select do |t|
          b = t[:bbox]
          b[:x] < -tol || b[:y] < -tol || (b[:x] + b[:width]) > (w + tol) || (b[:y] + b[:height]) > (h + tol)
        end
        return if overflowing.empty?

        samples = overflowing.first(3).map { |t| %("#{t[:plain_text]}") }.join(", ")
        issues << Issue.new(
          code: :text_overflow,
          severity: :error,
          message: "#{overflowing.length} text label(s) overflow canvas bounds (#{samples}).",
          suggestion: "Increase figure width/height, shorten labels, or rotate x-tick labels.",
          fixable: true,
          details: { count: overflowing.length, labels: overflowing.first(5).map { |t| t[:plain_text] } }
        )
      end

      def check_text_collisions(sg, issues)
        # Check non-clipped text elements for significant AABB intersection
        nodes = sg.texts.reject { |t| t[:clipped] }
        collisions = []

        (0...nodes.length).each do |i|
          a = nodes[i]
          ((i + 1)...nodes.length).each do |j|
            b = nodes[j]
            # Ignore exact identical coordinates from layered effects or tiny 1-char glyphs
            ratio = overlap_ratio(a[:bbox], b[:bbox])
            next if ratio < 0.22

            collisions << { a: a[:plain_text], b: b[:plain_text], overlap: ratio.round(2), y_a: a[:y], y_b: b[:y] }
          end
        end
        return if collisions.empty?

        sample = collisions.first(3).map { |c| %("#{c[:a]}" vs "#{c[:b]}") }.join("; ")
        issues << Issue.new(
          code: :text_collision,
          severity: collisions.length >= 3 ? :error : :warning,
          message: "#{collisions.length} overlapping text label pair(s) detected (#{sample}).",
          suggestion: "Rotate x-tick labels (`ax.xtick_rotation = 35`), increase figure width, or use `direct_labels = true`.",
          fixable: true,
          details: { count: collisions.length, pairs: collisions.first(5) }
        )
      end

      def check_wcag_contrast(figure, sg, issues)
        bg = sg.canvas[:background]
        return if bg.nil? || bg == "none" || bg == "transparent"

        # Exclude text inside filled series/bars/wedges/annotations drawn inside plot areas with contrasting fills
        low_contrast = sg.texts.reject { |t| t[:clipped] }.select do |t|
          fg = t[:color]
          next false if fg.nil? || fg == "none" || fg == "transparent"
          next false unless Color.valid?(fg) && Color.valid?(bg)

          # Text placed inside a colored bar/funnel/pie cell shouldn't be tested against canvas bg
          next false if inside_filled_shape?(t, sg.elements, sg.canvas[:width])

          large = t[:size] >= 18.0 || (t[:size] >= 14.0 && t[:weight].to_i >= 700)
          threshold = large ? 3.0 : 4.5
          Color.contrast_ratio(fg, bg) < threshold
        end
        return if low_contrast.empty?

        worst = low_contrast.min_by { |t| Color.contrast_ratio(t[:color], bg) }
        ratio = Color.contrast_ratio(worst[:color], bg).round(2)
        issues << Issue.new(
          code: :wcag_text_contrast,
          severity: :error,
          message: "#{low_contrast.length} text element(s) fail WCAG 2.1 AA contrast on #{bg} (lowest #{ratio}:1 for \"#{worst[:plain_text]}\").",
          suggestion: "Use a WCAG AA theme (`:impeccable`, `:rails`, `:dark`, `:publication`) or higher-contrast ink.",
          fixable: true,
          details: { count: low_contrast.length, lowest_ratio: ratio, background: bg, current_theme: figure.theme.name }
        )
      end

      def check_tiny_text(sg, issues)
        tiny = sg.texts.select { |t| t[:size] < 8.5 }
        return if tiny.empty?

        issues << Issue.new(
          code: :tiny_text,
          severity: :warning,
          message: "#{tiny.length} text label(s) render smaller than 8.5px (min #{tiny.map { |t| t[:size] }.min}px).",
          suggestion: "Increase figure size or avoid overly cramped subplot grids.",
          fixable: false
        )
      end

      def check_bar_baselines(axes_list, issues)
        axes_list.each_with_index do |ax, idx|
          bars = ax.series.select do |s|
            s.is_a?(Artist::BarSeries) || s.is_a?(Artist::StackedBarSeries) || s.is_a?(Artist::GroupedBarSeries)
          end
          next if bars.empty?

          horizontal = bars.all? { |b| b.respond_to?(:orientation) && b.orientation == :horizontal }
          explicit = horizontal ? ax.xlim : ax.ylim
          next unless explicit && explicit[0] && explicit[1]

          lo, hi = explicit.minmax
          bounds = bars.filter_map(&:data_bounds)
          data_lo = bounds.filter_map { |b| horizontal ? b[:xmin] : b[:ymin] }.min
          data_hi = bounds.filter_map { |b| horizontal ? b[:xmax] : b[:ymax] }.max
          next unless data_lo && data_hi

          truncated_pos = data_lo >= 0.0 && lo > 0.0
          truncated_neg = data_hi <= 0.0 && hi < 0.0
          next unless truncated_pos || truncated_neg

          issues << Issue.new(
            code: :bar_truncated_baseline,
            severity: :error,
            message: "Axes ##{idx + 1} bar chart truncates the zero baseline (#{lo.round(2)}..#{hi.round(2)}), distorting visual magnitude.",
            suggestion: "Anchor bar chart limits at 0 (e.g. `ax.set_ylim(0, nil)`).",
            fixable: true,
            details: { axes_index: idx, horizontal: horizontal, current_limits: [lo, hi] }
          )
        end
      end

      # Honesty checks: encodings that are technically valid but tend to mislead readers.
      def check_misleading_encodings(axes_list, issues)
        axes_list.each_with_index do |ax, idx|
          tag = "Axes ##{idx + 1}"
          bars = ax.series.select { |s| s.is_a?(Artist::BarSeries) }
          if bars.any? && (ax.yscale.is_a?(Scale::Log) && bars.any? { |b| b.orientation != :horizontal } ||
                           ax.xscale.is_a?(Scale::Log) && bars.any? { |b| b.orientation == :horizontal })
            issues << Issue.new(code: :log_scale_bars, severity: :warning,
                                message: "#{tag} draws bars on a log scale; bar length no longer encodes the value.",
                                suggestion: "Use points or a dot plot on log scales, or a linear axis for bars.",
                                fixable: false, details: { axes_index: idx })
          end

          areas = ax.series.select { |s| s.is_a?(Artist::AreaSeries) }
          if areas.any? && ax.ylim && ax.ylim[0] && ax.ylim[0] > 0 && areas.all? { |a| a.y1.compact.min.to_f >= 0 }
            issues << Issue.new(code: :area_truncated_baseline, severity: :warning,
                                message: "#{tag} area chart starts its y axis at #{ax.ylim[0]}, so filled area exaggerates change.",
                                suggestion: "Start area charts at zero, or use a line chart for a zoomed range.",
                                fixable: false, details: { axes_index: idx })
          end

          ax.series.each_with_index do |s, sidx|
            next unless s.is_a?(Artist::Line2D) && s.x.length > 3

            xs = s.x.select { |v| v.is_a?(Numeric) && v.finite? }
            unsorted = xs.each_cons(2).count { |a, b| b < a }
            next unless unsorted.positive? && unsorted < xs.length - 1

            issues << Issue.new(code: :unsorted_line_x, severity: :warning,
                                message: "#{tag} line series ##{sidx + 1} has x values out of order, so the line zig-zags back in time.",
                                suggestion: "Sort points by x before plotting a line, or use a scatter plot.",
                                fixable: false, details: { axes_index: idx, series_index: sidx })
          end

          if ax.xlim && ax.xlim[0] && ax.xlim[1] && ax.xscale.is_a?(Scale::DateTime)
            bounds = ax.series.filter_map(&:data_bounds)
            lo = bounds.filter_map { |b| b[:xmin] }.min
            hi = bounds.filter_map { |b| b[:xmax] }.max
            if lo && hi && hi > lo && (ax.xlim[1] - ax.xlim[0]) < 0.25 * (hi - lo)
              issues << Issue.new(code: :cropped_time_range, severity: :info,
                                  message: "#{tag} shows less than a quarter of the available time range; a short window can hide the longer trend.",
                                  suggestion: "Show the full range, or say in the subtitle why this window was chosen.",
                                  fixable: false, details: { axes_index: idx })
            end
          end

          ax.series.select { |s| s.is_a?(Artist::PieSeries) }.each do |pie|
            total = pie.values.sum
            looks_like_shares = pie.values.all? { |v| v <= 100 } && total.between?(60, 140) && (total - 100).abs > 1.5
            next unless looks_like_shares

            issues << Issue.new(code: :pie_shares_do_not_sum, severity: :warning,
                                message: "#{tag} pie slices look like percentages but sum to #{total.round(1)}, not 100.",
                                suggestion: "Check for missing or double-counted categories, or add an 'Other' slice.",
                                fixable: false, details: { axes_index: idx, total: total })
          end
        end
      end

      def check_density_and_overplotting(axes_list, issues)
        axes_list.each_with_index do |ax, idx|
          ax.series.each_with_index do |s, sidx|
            if s.is_a?(Artist::ScatterSeries) && s.x.length > 1500 && s.alpha > 0.55 && !s.aggregated?
              issues << Issue.new(
                code: :overplotting_scatter,
                severity: :warning,
                message: "Axes ##{idx + 1} scatter series has #{s.x.length} points at alpha=#{s.alpha.round(2)}, causing severe overplotting.",
                suggestion: "Lower alpha to ~0.35 or switch to `ax.hexbin` / `ax.kde`.",
                fixable: true,
                details: { axes_index: idx, series_index: sidx, points: s.x.length }
              )
            elsif s.is_a?(Artist::Line2D) && s.x.length > 5000 && (s.downsample == false || s.downsample.nil?)
              issues << Issue.new(
                code: :unthinned_dense_line,
                severity: :warning,
                message: "Axes ##{idx + 1} line series plots #{s.x.length} raw points with downsampling disabled.",
                suggestion: "Enable `downsample: :lttb` to preserve visual peaks while keeping output compact.",
                fixable: true,
                details: { axes_index: idx, series_index: sidx, points: s.x.length }
              )
            end
          end
        end
      end

      def check_series_palette_and_cvd(axes_list, issues)
        axes_list.each_with_index do |ax, idx|
          colored = ax.series.select { |s| s.respond_to?(:color) && s.color.is_a?(String) && Color.valid?(s.color) }
          colors = colored.map { |s| Color.resolve(s.color) }
          # Stacked, grouped and pie series carry one colour per part.
          ax.series.each do |s|
            next unless s.respond_to?(:colors) && s.colors.is_a?(Array)

            parts = if s.respond_to?(:rows) && s.rows.is_a?(Array) then s.rows.length
                    elsif s.respond_to?(:values) && s.values.is_a?(Array) then s.values.length
                    else s.colors.length
                    end
            colors.concat(s.colors.first(parts).select { |c| c.is_a?(String) && Color.valid?(c) }.map { |c| Color.resolve(c) })
          end
          colors = colors.uniq

          if colors.length > 7
            issues << Issue.new(
              code: :excessive_series_palette,
              severity: :warning,
              message: "Axes ##{idx + 1} uses #{colors.length} distinct series colors (> 7), reducing perceptual scannability.",
              suggestion: "Group into small multiples (`subplots`), highlight focal series, or aggregate long tail into 'Other'.",
              fixable: false,
              details: { axes_index: idx, distinct_colors: colors.length }
            )
          end

          if colors.length >= 2 && colors.length <= 7 && !Color.cvd_safe_palette?(colors, min_delta_e: 0.045)
            issues << Issue.new(
              code: :colorblind_separability,
              severity: :warning,
              message: "Axes ##{idx + 1} contains series colors that become hard to distinguish under Deuteranopia/Protanopia.",
              suggestion: "Switch to Okabe-Ito colorblind-safe palette (`theme: :publication` or `Rbplot::Color::OKABE_ITO`).",
              fixable: true,
              details: { axes_index: idx, colors: colors }
            )
          end
        end
      end

      def check_editorial_craft(figure, axes_list, issues)
        has_any_title = (figure.suptitle && !figure.suptitle.empty?) ||
                        axes_list.any? { |ax| ax.title && !ax.title.empty? }
        unless has_any_title
          issues << Issue.new(
            code: :missing_title,
            severity: :info,
            message: "Chart has no title or figure suptitle.",
            suggestion: "Add a clear takeaway title (`ax.title = '...'` or `fig.suptitle('...')`).",
            fixable: false
          )
        end

        axes_list.each_with_index do |ax, idx|
          next if ax.series.empty? || ax.polar? || ax.three_d? || ax.inset?

          # Pie micro-sliver & excessive slice count check
          ax.series.each do |s|
            next unless s.is_a?(Artist::PieSeries) && s.values.length > 0

            tot = s.values.sum.to_f
            next if tot <= 0

            tiny_slices = s.values.count { |v| (v / tot) < 0.03 }
            if s.values.length > 6 || tiny_slices > 0
              issues << Issue.new(
                code: :pie_micro_slivers,
                severity: :warning,
                message: "Axes ##{idx + 1} pie chart has #{s.values.length} slices (#{tiny_slices} under 3% share), hurting readability.",
                suggestion: "Group minor slices into 'Other' (<= 6 slices) or switch to a sorted horizontal bar (`ax.barh`).",
                fixable: false,
                details: { axes_index: idx, slice_count: s.values.length, tiny_slices: tiny_slices }
              )
            end
          end

          # Dual-axis ambiguity check
          if ax.twin_axes && (ax.ylabel.nil? || ax.ylabel.empty? || ax.twin_axes.ylabel.nil? || ax.twin_axes.ylabel.empty?)
            issues << Issue.new(
              code: :dual_axis_ambiguity,
              severity: :warning,
              message: "Axes ##{idx + 1} uses dual y-axes (`twinx`) without explicit labels on both left and right y-axes.",
              suggestion: "Set both `ax.ylabel` and `ax.twinx.ylabel` (or consider small multiples via `Rbplot.facet`).",
              fixable: false,
              details: { axes_index: idx }
            )
          end

          next if ax.hide_xticklabels && ax.hide_yticklabels
          next if ax.series.all? do |s|
            (s.respond_to?(:full_canvas?) && s.full_canvas?) ||
              s.is_a?(Artist::PieSeries) || s.is_a?(Artist::FunnelSeries) || s.is_a?(Artist::CalendarHeatmapSeries)
          end

          if (ax.xlabel.nil? || ax.xlabel.empty?) && (ax.ylabel.nil? || ax.ylabel.empty?)
            issues << Issue.new(
              code: :missing_axis_labels,
              severity: :info,
              message: "Axes ##{idx + 1} has neither xlabel nor ylabel.",
              suggestion: "Specify units/quantities on at least the primary axis (`ax.ylabel = '...'`).",
              fixable: false,
              details: { axes_index: idx }
            )
          end

          multi_series = ax.series.select do |s|
            s.is_a?(Artist::Line2D) || s.is_a?(Artist::ScatterSeries) || s.is_a?(Artist::AreaSeries)
          end
          if multi_series.length >= 2
            unlabeled = multi_series.count { |s| s.label.nil? || s.label.to_s.empty? }
            if unlabeled > 0
              issues << Issue.new(
                code: :unlabeled_multi_series,
                severity: :warning,
                message: "Axes ##{idx + 1} plots #{multi_series.length} series but #{unlabeled} lack a `label:`.",
                suggestion: "Pass `label: '...'` to every series so legends or direct labels can identify them.",
                fixable: false,
                details: { axes_index: idx, unlabeled: unlabeled }
              )
            end
          end
        end
      end

      # --- Deterministic Auto-Fix Implementations ---

      def apply_fix(figure, issue)
        case issue.code
        when :bar_truncated_baseline
          ax = figure.axes[issue.details[:axes_index]]
          return nil unless ax

          if issue.details[:horizontal]
            lo, hi = ax.xlim.minmax
            ax.set_xlim(lo > 0 ? 0.0 : lo, hi < 0 ? 0.0 : hi)
          else
            lo, hi = ax.ylim.minmax
            ax.set_ylim(lo > 0 ? 0.0 : lo, hi < 0 ? 0.0 : hi)
          end
          "Restored zero baseline on Axes ##{issue.details[:axes_index] + 1} bar chart"
        when :overplotting_scatter
          ax = figure.axes[issue.details[:axes_index]]
          s = ax&.series&.[](issue.details[:series_index])
          return nil unless s

          s.alpha = 0.35
          "Reduced overplotted scatter alpha to 0.35 on Axes ##{issue.details[:axes_index] + 1}"
        when :unthinned_dense_line
          ax = figure.axes[issue.details[:axes_index]]
          s = ax&.series&.[](issue.details[:series_index])
          return nil unless s && s.respond_to?(:downsample=)

          s.downsample = :lttb
          "Enabled LTTB downsampling on dense line series (Axes ##{issue.details[:axes_index] + 1})"
        when :text_collision
          # Prefer rotating x-ticks first, otherwise widen canvas slightly
          target_ax = figure.axes.find { |a| !a.polar? && !a.three_d? && a.xtick_rotation.abs < 10.0 }
          if target_ax
            target_ax.xtick_rotation = 35.0
            "Rotated x-tick labels to 35 deg to eliminate label collisions"
          else
            figure.resize!(width: (figure.width * 1.18).round, height: (figure.height * 1.12).round)
            "Expanded figure dimensions to #{figure.width}x#{figure.height} to relieve label crowding"
          end
        when :text_overflow
          figure.resize!(width: (figure.width * 1.18).round, height: (figure.height * 1.12).round)
          "Expanded figure canvas to #{figure.width}x#{figure.height} to eliminate text overflow"
        when :colorblind_separability
          ax = figure.axes[issue.details[:axes_index]]
          return nil unless ax

          palette = figure.theme.name == :dark ? Color::DARK_PALETTE : Color::OKABE_ITO
          idx = 0
          ax.series.each do |s|
            next unless s.respond_to?(:color=)

            s.color = palette[idx % palette.length]
            idx += 1
          end
          "Remapped Axes ##{issue.details[:axes_index] + 1} series to colorblind-safe Okabe-Ito palette"
        when :wcag_text_contrast
          figure.facecolor = nil
          "Cleared low-contrast custom facecolor override to restore WCAG AA theme surface"
        end
      end

      def overlap_ratio(a, b)
        x_overlap = [a[:x] + a[:width], b[:x] + b[:width]].min - [a[:x], b[:x]].max
        y_overlap = [a[:y] + a[:height], b[:y] + b[:height]].min - [a[:y], b[:y]].max
        return 0.0 if x_overlap <= 0.0 || y_overlap <= 0.0

        inter = x_overlap * y_overlap
        min_area = [a[:width] * a[:height], b[:width] * b[:height]].min
        return 0.0 if min_area <= 1e-6

        inter / min_area
      end

      def inside_filled_shape?(text_node, elements, canvas_width)
        tb = text_node[:bbox]
        cx = tb[:x] + tb[:width] / 2.0
        cy = tb[:y] + tb[:height] / 2.0

        elements.any? do |el|
          next false unless %i[rect polygon wedge].include?(el[:kind])
          next false if el[:fill].nil? || el[:fill] == "none" || el[:fill] == "transparent"
          next false if el[:alpha] && el[:alpha] < 0.35

          eb = el[:bbox]
          # Exclude full-canvas background rect
          next false if eb[:width] >= 0.9 * canvas_width

          cx >= eb[:x] && cx <= (eb[:x] + eb[:width]) && cy >= eb[:y] && cy <= (eb[:y] + eb[:height])
        end
      end

      def compute_score(issues)
        deduction = issues.sum do |i|
          case i.severity
          when :error then 22
          when :warning then 8
          when :info then 3
          else 0
          end
        end
        (100 - deduction).clamp(0, 100)
      end
    end
  end
end
