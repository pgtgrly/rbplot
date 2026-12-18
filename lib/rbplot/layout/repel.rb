# frozen_string_literal: true

module Rbplot
  module Layout
    # Deterministic pure-Ruby 2D force-directed label placement solver inspired by R's `ggrepel`.
    # Eliminates overlapping scatter point labels and callout annotations using:
    # - Golden-angle deterministic initialization (zero symmetry deadlock)
    # - Pairwise AABB label-label overlap repulsion
    # - Point-obstacle circle-box repulsion (keeps labels off neighboring data markers)
    # - Hookean spring attraction to each label's anchor point
    # - Strict plot-box clamping + crisp leader-line endpoint computation
    module Repel
      GOLDEN_ANGLE = 2.399963229728653 # radians (~137.5 deg)

      module_function

      # Solves non-overlapping 2D label positions within `bounds` (`{ x:, y:, width:, height: }`).
      #
      # @param items [Array<Hash>] Each item: `{ label:, ax:, ay:, w:, h:, color:, r: 4.5 }`
      # @param bounds [Hash] Plot bounding box `{ x:, y:, width:, height: }`
      # @param obstacles [Array<Hash>] Optional point obstacles `{ x:, y:, r: }`
      # @param iterations [Integer] Physics iterations (default: 90)
      # @param padding [Float] Minimum whitespace gap between label boxes in px (default: 4.0)
      # @return [Array<Hash>] Resolved labels with `:lx, :ly, :x0, :y0, :x1, :y1, :displaced, :leader_from, :leader_to`
      def solve(items, bounds:, obstacles: [], iterations: 90, padding: 4.0)
        return [] if items.nil? || items.empty?

        bx0 = bounds[:x].to_f + 4.0
        by0 = bounds[:y].to_f + 4.0
        bx1 = bounds[:x].to_f + bounds[:width].to_f - 4.0
        by1 = bounds[:y].to_f + bounds[:height].to_f - 4.0

        nodes = items.each_with_index.map do |it, idx|
          ax = it[:ax].to_f
          ay = it[:ay].to_f
          w = [it[:w].to_f, 12.0].max
          h = [it[:h].to_f, 10.0].max
          r = (it[:r] || 4.5).to_f
          ang = idx * GOLDEN_ANGLE - Math::PI / 2.0
          init_dist = r + (h * 0.5) + 6.5
          ux, uy = unit(ang)
          lx = clamp(ax + ux * (init_dist + w * 0.28), bx0 + w * 0.5, bx1 - w * 0.5)
          ly = clamp(ay + uy * init_dist, by0 + h * 0.5, by1 - h * 0.5)
          {
            label: it[:label].to_s,
            color: it[:color],
            ax: ax,
            ay: ay,
            r: r,
            w: w,
            h: h,
            lx: lx,
            ly: ly
          }
        end

        n = nodes.length
        pad_x = padding.to_f
        pad_y = padding.to_f

        # Phase 1: Joint spring + label-label + point-obstacle relaxation with annealing
        iterations.times do |iter|
          cool = 1.0 - (iter.to_f / iterations) * 0.55
          fx = Array.new(n, 0.0)
          fy = Array.new(n, 0.0)

          # 1) Label-Label AABB repulsion
          (0...n).each do |i|
            ni = nodes[i]
            ((i + 1)...n).each do |j|
              nj = nodes[j]
              dx = ni[:lx] - nj[:lx]
              dy = ni[:ly] - nj[:ly]
              min_dx = (ni[:w] + nj[:w]) * 0.5 + pad_x
              min_dy = (ni[:h] + nj[:h]) * 0.5 + pad_y
              ox = min_dx - dx.abs
              oy = min_dy - dy.abs
              next unless ox > 0.0 && oy > 0.0

              if dx.abs < 1e-4 && dy.abs < 1e-4
                ang = (i + j) * GOLDEN_ANGLE
                dx, dy = unit(ang)
              end

              if oy < ox * 1.35
                sy = dy >= 0.0 ? 1.0 : -1.0
                push = (oy * 0.58 + 0.8) * cool
                fy[i] += sy * push
                fy[j] -= sy * push
                sx = dx >= 0.0 ? 1.0 : -1.0
                fx[i] += sx * push * 0.22
                fx[j] -= sx * push * 0.22
              else
                sx = dx >= 0.0 ? 1.0 : -1.0
                push = (ox * 0.58 + 0.8) * cool
                fx[i] += sx * push
                fx[j] -= sx * push
                sy = dy >= 0.0 ? 1.0 : -1.0
                fy[i] += sy * push * 0.22
                fy[j] -= sy * push * 0.22
              end
            end
          end

          # 2) Label-Obstacle point repulsion
          unless obstacles.empty?
            nodes.each_with_index do |ni, i|
              hw = ni[:w] * 0.5 + 3.0
              hh = ni[:h] * 0.5 + 3.0
              obstacles.each do |obs|
                ox_pt = obs[:x].to_f
                oy_pt = obs[:y].to_f
                orad = (obs[:r] || 4.5).to_f
                dx = ni[:lx] - ox_pt
                dy = ni[:ly] - oy_pt
                pen_x = (hw + orad) - dx.abs
                pen_y = (hh + orad) - dy.abs
                next unless pen_x > 0.0 && pen_y > 0.0

                dist = Math.sqrt(dx * dx + dy * dy)
                if dist < 1e-4
                  ang = i * GOLDEN_ANGLE
                  dx, dy = unit(ang)
                  dist = 1.0
                end
                push = ([pen_x, pen_y].min * 0.65 + 1.0) * cool
                fx[i] += (dx / dist) * push
                fy[i] += (dy / dist) * push
              end
            end
          end

          # 3) Gentle spring toward parent anchor
          nodes.each_with_index do |ni, i|
            dx = ni[:ax] - ni[:lx]
            dy = ni[:ay] - ni[:ly]
            dist = Math.sqrt(dx * dx + dy * dy)
            ideal = ni[:r] + ni[:h] * 0.5 + 8.0
            if dist > ideal
              pull = [0.07 * (dist - ideal), 3.0].min * cool
              fx[i] += (dx / dist) * pull
              fy[i] += (dy / dist) * pull
            end
          end

          # Apply bounded displacement and clamp strictly to plot_box
          nodes.each_with_index do |ni, i|
            ni[:lx] = clamp(ni[:lx] + clamp(fx[i], -14.0, 14.0), bx0 + ni[:w] * 0.5, bx1 - ni[:w] * 0.5)
            ni[:ly] = clamp(ni[:ly] + clamp(fy[i], -14.0, 14.0), by0 + ni[:h] * 0.5, by1 - ni[:h] * 0.5)
          end
        end

        # Phase 2: Pure overlap-elimination polish pass (guarantees zero label-label collisions when area permits)
        30.times do
          any_overlap = false
          (0...n).each do |i|
            ni = nodes[i]
            ((i + 1)...n).each do |j|
              nj = nodes[j]
              dx = ni[:lx] - nj[:lx]
              dy = ni[:ly] - nj[:ly]
              min_dx = (ni[:w] + nj[:w]) * 0.5 + pad_x * 0.8
              min_dy = (ni[:h] + nj[:h]) * 0.5 + pad_y * 0.8
              ox = min_dx - dx.abs
              oy = min_dy - dy.abs
              next unless ox > 0.0 && oy > 0.0

              any_overlap = true
              if oy <= ox
                sy = dy >= 0.0 ? 1.0 : -1.0
                shift = oy * 0.52 + 0.5
                ni[:ly] = clamp(ni[:ly] + sy * shift, by0 + ni[:h] * 0.5, by1 - ni[:h] * 0.5)
                nj[:ly] = clamp(nj[:ly] - sy * shift, by0 + nj[:h] * 0.5, by1 - nj[:h] * 0.5)
              else
                sx = dx >= 0.0 ? 1.0 : -1.0
                shift = ox * 0.52 + 0.5
                ni[:lx] = clamp(ni[:lx] + sx * shift, bx0 + ni[:w] * 0.5, bx1 - ni[:w] * 0.5)
                nj[:lx] = clamp(nj[:lx] - sx * shift, bx0 + nj[:w] * 0.5, bx1 - nj[:w] * 0.5)
              end
            end
          end
          break unless any_overlap
        end

        # Compute final boxes and leader-line endpoints
        nodes.map do |ni|
          x0 = ni[:lx] - ni[:w] * 0.5
          y0 = ni[:ly] - ni[:h] * 0.5
          x1 = ni[:lx] + ni[:w] * 0.5
          y1 = ni[:ly] + ni[:h] * 0.5

          # Nearest point on label rectangle to the data anchor
          ex = clamp(ni[:ax], x0, x1)
          ey = clamp(ni[:ay], y0, y1)
          dx = ex - ni[:ax]
          dy = ey - ni[:ay]
          edge_dist = Math.sqrt(dx * dx + dy * dy)
          displaced = edge_dist >= 6.5

          leader_from = nil
          leader_to = nil
          if displaced && edge_dist > 1e-3
            start_pad = ni[:r] + 2.2
            if edge_dist > start_pad + 2.0
              ux = dx / edge_dist
              uy = dy / edge_dist
              leader_from = [ni[:ax] + ux * start_pad, ni[:ay] + uy * start_pad]
              leader_to = [ex - ux * 1.5, ey - uy * 1.5]
            end
          end

          ni.merge(
            x0: x0, y0: y0, x1: x1, y1: y1,
            displaced: displaced,
            leader_from: leader_from,
            leader_to: leader_to
          )
        end
      end

      # Unit vector for an angle, rounded so libm differences in the last bit
      # (cos/sin vary between glibc releases) cannot steer the iteration.
      def unit(ang)
        [Math.cos(ang).round(12), Math.sin(ang).round(12)]
      end

      def clamp(val, lo, hi)
        return (lo + hi) * 0.5 if lo > hi

        [[val, lo].max, hi].min
      end
    end
  end
end
