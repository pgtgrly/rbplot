# frozen_string_literal: true

# rbplot-admin: charts for admin panels and BI tools. With `gem "rbplot-admin"` in the
# Gemfile, rbplot's Railtie loads it at boot (and Rbplot::Admin loads it on first use).
require "rbplot" unless defined?(Rbplot::Extensions)

module Rbplot
  # Charts for admin panels and BI tools.
  #
  # The core turns anything SQL-shaped into a chart, choosing the kind the way Blazer does
  # (by column types: time + numbers is a line, text + numbers is bars, two numbers a
  # scatter, latitude/longitude a map):
  #
  #   Rbplot::Admin.chart(Order.group_by_week(:created_at).sum(:total), title: "Revenue")
  #   Rbplot::Admin.chart(ActiveRecord::Base.connection.select_all("SELECT ..."))
  #   Rbplot::Admin.figure(columns: %w[day signups], rows: [[Date.today, 4], ...])
  #
  # Adapters, defined when the host gem is loaded (the Railtie does this at boot):
  #
  #   ActiveAdmin / Arbre   rbplot Order.group_by_day(:created_at).count, title: "Orders"
  #   Avo                   field :revenue, as: :rbplot_chart, chart: :line do ... end
  #   Administrate          revenue: Field::RbplotChart.with_options(getter: ->(f) { ... })
  #   Blazer                Rbplot::Admin::Blazer.figure(Blazer::Query.find(1))
  module Admin
    LAT_NAMES = %w[latitude lat].freeze
    LON_NAMES = %w[longitude lon lng long].freeze
    WEBGL_ROWS = 20_000

    Table = Struct.new(:columns, :rows)

    module_function

    # Columns and rows from: Blazer/ActiveRecord results, relations, groupdate-style Hashes
    # ({key => value} or {[key, series] => value}), Arrays of Hashes, or Arrays of rows.
    def table(source)
      if source.respond_to?(:columns) && source.respond_to?(:rows) && !source.is_a?(Hash)
        Table.new(source.columns.map(&:to_s), source.rows.map(&:to_a))
      elsif source.respond_to?(:to_sql) && source.respond_to?(:connection)
        table(source.connection.select_all(source.to_sql))
      elsif source.is_a?(Hash)
        if source.keys.first.is_a?(Array)
          Table.new(%w[x series y], source.map { |(k, s), v| [k, s.to_s, v] })
        else
          Table.new(%w[x y], source.to_a)
        end
      elsif source.is_a?(Array) && source.first.is_a?(Hash)
        cols = source.first.keys
        Table.new(cols.map(&:to_s), source.map { |h| cols.map { |c| h[c] } })
      elsif source.is_a?(Array)
        Table.new(Array.new(source.first.to_a.length) { |i| "c#{i}" }, source.map(&:to_a))
      else
        raise InvalidDataError, "Rbplot::Admin can't read #{source.class}: pass a result, relation, Hash or rows"
      end
    end

    def column_type(values)
      v = values.find { |x| !x.nil? }
      case v
      when nil then nil
      when Numeric then :numeric
      when Time, Date then :time
      else
        defined?(::ActiveSupport::TimeWithZone) && v.is_a?(::ActiveSupport::TimeWithZone) ? :time : :string
      end
    end

    # Blazer's rules (Blazer::Result#chart_type), plus maps for latitude/longitude columns.
    def chart_kind(table)
      types = table.columns.each_index.map { |i| column_type(table.rows.map { |r| r[i] }) }
      names = table.columns.map(&:downcase)
      return :map if names.any? { |n| LAT_NAMES.include?(n) } && names.any? { |n| LON_NAMES.include?(n) }

      known = types.compact
      if known.size >= 2 && known == [:time] + [:numeric] * (known.size - 1) then :line
      elsif types == %i[time string numeric] then :line_by_series
      elsif types == %i[string numeric] && names.last == "pie" then :pie
      elsif known.size >= 2 && types == [:string] + [:numeric] * (known.size - 1) then :bar
      elsif types == %i[string string numeric] then :bar_by_series
      elsif types == %i[numeric numeric] then :scatter
      end
    end

    # A Figure for the data, or nil when it is not chartable (show a table instead).
    def figure(source = nil, columns: nil, rows: nil, chart: :auto, title: nil, subtitle: nil,
               width: 720, height: 340, theme: nil, yformatter: :auto, polish: true)
      t = source ? table(source) : Table.new(columns.map(&:to_s), rows.map(&:to_a))
      return nil if t.rows.empty?

      kind = chart == :auto ? chart_kind(t) : chart.to_sym
      return nil unless kind

      opts = { width: width, height: height }
      opts[:theme] = theme if theme
      fig, ax = Rbplot.subplots(**opts)
      ax.title = title if title
      ax.subtitle = subtitle if subtitle
      draw(ax, kind, t)
      ax.yformatter = yformatter if yformatter != :auto
      fig.polish! if polish && fig.respond_to?(:polish!)
      fig
    end

    def draw(ax, kind, t)
      cols = t.columns
      col = ->(i) { t.rows.map { |r| r[i] } }
      case kind
      when :line
        xs = col.call(0)
        (1...cols.length).each { |i| ax.plot(xs, col.call(i).map { |v| v.nil? ? Float::NAN : v.to_f }, label: cols[i]) }
      when :line_by_series
        t.rows.group_by { |r| r[1].to_s }.each { |s, rs| ax.plot(rs.map(&:first), rs.map { |r| r[2].to_f }, label: s) }
      when :bar
        labels = col.call(0).map(&:to_s)
        if cols.length == 2
          ax.bar(labels, col.call(1).map(&:to_f))
        else
          ax.grouped_bar((1...cols.length).to_h { |i| [cols[i], col.call(i).map(&:to_f)] }, categories: labels)
        end
      when :bar_by_series
        cats = col.call(0).map(&:to_s).uniq
        groups = t.rows.group_by { |r| r[1].to_s }
        ax.grouped_bar(groups.transform_values { |rs| cats.map { |c| rs.find { |r| r[0].to_s == c }&.at(2).to_f } }, categories: cats)
      when :pie
        ax.pie(t.rows.to_h { |r| [r[0].to_s, r[1].to_f] })
      when :scatter
        ax.scatter(col.call(0).map(&:to_f), col.call(1).map(&:to_f))
        ax.set_xlabel(cols[0])
        ax.set_ylabel(cols[1])
      when :map
        names = cols.map(&:downcase)
        lat = names.index { |n| LAT_NAMES.include?(n) }
        lon = names.index { |n| LON_NAMES.include?(n) }
        lons = col.call(lon).map(&:to_f)
        lats = col.call(lat).map(&:to_f)
        if Extensions.available?(:maps)
          ax.geo_scatter(lons, lats, basemap: true, size: 3.5, alpha: 0.8)
        else
          # Without rbplot-maps: the points on plain longitude/latitude axes.
          ax.scatter(lons, lats, s: 12, alpha: 0.8)
          ax.set_xlabel(cols[lon])
          ax.set_ylabel(cols[lat])
        end
      else
        raise InvalidStyleError, "Unknown admin chart #{kind.inspect}: use line, bar, pie, scatter or map"
      end
    end

    # HTML for a view: interactive by default, WebGL for large results (interactive: :auto).
    # Falls back to a short note when the data can't be charted.
    def chart(source, interactive: :auto, nonce: nil, css_class: "rbplot-chart", **opts)
      fig = figure(source, **opts)
      html = if fig.nil?
               %(<p class="rbplot-empty">No chartable data</p>)
             else
               mode = interactive == :auto ? auto_mode(fig) : interactive
               case mode
               when :webgl, "webgl" then fig.to_webgl_html(nonce: nonce)
               when false, nil then fig.to_html(css_class: css_class)
               else fig.to_interactive_html(nonce: nonce)
               end
             end
      html.respond_to?(:html_safe) ? html.html_safe : html
    end

    def auto_mode(fig)
      points = fig.axes.sum { |ax| ax.series.sum { |s| s.respond_to?(:x) && s.x.respond_to?(:length) ? s.x.length : 0 } }
      points > WEBGL_ROWS ? :webgl : true
    end

    # Small inline trend for index/list pages (Administrate index, Avo index).
    def sparkline(source, width: 120, height: 28)
      t = table(source)
      vals = t.rows.map { |r| r.last.to_f }
      return "" if vals.empty?

      svg = Rbplot.sparkline(vals, width: width, height: height)
      svg = svg.to_svg if svg.respond_to?(:to_svg)
      svg.respond_to?(:html_safe) ? svg.html_safe : svg
    end

    # ------------------------------------------------------------------ adapters

    def define!
      define_arbre! if defined?(::Arbre::Component) && !const_defined?(:ArbreChart, false)
      define_administrate! if defined?(::Administrate::Field::Base) && !::Administrate::Field.const_defined?(:RbplotChart, false)
      define_avo! if defined?(::Avo::Fields::BaseField) && !::Avo::Fields.const_defined?(:RbplotChartField, false)
      true
    end

    # ActiveAdmin (and any Arbre view): `rbplot source, title: "..."` inside panels,
    # sidebars and dashboards.
    def define_arbre!
      raw = Class.new(::Arbre::Element) do
        def build(html)
          @html = html
        end

        def tag_name
          nil
        end

        def to_s
          @html.respond_to?(:html_safe) ? @html.html_safe : @html.to_s
        end
      end
      const_set(:ArbreRawHtml, raw)
      klass = Class.new(::Arbre::Component) do
        def build(source = nil, attributes = {})
          opts = attributes.dup
          html_attrs = { class: ["rbplot-admin-chart", opts.delete(:class)].compact.join(" ") }
          super(html_attrs)
          html = Rbplot::Admin.chart(source, **opts)
          child = Rbplot::Admin::ArbreRawHtml.new(arbre_context)
          child.build(html)
          add_child(child)
        end
      end
      const_set(:ArbreChart, klass)
      klass.builder_method(:rbplot)
    end

    # Administrate: a chart field. In a dashboard:
    #   ATTRIBUTE_TYPES = {
    #     revenue: Field::RbplotChart.with_options(chart: :line, getter: ->(field) { field.resource.revenue_by_day })
    #   }
    # Show pages get the chart, index pages a sparkline (partials ship with rbplot-admin).
    def define_administrate!
      klass = Class.new(::Administrate::Field::Base) do
        def self.searchable?
          false
        end

        def self.sortable?
          false
        end

        def chart_html
          Rbplot::Admin.chart(data, **chart_options)
        end

        def sparkline_html
          Rbplot::Admin.sparkline(data)
        end

        def chart_options
          options.slice(:chart, :title, :subtitle, :width, :height, :theme, :interactive, :yformatter)
        end
      end
      ::Administrate::Field.const_set(:RbplotChart, klass)
    end

    # Avo: `field :revenue, as: :rbplot_chart, chart: :line do record.revenue_by_day end`.
    # Shown on show pages (chart) and index pages (sparkline); hidden on forms.
    def define_avo!
      field = Class.new(::Avo::Fields::BaseField) do
        attr_reader :chart_options

        def initialize(name, **args, &block)
          args = { hide_on: %i[new edit] }.merge(args)
          super
          @chart_options = args.slice(:chart, :title, :subtitle, :width, :height, :theme, :interactive, :yformatter)
        end

        def chart_html
          Rbplot::Admin.chart(value, **chart_options)
        end

        def sparkline_html
          Rbplot::Admin.sparkline(value)
        end
      end
      ::Avo::Fields.const_set(:RbplotChartField, field)
      begin
        show_base = ::Avo::Fields::ShowComponent
        index_base = ::Avo::Fields::IndexComponent
      rescue NameError, LoadError
        return field # components resolve once the Avo engine is booted (define! runs after boot)
      end

      show = Class.new(show_base) do
        def call
          field_wrapper(**field_wrapper_args) { @field.chart_html }
        end
      end
      index = Class.new(index_base) do
        def call
          index_field_wrapper(**field_wrapper_args) { @field.sparkline_html }
        end
      end
      field.const_set(:ShowComponent, show)
      field.const_set(:IndexComponent, index)
    end

    # Blazer: charts for saved queries and results (for emails, PDFs and your own pages).
    module Blazer
      module_function

      # A Blazer::Query, a Blazer::Result, or SQL text run on a Blazer data source.
      def figure(query_or_result, data_source: nil, **opts)
        Admin.figure(result(query_or_result, data_source: data_source), **opts)
      end

      def chart(query_or_result, data_source: nil, **opts)
        Admin.chart(result(query_or_result, data_source: data_source), **opts)
      end

      def result(source, data_source: nil)
        return source if source.respond_to?(:columns) && source.respond_to?(:rows)

        statement = source.respond_to?(:statement) ? source.statement : source.to_s
        ds_id = data_source || (source.respond_to?(:data_source) ? source.data_source : nil) || "main"
        ds = ::Blazer.data_sources[ds_id] or raise InvalidDataError, "Unknown Blazer data source #{ds_id.inspect}"
        res = ds.run_statement(statement)
        raise InvalidDataError, "Blazer query failed: #{res.error}" if res.error

        res
      end
    end
  end
end

require_relative "admin/railtie" if defined?(::Rails::Railtie)
Rbplot::Extensions.loaded!(:admin)
