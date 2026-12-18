# frozen_string_literal: true

require_relative "artist/figure"

module Rbplot
  # Matplotlib `pyplot`-style state-machine interface for quick exploratory and script plotting.
  #
  #   plt = Rbplot::Pyplot
  #   plt.style.use(:impeccable)
  #   plt.figure(figsize: [8, 4.5])
  #   plt.plot([1, 2, 3, 4], [10, 25, 18, 42], "o-", label: "MRR")
  #   plt.title("Monthly Recurring Revenue")
  #   plt.subtitle("USD thousands, net of refunds")
  #   plt.savefig("mrr.svg") # or .pdf / .png / .html / .txt
  module Pyplot
    @current_figure = nil
    @default_theme = nil

    class << self
      # Supports both `plt.style(:dark)` and Matplotlib's `plt.style.use(:dark)` / `plt.style.context(:dark) { ... }`
      def style(theme_name = :__query__)
        return Style if theme_name == :__query__

        Style.use(theme_name)
        @default_theme = theme_name
      end

      def figure(**opts, &block)
        opts = { theme: @default_theme }.merge(opts) if @default_theme && !opts.key?(:theme)
        @current_figure = Figure.new(**opts)
        yield(@current_figure) if block
        @current_figure
      end

      def subplots(nrows = 1, ncols = 1, **opts, &block)
        opts = { theme: @default_theme }.merge(opts) if @default_theme && !opts.key?(:theme)
        fig, axes = Figure.subplots(nrows, ncols, **opts, &block)
        @current_figure = fig
        [fig, axes]
      end

      def gcf
        @current_figure ||= Figure.new(theme: @default_theme)
      end

      def gca
        gcf.current_axes
      end

      def subplot(*args, **kwargs, &block)
        gcf.add_subplot(*args, **kwargs, &block)
      end

      def clf
        gcf.clear_figure!
      end

      def cla
        gca.clear!
      end

      def close
        @current_figure = nil
      end

      def suptitle(text)
        gcf.suptitle(text)
      end

      def caption(text)
        gcf.caption(text)
      end

      def savefig(path, **opts)
        gcf.savefig(path, **opts)
      end

      def to_svg
        gcf.to_svg
      end

      def to_pdf
        gcf.to_pdf
      end

      def to_png(**opts)
        gcf.to_png(**opts)
      end

      def to_html(**opts)
        gcf.to_html(**opts)
      end

      def to_interactive_html
        gcf.to_interactive_html
      end

      def to_data_uri
        gcf.to_data_uri
      end

      def to_png_data_uri(**opts)
        gcf.to_png_data_uri(**opts)
      end

      def to_terminal(**opts)
        gcf.to_terminal(**opts)
      end

      def show
        gcf.view
      end

      %i[
        plot line step fill scatter bar barh stacked_bar stacked_bar_z grouped_bar
        hist fill_between area boxplot violinplot violin kde density rug
        candlestick errorbar heatmap imshow pie
        contour contourf hexbin quiver streamplot ridgeline stem regplot broken_barh ecdf
        waterfall calendar_heatmap funnel
        plot3d scatter3d plot_surface plot_wireframe view_init
        axhline axvline axhspan axvspan text annotate twinx twiny
        minorticks_on minorticks_off invert_xaxis invert_yaxis set_aspect
        inset_axes indicate_inset_zoom
        title subtitle xlabel ylabel zlabel xlim ylim zlim set_xlim set_ylim set_zlim set_xscale set_yscale
        set_xticks set_yticks legend colorbar grid spine
      ].each do |meth|
        define_method(meth) do |*args, **kwargs, &block|
          if %i[title subtitle xlabel ylabel zlabel].include?(meth) && args.length == 1
            gca.public_send(:"#{meth}=", args.first)
          elsif %i[xlim ylim zlim].include?(meth) && !args.empty?
            gca.public_send(:"set_#{meth}", *args)
          elsif %i[xscale yscale].include?(meth) && !args.empty?
            gca.public_send(:"set_#{meth}", *args, **kwargs)
          else
            gca.public_send(meth, *args, **kwargs, &block)
          end
        end
      end

      def xscale(scale, **opts)
        gca.set_xscale(scale, **opts)
      end

      def yscale(scale, **opts)
        gca.set_yscale(scale, **opts)
      end

      def xticks(ticks, labels = nil, **opts)
        gca.set_xticks(ticks, labels, **opts)
      end

      def yticks(ticks, labels = nil)
        gca.set_yticks(ticks, labels)
      end
    end
  end

  Plt = Pyplot
end
