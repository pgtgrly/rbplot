# frozen_string_literal: true

module Rbplot
  module Sources
    # Pixel-sized queries against DuckDB, over Parquet, CSV or JSON files (local, globbed, or
    # s3:// and https:// with DuckDB's httpfs) or tables in a DuckDB database. DuckDB scans the
    # rows; Ruby receives one row per pixel column (line) or per non-empty pixel (density).
    #
    #   duck = Rbplot::Sources::DuckDB.new                    # in-memory; or DuckDB.new("warehouse.duckdb")
    #   trips = "data/yellow_tripdata_2024-*.parquet"
    #   fig, ax = Rbplot.subplots
    #   ax.plot_source(duck.line(trips, time_field: :tpep_pickup_datetime, value_field: :fare_amount,
    #                            from: Time.utc(2024, 1), to: Time.utc(2025, 1), agg: :m4))
    #   ax2.datashade(duck.points(trips, x_field: :trip_distance, y_field: :fare_amount, xlim: [0, 30], ylim: [0, 150]))
    #
    # Needs the duckdb gem (gem "duckdb"; it links libduckdb). Every value (paths, bounds,
    # pixel sizes, where: values) is a bound parameter; column and table names are quoted as
    # identifiers. A where: String is SQL you wrote, as with ActiveRecord's where("...").
    class DuckDB
      AGGS = %i[avg max min sum count m4].freeze
      MAX_PIXELS = 10_000
      READERS = { "parquet" => "read_parquet", "csv" => "read_csv_auto", "tsv" => "read_csv_auto",
                  "json" => "read_json_auto", "ndjson" => "read_json_auto", "jsonl" => "read_json_auto" }.freeze

      attr_reader :connection, :queries

      # db: nil (in-memory), a database file path, a ::DuckDB::Database or ::DuckDB::Connection,
      # or anything with query(sql, *binds) returning rows.
      def initialize(db = nil)
        unless db.respond_to?(:query)
          begin
            require "duckdb"
          rescue LoadError
            raise MissingExtensionError.new("Rbplot::Sources::DuckDB", "duckdb")
          end
        end
        @connection = case db
                      when nil then utc(::DuckDB::Database.open.connect)
                      when String then utc(::DuckDB::Database.open(db).connect)
                      else db.respond_to?(:connect) && !db.respond_to?(:query) ? utc(db.connect) : db
                      end
        @queries = 0
      end

      def inspect
        "#<#{self.class.name}>"
      end

      # Runs SQL with positional ? parameters and returns the rows as arrays.
      def query(sql, *binds)
        @queries += 1
        res = @connection.query(sql, *binds)
        res.respond_to?(:to_a) ? res.to_a : Array(res)
      end

      # One bucket per pixel over [from, to). Time-like from/to (Time, Date, ISO 8601 String)
      # treat time_field as a TIMESTAMP column; Numeric from/to treat it as a number column.
      # agg: :avg, :max, :min, :sum, :count give pixels buckets (avg/max/min with a min/max
      # envelope; empty buckets are NaN or 0). agg: :m4 returns the first, last, min and max
      # row of every pixel column in time order, which draws the same line as every row.
      def line(source, time_field:, from:, to:, value_field: nil, pixels: 1000, agg: :avg, where: nil,
               split_by: nil, series: 10)
        agg = agg.to_sym
        raise InvalidDataError, "agg must be one of #{AGGS.join(', ')}" unless AGGS.include?(agg)
        raise InvalidDataError, "agg #{agg} needs value_field:" if value_field.nil? && agg != :count

        pixels = Sources.check_count!("pixels", pixels, MAX_PIXELS)
        temporal = !from.is_a?(Numeric)
        t0, t1 = temporal ? [Sources.epoch_ms(from), Sources.epoch_ms(to)] : [from.to_f, to.to_f]
        raise InvalidDataError, "from must be before to" unless t0 < t1

        step = (t1 - t0).to_f / pixels
        tc = ident(time_field)
        tx = temporal ? "epoch_ms(#{tc})" : tc
        bound = temporal ? "epoch_ms(?::BIGINT)" : "?"
        vc = value_field && ident(value_field)
        src_sql, src_binds = relation(source)
        conds = ["#{tc} >= #{bound}", "#{tc} < #{bound}"]
        cond_binds = [t0, t1]
        conds << "#{vc} IS NOT NULL" if vc
        w_sql, w_binds = where_clause(where)
        conds << w_sql if w_sql
        cond_binds += w_binds

        split_sql = nil
        labels = [nil]
        if split_by
          series = Sources.check_count!("series", series, 100)
          split_sql = ident(split_by)
          top = query("SELECT #{split_sql}, count(*) FROM #{src_sql} WHERE #{conds.join(' AND ')} AND #{split_sql} IS NOT NULL " \
                      "GROUP BY 1 ORDER BY 2 DESC, 1 LIMIT ?", *src_binds, *cond_binds, series)
          labels = top.map(&:first)
          return [] if labels.empty?

          conds << "#{split_sql} IN (#{(['?'] * labels.length).join(', ')})"
          cond_binds += labels
        end
        key = split_sql ? ", #{split_sql} AS k" : ", NULL AS k"
        bucket = "CAST(floor((#{tx} - ?) / ?) AS BIGINT)"
        rows = if agg == :m4
                 query("SELECT b, k, count(*), min(t), arg_min(v, t), max(t), arg_max(v, t), arg_min(t, v), min(v), arg_max(t, v), max(v) " \
                       "FROM (SELECT #{tx} AS t, #{vc} AS v, #{bucket} AS b#{key} FROM #{src_sql} WHERE #{conds.join(' AND ')}) " \
                       "GROUP BY b, k ORDER BY b", t0, step, *src_binds, *cond_binds)
               else
                 val = agg == :count ? "count(*)" : "#{agg}(#{vc})"
                 env = %i[avg max min].include?(agg) ? "min(#{vc}), max(#{vc})" : "NULL, NULL"
                 query("SELECT #{bucket} AS b#{key}, count(*), #{val}, #{env} FROM #{src_sql} " \
                       "WHERE #{conds.join(' AND ')} GROUP BY ALL ORDER BY b", t0, step, *src_binds, *cond_binds)
               end
        to_x = temporal ? ->(v) { Sources.time_at_ms(v) } : ->(v) { v.to_f }
        out = labels.map do |label|
          mine = split_by ? rows.select { |r| r[1] == label } : rows
          name = split_by ? label.to_s : (value_field || "count").to_s
          agg == :m4 ? m4_series(mine, name, step, to_x) : bucket_series(mine, name, agg, pixels, t0, step, to_x)
        end
        split_by ? out : out.first
      end

      # Counts on a width x height grid over xlim/ylim (row 0 at the top), with the cell rules
      # of Rbplot::SQL.bin2d (x0 <= x < x1, y0 < y <= y1).
      def density(source, x_field:, y_field:, width:, height:, xlim:, ylim:, where: nil)
        width = Sources.check_count!("width", width, 4096)
        height = Sources.check_count!("height", height, 4096)
        x0, x1 = Sources.check_limits!("xlim", xlim)
        y0, y1 = Sources.check_limits!("ylim", ylim)
        xc = ident(x_field)
        yc = ident(y_field)
        src_sql, src_binds = relation(source)
        w_sql, w_binds = where_clause(where)
        rows = query("SELECT CAST(floor((#{xc} - ?) / ?) AS BIGINT) AS i, CAST(floor((? - #{yc}) / ?) AS BIGINT) AS j, count(*) " \
                     "FROM #{src_sql} WHERE #{xc} >= ? AND #{xc} < ? AND #{yc} > ? AND #{yc} <= ?#{w_sql && " AND #{w_sql}"} " \
                     "GROUP BY ALL",
                     x0, (x1 - x0) / width, y1, (y1 - y0) / height, *src_binds, x0, x1, y0, y1, *w_binds)
        counts = Array.new(width * height, 0)
        rows.each do |i, j, n|
          i = i.to_i
          j = j.to_i
          counts[j * width + i] += n.to_i if i >= 0 && j >= 0 && i < width && j < height
        end
        Grid.new(counts, width: width, height: height, xlim: [x0, x1], ylim: [y0, y1],
                         x_label: x_field.to_s, y_label: y_field.to_s)
      end

      # A lazy density source for ax.datashade (bounds from MIN/MAX, counts at draw time).
      def points(source, x_field:, y_field:, where: nil, xlim: nil, ylim: nil)
        Points.new(self, source, x_field: x_field, y_field: y_field, where: where, xlim: xlim, ylim: ylim)
      end

      # Equal-width histogram with Rbplot::SQL.histogram's binning (ax.hist(result) draws it).
      def histogram(source, field:, bins: :auto, range: nil, where: nil)
        c = ident(field)
        src_sql, src_binds = relation(source)
        w_sql, w_binds = where_clause(where)
        extra = w_sql ? " AND #{w_sql}" : ""
        if range
          lo, hi = Sources.check_limits!("range", range)
        else
          lo, hi = query("SELECT min(#{c}), max(#{c}) FROM #{src_sql} WHERE #{c} IS NOT NULL#{extra}", *src_binds, *w_binds).first
          raise InvalidDataError, "Histogram requires at least one value in #{field}" if lo.nil?

          lo = lo.to_f
          hi = hi.to_f
        end
        if (hi - lo).abs < 1e-12
          lo -= 0.5
          hi += 0.5
        end
        scope = "#{c} >= ? AND #{c} <= ?#{extra}"
        nbins = if bins == :auto
                  Sources.auto_bins(query("SELECT count(*) FROM #{src_sql} WHERE #{scope}", *src_binds, lo, hi, *w_binds).first.first.to_i)
                else
                  Sources.check_count!("bins", bins, 1000)
                end
        width = (hi - lo) / nbins.to_f
        counts = Array.new(nbins, 0)
        query("SELECT CASE WHEN #{c} >= ? THEN ? ELSE CAST(floor((#{c} - ?) / ?) AS BIGINT) END AS b, count(*) " \
              "FROM #{src_sql} WHERE #{scope} GROUP BY ALL", hi, nbins - 1, lo, width, *src_binds, lo, hi, *w_binds).each do |b, n|
          counts[b.to_i.clamp(0, nbins - 1)] += n.to_i
        end
        Histogram.new(edges: (0..nbins).map { |i| i == nbins ? hi : lo + i * width }, counts: counts, total: counts.sum)
      end

      # Top values of field by row count, or by agg (sum, avg, max, min) of value_field.
      def terms(source, field:, size: 10, value_field: nil, agg: :sum, where: nil)
        size = Sources.check_count!("size", size, 1000)
        f = ident(field)
        src_sql, src_binds = relation(source)
        w_sql, w_binds = where_clause(where)
        if value_field
          agg = agg.to_sym
          raise InvalidDataError, "agg must be sum, avg, max or min" unless %i[sum avg max min].include?(agg)

          val = "#{agg}(#{ident(value_field)})"
        else
          val = "count(*)"
        end
        rows = query("SELECT CAST(#{f} AS VARCHAR), #{val}, sum(count(*)) OVER () FROM #{src_sql} WHERE #{f} IS NOT NULL" \
                     "#{w_sql && " AND #{w_sql}"} GROUP BY 1 ORDER BY 2 DESC NULLS LAST, 1 LIMIT ?", *src_binds, *w_binds, size)
        values = rows.map { |r| value_field ? r[1].to_f : r[1].to_i }
        other = value_field || rows.empty? ? 0 : rows.first[2].to_i - values.sum
        Bars.new(labels: rows.map(&:first), values: values, other: other)
      end

      # Lazy density source (see DuckDB#points).
      class Points
        def initialize(client, source, x_field:, y_field:, where:, xlim:, ylim:)
          @client = client
          @source = source
          @args = { x_field: x_field, y_field: y_field, where: where }
          @xlim = xlim && Sources.check_limits!("xlim", xlim)
          @ylim = ylim && Sources.check_limits!("ylim", ylim)
        end

        def x_label = @args[:x_field].to_s
        def y_label = @args[:y_field].to_s

        def datashade_bounds
          unless @xlim && @ylim
            b = @client.send(:bounds, @source, **@args)
            return nil unless b

            @xlim ||= b[0]
            @ylim ||= b[1]
          end
          { xmin: @xlim[0], xmax: @xlim[1], ymin: @ylim[0], ymax: @ylim[1] }
        end

        def datashade_counts(xlim:, ylim:, width:, height:)
          @client.density(@source, **@args, xlim: xlim, ylim: ylim, width: width, height: height).counts
        end
      end

      private

      def utc(con)
        begin
          con.query("SET TimeZone = 'UTC'")
        rescue StandardError
          nil # without the ICU extension there is no time zone setting to change
        end
        con
      end

      # A column (or a dotted table) name as a quoted identifier.
      def ident(name, dotted: false)
        s = name.to_s
        raise InvalidDataError, "invalid identifier #{s[0, 80].inspect}" if s.empty? || s.length > 255 || s.match?(/[[:cntrl:]]/)

        parts = dotted ? s.split(".", -1) : [s]
        raise InvalidDataError, "invalid identifier #{s[0, 80].inspect}" if parts.any?(&:empty?)

        parts.map { |p| %("#{p.gsub('"', '""')}") }.join(".")
      end

      # [sql, binds] for FROM: files go through a reader with the path as a parameter.
      def relation(src)
        case src
        when Hash
          raise InvalidDataError, "source Hash takes one of parquet:, csv:, json:, table:" unless src.size == 1

          kind, val = src.first
          case kind.to_sym
          when :parquet then ["read_parquet(?)", [val.to_s]]
          when :csv then ["read_csv_auto(?)", [val.to_s]]
          when :json then ["read_json_auto(?)", [val.to_s]]
          when :table then [ident(val, dotted: true), []]
          else raise InvalidDataError, "source Hash takes one of parquet:, csv:, json:, table:"
          end
        when Symbol then [ident(src, dotted: true), []]
        when String
          ext = src[/\.([a-z]+)(?:\.(?:gz|zst))?\z/i, 1]&.downcase
          if READERS.key?(ext) || src.match?(%r{[/\\*]|://})
            ["#{READERS.fetch(ext, 'read_parquet')}(?)", [src]]
          else
            [ident(src, dotted: true), []]
          end
        else
          raise InvalidDataError, "source must be a file path, table name, or { parquet: | csv: | json: | table: }"
        end
      end

      # where: { col => value | Array | Range | nil }, ["sql with ?", *binds], or a SQL String.
      def where_clause(where)
        case where
        when nil then [nil, []]
        when String then ["(#{where})", []]
        when Array
          raise InvalidDataError, "where: Array must be [sql, *binds]" unless where.first.is_a?(String)

          ["(#{where.first})", where.drop(1)]
        when Hash
          sql = []
          binds = []
          where.each do |col, val|
            c = ident(col)
            case val
            when nil then sql << "#{c} IS NULL"
            when Array
              raise InvalidDataError, "where: #{col} list is empty" if val.empty?

              sql << "#{c} IN (#{(['?'] * val.length).join(', ')})"
              binds.concat(val)
            when Range
              if val.begin
                sql << "#{c} >= ?"
                binds << val.begin
              end
              if val.end
                sql << "#{c} #{val.exclude_end? ? '<' : '<='} ?"
                binds << val.end
              end
            else
              sql << "#{c} = ?"
              binds << val
            end
          end
          sql.empty? ? [nil, []] : ["(#{sql.join(' AND ')})", binds]
        else
          raise InvalidDataError, "where: must be a Hash, [sql, *binds] or a SQL String"
        end
      end

      def bucket_series(rows, label, agg, pixels, t0, step, to_x)
        empty = %i[count sum].include?(agg) ? 0.0 : Float::NAN
        y = Array.new(pixels, empty)
        count = Array.new(pixels, 0)
        env = %i[avg max min].include?(agg)
        low = env ? Array.new(pixels, Float::NAN) : nil
        high = env ? Array.new(pixels, Float::NAN) : nil
        rows.each do |b, _k, n, val, lo, hi|
          i = b.to_i
          next if i.negative? || i >= pixels

          count[i] = n.to_i
          y[i] = val.nil? ? empty : val.to_f
          next unless env

          low[i] = lo.to_f
          high[i] = hi.to_f
        end
        x = Array.new(pixels) { |i| to_x.call(t0 + i * step) }
        Series.new(label: label, x: x, y: y, low: low, high: high, count: count, interval: step)
      end

      # Up to four points per pixel column (first, min, max, last), in time order; count holds
      # the rows behind each column.
      def m4_series(rows, label, step, to_x)
        x = []
        y = []
        count = []
        rows.each do |_b, _k, n, tf, vf, tl, vl, tmin, vmin, tmax, vmax|
          pts = [[tf, vf], [tmin, vmin], [tmax, vmax], [tl, vl]].uniq.sort_by(&:first)
          pts.each do |t, v|
            x << to_x.call(t)
            y << v.to_f
          end
          count << n.to_i
        end
        Series.new(label: label, x: x, y: y, low: nil, high: nil, count: count, interval: step)
      end

      def bounds(source, x_field:, y_field:, where:)
        xc = ident(x_field)
        yc = ident(y_field)
        src_sql, src_binds = relation(source)
        w_sql, w_binds = where_clause(where)
        row = query("SELECT min(#{xc}), max(#{xc}), min(#{yc}), max(#{yc}) FROM #{src_sql} " \
                    "WHERE #{xc} IS NOT NULL AND #{yc} IS NOT NULL#{w_sql && " AND #{w_sql}"}", *src_binds, *w_binds).first
        return nil if row.nil? || row.first.nil?

        [pad(row[0].to_f, row[1].to_f), pad(row[2].to_f, row[3].to_f)]
      end

      def pad(lo, hi)
        hi == lo ? [lo - 0.5, hi + 0.5] : [lo, hi + (hi - lo) * 1e-9]
      end
    end
  end
end
