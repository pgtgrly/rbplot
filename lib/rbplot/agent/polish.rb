# frozen_string_literal: true

module Rbplot
  module Agent
    # Editorial polish pass: small, safe changes that make a default chart read better.
    # Returns a list of human-readable changes (empty when nothing needed doing).
    #
    #   changes = fig.polish!
    #   # => ["Axes #1: labelled 3 lines directly and removed the legend", ...]
    module Polish
      PERCENT_HINT = /\b(rate|ratio|share|percent|percentage|conversion|retention|churn|%)\b/i.freeze

      module_function

      def apply!(figure)
        changes = []
        figure.subplots_list.each_with_index do |ax, idx|
          next if ax.polar? || ax.three_d?

          tag = "Axes ##{idx + 1}"
          direct_label_lines(ax, tag, changes)
          drop_single_series_legend(ax, tag, changes)
          include_zero_for_bars(ax, tag, changes)
          rotate_crowded_categories(figure, ax, tag, changes)
          percent_axis(ax, tag, changes)
        end
        changes
      end

      def legend_configured?(ax)
        !ax.instance_variable_get(:@legend_config).nil?
      end

      # 2-5 labelled lines: label the line ends instead of making readers match colours.
      def direct_label_lines(ax, tag, changes)
        return if legend_configured?(ax) || ax.direct_labels

        lines = ax.series.select { |s| s.is_a?(Artist::Line2D) && s.label && !s.label.to_s.empty? }
        others = ax.series.reject { |s| s.is_a?(Artist::Line2D) || s.is_a?(Artist::ReferenceLine) || s.is_a?(Artist::ReferenceSpan) }
        return unless lines.length.between?(2, 5) && others.empty?

        ax.direct_labels = true
        ax.legend(false)
        changes << "#{tag}: labelled #{lines.length} lines directly and removed the legend"
      end

      # One labelled series needs no legend; its label becomes the y-axis label.
      def drop_single_series_legend(ax, tag, changes)
        return if legend_configured?(ax)

        labelled = ax.series.select { |s| s.respond_to?(:label) && s.label && !s.label.to_s.empty? }
        return unless labelled.length == 1 && ax.series.length == 1
        return if ax.series.first.respond_to?(:pie?) && ax.series.first.pie?

        ax.legend(false)
        ax.ylabel = labelled.first.label.to_s if ax.ylabel.nil? || ax.ylabel.empty?
        changes << "#{tag}: removed a one-entry legend"
      end

      # Bar length encodes value, so the value axis must include zero.
      def include_zero_for_bars(ax, tag, changes)
        bars = ax.series.select { |s| s.is_a?(Artist::BarSeries) }
        return if bars.empty?

        horizontal = bars.all? { |b| b.orientation == :horizontal }
        lim = horizontal ? ax.xlim : ax.ylim
        return unless lim && lim[0] && lim[1]
        return if lim[0] <= 0 && lim[1] >= 0

        fixed = lim[0].positive? ? [0.0, lim[1]] : [lim[0], 0.0]
        horizontal ? ax.set_xlim(*fixed) : ax.set_ylim(*fixed)
        changes << "#{tag}: extended the value axis to zero so bar lengths are honest"
      end

      # Vertical bars whose category labels would collide get angled labels.
      def rotate_crowded_categories(figure, ax, tag, changes)
        labels = ax.instance_variable_get(:@custom_xticklabels)
        return unless labels && labels.length > 1 && ax.xtick_rotation.abs < 1.0
        return unless ax.series.any? { |s| s.is_a?(Artist::BarSeries) && s.orientation != :horizontal }

        plot_w = figure.width * ax.subplot_spec.position[:width] * 0.82
        slot = plot_w / labels.length
        widest = TextMetrics.max_width(labels, size: ax.theme.tick_size)
        return unless widest > slot * 0.92

        ax.xtick_rotation = 35
        changes << "#{tag}: angled #{labels.length} crowded category labels"
      end

      # Values within 0..1 on an axis titled like a rate read better as percentages.
      def percent_axis(ax, tag, changes)
        return unless [nil, :auto].include?(ax.yformatter)

        text = [ax.title, ax.ylabel, *ax.series.map { |s| s.respond_to?(:label) ? s.label : nil }].compact.join(" ")
        return unless text.match?(PERCENT_HINT)

        bounds = ax.series.filter_map(&:data_bounds)
        return if bounds.empty?

        lo = bounds.filter_map { |b| b[:ymin] }.min
        hi = bounds.filter_map { |b| b[:ymax] }.max
        return unless lo && hi && lo >= 0 && hi <= 1.0

        ax.yformatter = :percent
        changes << "#{tag}: formatted the y axis as percentages"
      end
    end
  end

  class Figure
    # Applies Agent::Polish and returns the list of changes made.
    def polish!
      Agent::Polish.apply!(self)
    end
  end
end
