# frozen_string_literal: true

require_relative "../artist/figure"

module Rbplot
  module Rails
    class << self
      # Theme used by every rbplot_* view helper when none is passed. Set it in
      # config/initializers/rbplot.rb (`rails generate rbplot:install` creates one).
      attr_writer :default_theme

      def default_theme
        @default_theme || :rails
      end
    end

    # ActionView helpers for zero-dependency server-side charts in Rails apps
    # (ERB, ViewComponent, Hotwire/Turbo Frames, ActionMailer PNGs, PDFs, and interactive widgets).
    #
    # Usage in ERB:
    #   <%= rbplot_line_chart User.group_by_day(:created_at).count, title: "Daily Signups" %>
    #   <%= rbplot_bar_chart Order.group(:status).count, title: "Orders by Status", show_values: true %>
    #   <%= rbplot_interactive_chart(width: 720, height: 380) do |fig, ax|
    #         ax.title = "MRR vs Target"
    #         ax.plot(dates, mrr, label: "MRR")
    #         ax.axhline(50_000, label: "Target", color: :emerald)
    #       end %>
    #   <%# In ActionMailer HTML emails (works in Gmail, Outlook, Apple Mail): %>
    #   <%= rbplot_email_image_tag(@report_figure, alt: "Weekly KPI Summary") %>
    module Helpers
      # Renders a custom Rbplot Figure block as inline `html_safe` SVG, or an interactive widget with
      # `interactive: true` (SVG) or `interactive: :webgl` (GPU, for very large series).
      #
      # cache: true caches the rendered HTML under the figure's data (fig.cache_key), so a
      # chart is drawn once per distinct data set. cache: [deps] (e.g. relation.cache_key_with_version)
      # skips building the figure at all while the dependencies are unchanged.
      # responsive: true renders a second, phone-sized layout and switches by container width.
      def rbplot_chart(width: 720, height: 400, theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart",
                         interactive: false, link: nil, cache: nil, responsive: false, **fig_opts, &block)
        render = lambda do |fig|
          html = if interactive then rbplot_widget(fig, interactive, link: link)
                 elsif responsive then fig.to_responsive_html
                 else fig.to_html(css_class: css_class)
                 end
          html.to_s
        end
        build = lambda do
          fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, **fig_opts)
          if block
            block.arity == 1 ? block.call(fig) : block.call(fig, ax)
          end
          fig
        end
        store = defined?(::Rails) && ::Rails.respond_to?(:cache) ? ::Rails.cache : nil
        store = nil unless store.respond_to?(:fetch)
        html = if cache && store && !cache.equal?(true)
                 key = ["rbplot", Rbplot::VERSION, cache, width, height, theme, interactive.to_s, responsive, link, css_class, fig_opts.to_a]
                 store.fetch(key) { render.call(build.call) }
               elsif cache && store
                 fig = build.call
                 store.fetch(["rbplot", fig.cache_key, interactive.to_s, responsive, link, css_class]) { render.call(fig) }
               else
                 render.call(build.call)
               end
        html.respond_to?(:html_safe) ? html.html_safe : html
      end

      # Renders a self-contained interactive HTML chart widget (crosshair readout, legend toggles, SVG export).
      def rbplot_interactive_chart(width: 720, height: 400, theme: Rbplot::Rails.default_theme, **fig_opts, &block)
        rbplot_chart(width: width, height: height, theme: theme, interactive: true, **fig_opts, &block)
      end

      # One-liner line chart accepting a Hash (`{ Date => count }`), Array, or multi-series Hash.
      def rbplot_line_chart(data, title: nil, subtitle: nil, caption: nil, xlabel: nil, ylabel: nil,
                              width: 720, height: 380, theme: Rbplot::Rails.default_theme,
                              css_class: "rbplot-chart", marker: :solid_circle,
                              yformatter: :auto, direct_labels: false, interactive: false, **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.yformatter = yformatter
        ax.direct_labels = direct_labels

        if multi_series_hash?(data)
          data.each do |series_name, series_data|
            ax.plot(series_data, label: series_name.to_s, marker: marker, **plot_opts)
          end
        else
          ax.plot(data, marker: marker, **plot_opts)
        end

        interactive ? rbplot_widget(fig, interactive) : fig.to_html(css_class: css_class)
      end

      def rbplot_area_chart(data, title: nil, subtitle: nil, caption: nil, xlabel: nil, ylabel: nil,
                              width: 720, height: 380, theme: Rbplot::Rails.default_theme,
                              css_class: "rbplot-chart", yformatter: :auto, interactive: false, **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.yformatter = yformatter

        if multi_series_hash?(data)
          data.each do |series_name, series_data|
            ax.area(series_data, label: series_name.to_s, **plot_opts)
          end
        else
          ax.area(data, **plot_opts)
        end

        interactive ? rbplot_widget(fig, interactive) : fig.to_html(css_class: css_class)
      end

      def rbplot_bar_chart(data, title: nil, subtitle: nil, caption: nil, xlabel: nil, ylabel: nil,
                             horizontal: false, width: 720, height: 380,
                             theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart",
                             yformatter: :auto, interactive: false, **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.yformatter = yformatter

        if horizontal
          ax.barh(data, **plot_opts)
        else
          ax.bar(data, **plot_opts)
        end

        interactive ? rbplot_widget(fig, interactive) : fig.to_html(css_class: css_class)
      end

      def rbplot_grouped_bar_chart(data, categories: nil, title: nil, subtitle: nil, caption: nil,
                                     xlabel: nil, ylabel: nil, width: 720, height: 380,
                                     theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart",
                                     yformatter: :auto, interactive: false, **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.yformatter = yformatter
        ax.grouped_bar(data, categories: categories, **plot_opts)
        interactive ? rbplot_widget(fig, interactive) : fig.to_html(css_class: css_class)
      end

      def rbplot_scatter_chart(x_or_data, y = nil, title: nil, subtitle: nil, caption: nil,
                                 xlabel: nil, ylabel: nil, width: 720, height: 380, theme: Rbplot::Rails.default_theme,
                                 css_class: "rbplot-chart", interactive: false, **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.scatter(x_or_data, y, **plot_opts)
        interactive ? rbplot_widget(fig, interactive) : fig.to_html(css_class: css_class)
      end

      def rbplot_pie_chart(data, title: nil, subtitle: nil, caption: nil, donut: 0.52,
                             width: 520, height: 380, theme: Rbplot::Rails.default_theme,
                             css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.pie(data, donut: donut, **plot_opts)
        ax.legend(true, loc: :outside_right)
        fig.to_html(css_class: css_class)
      end

      def rbplot_histogram_chart(values, bins: :auto, title: nil, subtitle: nil, caption: nil,
                                   xlabel: nil, ylabel: "Count", width: 720, height: 380, theme: Rbplot::Rails.default_theme,
                                   css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.hist(values, bins: bins, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_heatmap_chart(matrix, title: nil, subtitle: nil, caption: nil,
                                 width: 640, height: 420, theme: Rbplot::Rails.default_theme,
                                 css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.heatmap(matrix, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_boxplot_chart(datasets, title: nil, subtitle: nil, caption: nil,
                                 xlabel: nil, ylabel: nil, width: 720, height: 380,
                                 theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.boxplot(datasets, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_violin_chart(datasets, title: nil, subtitle: nil, caption: nil,
                                xlabel: nil, ylabel: nil, width: 720, height: 380,
                                theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.violinplot(datasets, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_kde_chart(values, title: nil, subtitle: nil, caption: nil,
                             xlabel: nil, ylabel: "Density", width: 720, height: 380,
                             theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.kde(values, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_candlestick_chart(open_vals, high_vals, low_vals, close_vals,
                                     x: nil, title: nil, subtitle: nil, caption: nil,
                                     xlabel: nil, ylabel: nil, width: 720, height: 380,
                                     theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.xlabel = xlabel if xlabel
        ax.ylabel = ylabel if ylabel
        ax.candlestick(open_vals, high_vals, low_vals, close_vals, x: x, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      # Renders a minimal zero-chrome inline sparkline SVG for Rails admin tables & KPI badges.
      def rbplot_sparkline(values, width: 120, height: 30, color: nil, fill: true,
                             smooth: false, endpoint: true, theme: Rbplot::Rails.default_theme, css_class: "rbplot-sparkline")
        Rbplot::Sparkline.new(
          values, width: width, height: height, color: color, fill: fill,
          smooth: smooth, endpoint: endpoint, theme: theme
        ).to_html(css_class: css_class)
      end

      def rbplot_waterfall_chart(data, title: nil, subtitle: nil, caption: nil,
                                   ylabel: nil, width: 720, height: 390, theme: Rbplot::Rails.default_theme,
                                   css_class: "rbplot-chart", yformatter: :auto, **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.ylabel = ylabel if ylabel
        ax.yformatter = yformatter
        ax.waterfall(data, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_calendar_heatmap(date_counts, title: nil, subtitle: nil, caption: nil,
                                    width: 760, height: 220, theme: Rbplot::Rails.default_theme,
                                    css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.calendar_heatmap(date_counts, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_funnel_chart(data, title: nil, subtitle: nil, caption: nil,
                                width: 640, height: 380, theme: Rbplot::Rails.default_theme,
                                css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.funnel(data, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_sankey_chart(flows, title: nil, subtitle: nil, caption: nil,
                                width: 760, height: 420, theme: Rbplot::Rails.default_theme,
                                css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.sankey(flows, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_treemap_chart(data, title: nil, subtitle: nil, caption: nil,
                                 width: 720, height: 400, theme: Rbplot::Rails.default_theme,
                                 css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.treemap(data, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_cohort_heatmap(cohorts, title: nil, subtitle: nil, caption: nil,
                                  width: 760, height: 380, theme: Rbplot::Rails.default_theme,
                                  css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.cohort_heatmap(cohorts, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_bullet_chart(metrics, title: nil, subtitle: nil, caption: nil,
                                width: 720, height: 300, theme: Rbplot::Rails.default_theme,
                                css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.bullet(metrics, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_fan_chart(x_vals, p50:, title: nil, subtitle: nil, caption: nil,
                             ylabel: nil, width: 720, height: 400, theme: Rbplot::Rails.default_theme,
                             css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, caption: caption)
        ax.title = title if title
        ax.subtitle = subtitle if subtitle
        ax.ylabel = ylabel if ylabel
        ax.fan_chart(x_vals, p50: p50, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_confusion_matrix(matrix, labels: nil, normalize: false, title: nil,
                                    width: 560, height: 440, theme: Rbplot::Rails.default_theme,
                                    css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme)
        ax.title = title if title
        ax.confusion_matrix(matrix, labels: labels, normalize: normalize, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_roc_curve(y_true, y_score, title: nil, width: 580, height: 440,
                             theme: Rbplot::Rails.default_theme, css_class: "rbplot-chart", **plot_opts)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme)
        ax.title = title if title
        ax.roc_curve(y_true, y_score, **plot_opts)
        fig.to_html(css_class: css_class)
      end

      def rbplot_facet_chart(data, css_class: "rbplot-chart", theme: Rbplot::Rails.default_theme, **opts, &block)
        fig = Rbplot.facet(data, theme: theme, **opts, &block)
        fig.to_html(css_class: css_class)
      end

      # A WebGL chart that appends points pushed with Rbplot::Live.broadcast(stream, ...).
      # Subscribes with turbo_stream_from when turbo-rails is loaded.
      def rbplot_live_chart(stream:, window: nil, max_points: nil, width: 720, height: 360,
                            theme: Rbplot::Rails.default_theme, **fig_opts, &block)
        fig, ax = Rbplot::Figure.subplots(1, 1, width: width, height: height, theme: theme, **fig_opts)
        block.arity == 1 ? block.call(fig) : block.call(fig, ax) if block
        nonce = respond_to?(:content_security_policy_nonce) ? content_security_policy_nonce : nil
        html = fig.to_webgl_html(nonce: nonce, live: stream, window: window, max_points: max_points).to_s
        html = turbo_stream_from(stream).to_s + html if respond_to?(:turbo_stream_from)
        html.respond_to?(:html_safe) ? html.html_safe : html
      end

      # Interactive output for a figure: :webgl for the GPU widget, anything truthy for the SVG one.
      def rbplot_widget(fig, mode, link: nil)
        nonce = respond_to?(:content_security_policy_nonce) ? content_security_policy_nonce : nil
        mode.to_s == "webgl" ? fig.to_webgl_html(nonce: nonce) : fig.to_interactive_html(nonce: nonce, link: link)
      end

      def rbplot_auto_chart(data, interactive: false, css_class: "rbplot-chart", theme: Rbplot::Rails.default_theme, **opts)
        fig = Rbplot.auto(data, theme: theme, **opts)
        interactive ? rbplot_widget(fig, interactive) : fig.to_html(css_class: css_class)
      end

      # Wraps any Rbplot chart inside a Hotwire `<turbo-frame>` for live Turbo Stream replacements.
      def rbplot_turbo_frame(frame_id, src: nil, width: 720, height: 400, theme: Rbplot::Rails.default_theme,
                               interactive: false, **fig_opts, &block)
        inner = rbplot_chart(width: width, height: height, theme: theme, interactive: interactive, **fig_opts, &block)
        src_attr = src ? %( src="#{src.to_s.gsub('"', '&quot;')}") : ""
        html = %(<turbo-frame id="#{frame_id.to_s.gsub('"', '&quot;')}"#{src_attr}>#{inner}</turbo-frame>)
        html.respond_to?(:html_safe) ? html.html_safe : html
      end

      # Live-updating container with `data-rbplot-stream` / Turbo Stream target ID for ActionCable broadcasts.
      def rbplot_stream_chart(dom_id, figure = nil, channel: nil, interactive: true, **fig_opts, &block)
        fig = figure || Rbplot::Figure.new(**fig_opts)
        yield(fig, fig.current_axes) if block
        inner = interactive ? rbplot_widget(fig, interactive) : fig.to_html
        ch_attr = channel ? %( data-rbplot-channel="#{channel.to_s.gsub('"', '&quot;')}") : ""
        html = %(<div id="#{dom_id.to_s.gsub('"', '&quot;')}" class="rbplot-stream"#{ch_attr}>#{inner}</div>)
        html.respond_to?(:html_safe) ? html.html_safe : html
      end

      # Renders an `<img>` tag with a base64 SVG (default) or HiDPI PNG data URI (`format: :png, scale: 2`).
      def rbplot_image_tag(figure, alt: nil, css_class: "rbplot-img", format: :svg, scale: 1)
        resolved_alt = (alt || figure.describe.alt_text || "Chart").to_s.gsub('"', "&quot;")
        src = format.to_sym == :png ? figure.to_png_data_uri(scale: scale) : figure.to_data_uri
        tag = %(<img src="#{src}" alt="#{resolved_alt}" class="#{css_class}" width="#{figure.width}" height="#{figure.height}" />)
        tag.respond_to?(:html_safe) ? tag.html_safe : tag
      end

      # Renders a universal ActionMailer-safe `<img>` tag backed by a crisp 2x Retina pure-Ruby PNG data URI.
      # Automatically populates WCAG alt-text from `figure.describe.alt_text` when `alt:` is omitted.
      def rbplot_email_image_tag(figure, alt: nil, css_class: "rbplot-img", scale: 2)
        rbplot_image_tag(figure, alt: alt, css_class: css_class, format: :png, scale: scale)
      end

      # Renders a zero-CDN interactive cross-filtering dashboard directly in Rails ERB/ViewComponent views.
      def rbplot_dashboard(data, title: nil, subtitle: nil, theme: :adaptive, **opts, &block)
        dash = Rbplot::Dashboard.new(data, title: title, subtitle: subtitle, theme: theme, **opts)
        yield(dash) if block
        dash.to_html
      end

      private

      def multi_series_hash?(data)
        data.is_a?(Hash) && !data.empty? && data.values.all? { |v| v.is_a?(Hash) || v.is_a?(Array) }
      end
    end
  end
end
