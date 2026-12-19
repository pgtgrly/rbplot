# frozen_string_literal: true

require "json"
require_relative "../rbplot"
require_relative "chartkick/builder"
require_relative "chartkick/remote"

module Rbplot
  # Chartkick's helpers, data shapes and options, drawn on the server as inline SVG.
  #
  #   <%= line_chart User.group_by_day(:created_at).count %>
  #   <%= column_chart Order.group(:status).sum(:total), prefix: "$", thousands: "," %>
  #   <%= pie_chart Goal.group(:name).count, donut: true %>
  #
  # Rails: opt in with `require "rbplot/chartkick"` in an initializer, or
  # `config.rbplot.chartkick = true` in config/application.rb. The helpers then exist in
  # views and mailer views; when the chartkick gem is also loaded, rbplot warns once and
  # leaves its helpers alone.
  #
  # Anywhere else: Rbplot::Chartkick.line_chart(data, **options) returns the HTML, and
  # `include Rbplot::Chartkick::Helper` (Sinatra: `helpers Rbplot::Chartkick::Helper`)
  # adds the helpers to a view context.
  #
  # The output is a <div> holding an SVG (no JavaScript). In a mailer view the chart is
  # attached as an inline PNG instead, which mail clients display. A String data source is
  # a URL: see Rbplot::Chartkick::Remote.
  module Chartkick
    CHARTS = {
      line_chart: :line, pie_chart: :pie, column_chart: :column, bar_chart: :bar,
      area_chart: :area, scatter_chart: :scatter, geo_chart: :geo, timeline: :timeline
    }.freeze
    DEFAULT_HEIGHT = "300px"
    DEFAULT_WIDTH = "100%"
    # Drawing width used when the width is relative ("100%"): the SVG scales to its
    # container, so this sets the proportions (with the height) and the text size.
    NOMINAL_WIDTH = 760
    # Options Chartkick passes to the JavaScript charting library; accepted and ignored.
    IGNORED = %i[library adapter defer code content_for nonce].freeze
    SIZE_RE = /\A[a-zA-Z0-9%.]*\z/
    @options = {}
    @theme = nil
    @warned = false

    class << self
      # Defaults merged into every chart's options, like Chartkick.options.
      attr_reader :options
      # Accepted for compatibility with Chartkick.content_for; charts have no script to collect.
      attr_accessor :content_for
      attr_writer :theme

      def options=(hash)
        @options = hash || {}
      end

      # Theme for every chart (an rbplot theme name); default Rbplot::Rails.default_theme.
      def theme
        @theme || options[:theme] || Rbplot::Rails.default_theme
      end

      # The chart HTML for any chart type (:line, :pie, :column, :bar, :area, :scatter, :geo, :timeline).
      def chart(type, data_source, view: nil, **options)
        Renderer.new(type, data_source, options, view: view).to_html
      end

      # Chartkick's JSON for a data source (Hash#chart_json / Array#chart_json), used by
      # URL endpoints that also answer JavaScript clients.
      def chart_json(data)
        if data.is_a?(Hash) && (key = data.keys.first).is_a?(Array) && key.size == 2
          data.group_by { |k, _| k[0] }.map { |name, rows| { name: name, data: rows.map { |k, v| [k[1], v] } } }.to_json
        elsif data.is_a?(Array)
          data.map { |v| v.is_a?(Hash) && v[:data].is_a?(Hash) ? v.merge(data: v[:data].to_a) : v }.to_json
        elsif data.is_a?(Hash)
          data.to_a.to_json
        else
          data.to_json
        end
      end

      # True when the chartkick gem itself is loaded (not rbplot's stand-in constant).
      def real_chartkick?
        defined?(::Chartkick) && !(::Chartkick.const_defined?(:RBPLOT_SHIM, false) rescue false) &&
          (::Chartkick.const_defined?(:Helper, false) || ::Chartkick.const_defined?(:VERSION, false))
      end

      def warn_real_chartkick
        return if @warned

        @warned = true
        warn "[rbplot] The chartkick gem is loaded, so rbplot leaves line_chart and the other Chartkick " \
             "helpers to it. Remove chartkick from the Gemfile to draw them with rbplot."
      end

      # Adds the helpers to ActionView (views and mailers) and render_chartkick to
      # controllers, and defines a Chartkick constant for Chartkick.options when the gem
      # is absent. Called when this file is required inside a Rails app, or by the
      # Railtie with config.rbplot.chartkick = true.
      def install!(shim: true)
        return warn_real_chartkick if real_chartkick?
        return if @installed

        @installed = true
        define_shim! if shim
        return unless defined?(::ActiveSupport) && ::ActiveSupport.respond_to?(:on_load)

        ::ActiveSupport.on_load(:action_view) do
          if Rbplot::Chartkick.real_chartkick?
            Rbplot::Chartkick.warn_real_chartkick
          else
            include Rbplot::Chartkick::Helper
          end
        end
        ::ActiveSupport.on_load(:action_controller) do
          include Rbplot::Chartkick::ControllerHelper unless Rbplot::Chartkick.real_chartkick?
        end
      end

      def installed?
        @installed == true
      end

      # ::Chartkick with options/options= backed by Rbplot::Chartkick.options, and
      # Hash#chart_json / Array#chart_json, so existing initializers and JSON endpoints
      # keep working after the gem swap.
      def define_shim!
        return if defined?(::Chartkick)

        shim = Module.new do
          def self.options = Rbplot::Chartkick.options
          def self.options=(hash)
            Rbplot::Chartkick.options = hash
          end

          def self.content_for = Rbplot::Chartkick.content_for
          def self.content_for=(value)
            Rbplot::Chartkick.content_for = value
          end
        end
        shim.const_set(:RBPLOT_SHIM, true)
        shim.const_set(:Helper, Rbplot::Chartkick::Helper)
        Object.const_set(:Chartkick, shim)
        ::Hash.define_method(:chart_json) { Rbplot::Chartkick.chart_json(self) } unless ::Hash.method_defined?(:chart_json)
        ::Array.define_method(:chart_json) { Rbplot::Chartkick.chart_json(self) } unless ::Array.method_defined?(:chart_json)
      end

      def next_id
        @id_lock ||= Mutex.new
        @id_lock.synchronize { "chart-#{@next_id = (@next_id || 0) + 1}" }
      end

      def deep_merge(a, b)
        a.merge(b) { |_, x, y| x.is_a?(Hash) && y.is_a?(Hash) ? deep_merge(x, y) : y }
      end

      def symbolize(hash)
        hash.to_h { |k, v| [k.to_sym, v.is_a?(Hash) && k.to_s != "library" ? symbolize(v) : v] }
      end

      def escape(str)
        str.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;").gsub('"', "&quot;").gsub("'", "&#39;")
      end

      def html_safe(str)
        str.respond_to?(:html_safe) ? str.html_safe : str
      end
    end

    # line_chart, pie_chart, column_chart, bar_chart, area_chart, scatter_chart,
    # geo_chart and timeline, with Chartkick's signatures.
    module Helper
      CHARTS.each do |name, type|
        define_method(name) do |data_source, **options|
          rbplot_chartkick_chart(type, data_source, options)
        end
      end

      private

      def rbplot_chartkick_chart(type, data_source, options)
        options = options.dup
        unless options.key?(:id) || options.key?("id")
          @rbplot_chartkick_id = (@rbplot_chartkick_id || 0) + 1
          options[:id] = "chart-#{@rbplot_chartkick_id}"
        end
        Renderer.new(type, data_source, options, view: is_a?(Module) ? nil : self).to_html
      end
    end
    extend Helper

    # Controller side of URL data sources.
    #
    #   def completed_tasks
    #     render_chartkick Task.group_by_day(:completed_at).count
    #   end
    #
    # Answers the chart's <turbo-frame> request with the drawn chart, and anything else
    # with Chartkick's JSON, so JavaScript clients of the endpoint keep working.
    module ControllerHelper
      def render_chartkick(data, **options)
        token = params[Remote::PARAM]
        html = token && Remote.frame(data, token, **options)
        if html
          render html: Rbplot::Chartkick.html_safe(html), layout: false
        else
          render json: Rbplot::Chartkick.chart_json(data)
        end
      end
    end

    # Builds the HTML for one chart call.
    class Renderer
      def initialize(type, data_source, options, view: nil)
        @type = CHARTS.fetch(type.to_sym) { type.to_sym }
        raise ArgumentError, "Unknown chart type #{type.inspect}" unless CHARTS.value?(@type)

        @data = data_source
        @opts = Chartkick.deep_merge(Chartkick.symbolize(Chartkick.options), Chartkick.symbolize(options))
        @view = view
      end

      def to_html
        opts = @opts.dup
        IGNORED.each { |k| opts.delete(k) }
        id = (opts.delete(:id) || Chartkick.next_id).to_s
        height = (opts.delete(:height) || DEFAULT_HEIGHT).to_s
        width = (opts.delete(:width) || DEFAULT_WIDTH).to_s
        [[:height, height], [:width, width]].each do |k, v|
          raise ArgumentError, "Invalid #{k}" unless SIZE_RE.match?(v)
        end
        template = opts.delete(:html)

        inner = if @data.is_a?(String)
                  Remote.placeholder(@type, @data, opts, id: id, height: height, width: width, view: @view)
                else
                  chart_markup(opts, id, width, height)
                end
        Chartkick.html_safe(wrap(template, inner, id, width, height))
      end

      # The chart without the outer wrapper (also used for URL frames).
      def chart_markup(opts, id, width, height)
        builder = Builder.new(@type, @data, opts, width: px(width, NOMINAL_WIDTH), height: px(height, 300))
        return message_html(empty_message(opts), height) if builder.empty?

        fig = builder.figure
        body = figure_markup(fig, opts, id, relative: !width.end_with?("px") && width.match?(/\D/))
        body += download_link(fig, opts, id) if opts[:download]
        body
      end

      private

      def px(value, fallback)
        v = value.to_s
        return v.to_f.round if v.match?(/\A\d+(\.\d+)?(px)?\z/)
        return (v.to_f * 16).round if v.match?(/\A\d+(\.\d+)?r?em\z/)

        fallback
      end

      def empty_message(opts)
        opts[:empty] || (opts[:messages].is_a?(Hash) && opts[:messages][:empty]) || "No data"
      end

      def message_html(text, height)
        %(<div class="rbplot-chartkick-message" style="height: #{height}; line-height: #{height}; text-align: center; ) +
          %(color: #999; font-size: 14px; font-family: system-ui, -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif;">) +
          %(#{Chartkick.escape(text)}</div>)
      end

      def mailer_view?
        @view.respond_to?(:attachments) && @view.respond_to?(:mailer) && @view.attachments.respond_to?(:inline)
      end

      def nonce
        return nil unless @view.respond_to?(:content_security_policy_nonce)

        @view.content_security_policy_nonce
      rescue StandardError
        nil
      end

      def figure_markup(fig, opts, id, relative:)
        format = opts[:format]&.to_sym || (mailer_view? ? :mail : :svg)
        format = :png if format == :mail && !mailer_view?
        case format
        when :mail
          name = "#{id}.png"
          @view.attachments.inline[name] = fig.to_png(scale: 2)
          img_tag(@view.attachments[name].url, fig)
        when :png
          img_tag(fig.to_png_data_uri(scale: 2), fig)
        else
          if opts[:interactive]
            fig.to_interactive_html(nonce: nonce).to_s
          else
            svg = fig.to_svg
            relative ? svg.sub(/max-width:[\d.]+px;/, "") : svg
          end
        end
      end

      def img_tag(src, fig)
        alt = fig.describe.alt_text || fig.accessible_title || "Chart"
        %(<img src="#{Chartkick.escape(src)}" alt="#{Chartkick.escape(alt)}" width="#{fig.width}" ) +
          %(style="max-width: 100%; height: auto; display: block;" />)
      end

      def download_link(fig, opts, id)
        dl = opts[:download].is_a?(Hash) ? opts[:download] : {}
        filename = (dl[:filename] || id).to_s.sub(/\.svg\z/i, "")
        if dl[:background]
          fig.facecolor = dl[:background].to_s
        end
        uri = "data:image/svg+xml;base64,#{[fig.to_svg].pack("m0")}"
        %(<div style="text-align: right; font-size: 12px; margin-top: 2px;"><a class="rbplot-chartkick-download" ) +
          %(href="#{uri}" download="#{Chartkick.escape(filename)}.svg">Download</a></div>)
      end

      def wrap(template, inner, id, width, height)
        vars = { id: Chartkick.escape(id), width: Chartkick.escape(width), height: Chartkick.escape(height) }
        if template
          html = template.to_s.dup
          vars.each { |k, v| html.gsub!("%{#{k}}", v) }
          html.gsub("%{loading}", inner)
        else
          %(<div id="#{vars[:id]}" class="rbplot-chartkick" style="width: #{vars[:width]}; max-width: 100%;">#{inner}</div>)
        end
      end
    end
  end
end

Rbplot::Chartkick.install! if defined?(::Rails::Railtie) && defined?(::Rails.application) && ::Rails.application
