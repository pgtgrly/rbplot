# frozen_string_literal: true

require_relative "base"

module Rbplot
  module Artist
    # Node-link graph with a deterministic Fruchterman-Reingold layout, community
    # colouring (label propagation) and node size by degree (see Axes#network).
    class NetworkSeries < Base
      attr_reader :nodes, :edges, :positions, :communities, :directed

      def initialize(edges, nodes: nil, directed: false, layout: :force, iterations: 250, seed: 7,
                     palette:, node_color: nil, node_size: :degree, labels: :auto, edge_color: nil,
                     label: nil, zorder: 3, alpha: 1.0)
        super(zorder: zorder, alpha: alpha, label: label)
        @edges = normalize_edges(edges)
        @nodes = (Array(nodes).map(&:to_s) + @edges.flat_map { |a, b, _| [a, b] }).uniq
        raise InvalidDataError, "network needs at least one edge or node" if @nodes.empty?

        @directed = directed
        @index = @nodes.each_with_index.to_h
        @degree = Hash.new(0)
        @edges.each { |a, b, _| @degree[a] += 1; @degree[b] += 1 }
        @communities = label_propagation(seed)
        comm_ids = @communities.values.tally.sort_by { |c, n| [-n, c.to_s] }.map(&:first)
        @node_colors = @nodes.to_h do |n|
          [n, node_color ? Color.resolve(node_color) : palette[comm_ids.index(@communities[n]) % palette.length]]
        end
        @node_size = node_size
        @labels = labels
        @edge_color = edge_color
        @positions = layout == :circle ? circle_layout : force_layout(iterations, seed)
      end

      def data_bounds
        { xmin: -0.06, xmax: 1.06, ymin: -0.06, ymax: 1.06 }
      end

      def legend_entries
        []
      end

      def radius(node)
        return @node_size.to_f if @node_size.is_a?(Numeric)

        max = [@degree.values.max || 1, 1].max
        3.0 + 8.0 * Math.sqrt(@degree[node].to_f / max)
      end

      def interactive_points(transform)
        @nodes.map do |n|
          px, py = transform.data_to_px(*@positions[n])
          [px.round(1), py.round(1), n, "#{@degree[n]} connection#{@degree[n] == 1 ? '' : 's'}"]
        end
      end

      def draw(renderer, transform)
        return unless @visible

        theme = renderer.figure&.theme
        edge_col = @edge_color || theme&.spine_color || "#a1a1aa"
        max_w = @edges.map { |e| e[2] }.max || 1.0
        @edges.each do |a, b, w|
          x1, y1 = transform.data_to_px(*@positions[a])
          x2, y2 = transform.data_to_px(*@positions[b])
          width = 0.6 + 1.8 * (w / max_w)
          if @directed
            len = Math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1))
            next if len < 1

            shrink = (radius(b) + 2) / len
            renderer.draw_arrow(x1, y1, x2 - (x2 - x1) * shrink, y2 - (y2 - y1) * shrink,
                                color: edge_col, stroke_width: width, alpha: 0.55)
          else
            renderer.draw_line(x1, y1, x2, y2, stroke: edge_col, stroke_width: width, alpha: 0.45)
          end
        end

        bg = theme&.figure_facecolor || "#ffffff"
        @nodes.each do |n|
          px, py = transform.data_to_px(*@positions[n])
          renderer.draw_marker(px, py, shape: :solid_circle, size: radius(n), color: @node_colors[n],
                                       edgecolor: bg, edgewidth: 1.2, alpha: @alpha,
                                       tooltip: "#{n}: #{@degree[n]} connections")
        end

        labelled = case @labels
                   when true then @nodes
                   when false, nil then []
                   else @nodes.sort_by { |n| [-@degree[n], n] }.first(@nodes.length <= 30 ? @nodes.length : 15)
                   end
        size = theme ? theme.tick_size : 10.0
        text_color = theme&.text_color || "#27272a"
        items = labelled.map do |n|
          px, py = transform.data_to_px(*@positions[n])
          { label: n, ax: px, ay: py, w: TextMetrics.width(n, size: size) + 2, h: size * 1.2, r: radius(n) }
        end
        obstacles = @nodes.map do |n|
          px, py = transform.data_to_px(*@positions[n])
          { x: px, y: py, r: radius(n) + 1 }
        end
        Layout::Repel.solve(items, bounds: transform.plot_box, obstacles: obstacles).each do |lab|
          if lab[:leader_from] && lab[:leader_to]
            renderer.draw_line(*lab[:leader_from], *lab[:leader_to], stroke: text_color, stroke_width: 0.5, alpha: 0.5)
          end
          renderer.draw_text(lab[:lx], lab[:ly], lab[:label], color: text_color, size: size, anchor: :middle, baseline: :central)
        end
      end

      private

      def normalize_edges(edges)
        list = if edges.is_a?(Hash)
                 edges.flat_map { |a, targets| Array(targets).map { |b| [a, b] } }
               else
                 Data.to_array(edges).map { |e| e.is_a?(Hash) ? [e[:source] || e["source"], e[:target] || e["target"], e[:weight] || e["weight"]] : e }
               end
        list.map { |a, b, w| [a.to_s, b.to_s, (w || 1).to_f] }.reject { |a, b, _| a.empty? || b.empty? }
      end

      def neighbours
        @neighbours ||= begin
          h = Hash.new { |hash, k| hash[k] = [] }
          @edges.each { |a, b, w| h[a] << [b, w]; h[b] << [a, w] }
          h
        end
      end

      # Weighted label propagation, deterministic for a given seed.
      def label_propagation(seed)
        labels = @nodes.to_h { |n| [n, n] }
        rng = Random.new(seed)
        30.times do
          changed = false
          @nodes.shuffle(random: rng).each do |n|
            votes = Hash.new(0.0)
            neighbours[n].each { |m, w| votes[labels[m]] += w }
            next if votes.empty?

            top = votes.values.max
            tied = votes.select { |_, v| v >= top - 1e-12 }.keys
            # Keep the current label when it is among the leaders; otherwise break ties randomly.
            best = tied.include?(labels[n]) ? labels[n] : tied.sort[rng.rand(tied.length)]
            next if best == labels[n]

            labels[n] = best
            changed = true
          end
          break unless changed
        end
        labels
      end

      def circle_layout
        n = @nodes.length
        @nodes.each_with_index.to_h do |node, i|
          a = 2 * Math::PI * i / n
          [node, [0.5 + 0.45 * Math.cos(a), 0.5 + 0.45 * Math.sin(a)]]
        end
      end

      # Uses only IEEE-exact operations (+ - * / sqrt) so the layout, which amplifies
      # last-bit differences over its iterations, is identical on every libm.
      def force_layout(iterations, seed)
        n = @nodes.length
        return { @nodes.first => [0.5, 0.5] } if n == 1

        rng = Random.new(seed)
        pos = Array.new(n) { [rng.rand, rng.rand] }
        k = Math.sqrt(1.0 / n)
        temp = 0.1
        edge_idx = @edges.map { |a, b, _| [@index[a], @index[b]] }
        if Native.enabled?
          pos = Native.force_layout(pos, edge_idx, k, iterations.to_i.clamp(10, 2000))
          return normalize_layout(pos)
        end

        iterations.to_i.clamp(10, 2000).times do
          disp = Array.new(n) { [0.0, 0.0] }
          n.times do |i|
            xi, yi = pos[i]
            ((i + 1)...n).each do |j|
              dx = xi - pos[j][0]
              dy = yi - pos[j][1]
              d2 = dx * dx + dy * dy + 1e-9
              f = k * k / d2
              disp[i][0] += dx * f
              disp[i][1] += dy * f
              disp[j][0] -= dx * f
              disp[j][1] -= dy * f
            end
          end
          edge_idx.each do |i, j|
            dx = pos[i][0] - pos[j][0]
            dy = pos[i][1] - pos[j][1]
            d = Math.sqrt(dx * dx + dy * dy) + 1e-9
            f = d / k
            disp[i][0] -= dx * f
            disp[i][1] -= dy * f
            disp[j][0] += dx * f
            disp[j][1] += dy * f
          end
          n.times do |i|
            # gentle pull to the centre keeps disconnected parts on canvas
            disp[i][0] += (0.5 - pos[i][0]) * 0.05
            disp[i][1] += (0.5 - pos[i][1]) * 0.05
            d = Math.sqrt(disp[i][0] * disp[i][0] + disp[i][1] * disp[i][1]) + 1e-9
            step = [d, temp].min / d
            pos[i][0] += disp[i][0] * step
            pos[i][1] += disp[i][1] * step
          end
          temp *= 0.985
        end
        normalize_layout(pos)
      end

      def normalize_layout(pos)
        xs = pos.map(&:first)
        ys = pos.map(&:last)
        sx = [xs.max - xs.min, 1e-9].max
        sy = [ys.max - ys.min, 1e-9].max
        scale = [sx, sy].max
        ox = (scale - sx) / 2
        oy = (scale - sy) / 2
        @nodes.each_with_index.to_h { |node, i| [node, [(pos[i][0] - xs.min + ox) / scale, (pos[i][1] - ys.min + oy) / scale]] }
      end
    end
  end
end
