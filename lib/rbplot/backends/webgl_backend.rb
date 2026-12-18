# frozen_string_literal: true

require "json"
require_relative "svg_backend"
require_relative "tick_js"

module Rbplot
  module Backends
    # Interactive HTML widget that draws point and line series with WebGL2, for charts with
    # hundreds of thousands to millions of points (fig.to_webgl_html).
    #
    # Everything else (axes, ticks, labels, legend, other series) is the usual SVG, split
    # into a layer under the canvas (backgrounds, grid) and one above it. Data goes to the
    # browser at full resolution as Float32 buffers, relative to the centre of the view so
    # single precision keeps its accuracy. In the browser: wheel to zoom (Shift: x only,
    # Alt: y only), drag to pan, Shift+drag to zoom to a box, double-click or 0 to reset;
    # both axes re-tick as you go. Hovering shows the nearest point. Browsers without
    # WebGL2 get the same picture from Canvas 2D.
    #
    # Line dashes are drawn solid on the GPU; categorical and symlog axes stay in SVG.
    class WebglBackend < SvgBackend
      GPU_SCALES = [Scale::Linear, Scale::Log, Scale::DateTime].freeze
      SQUARE_MARKERS = %i[solid_square square].freeze

      attr_accessor :nonce
      # Live updates: { stream: "orders", window: 3600, max_points: 200_000 } (see Rbplot::Live).
      attr_accessor :live
      # Linked brushing group: Ctrl/Cmd-drag selects points, and widgets in the same group
      # highlight the same source rows.
      attr_accessor :link

      def begin_figure(width:, height:, background:, **rest)
        @page_background = background
        @under = []
        @below = []
        @layers = []
        @gl_areas = {}
        super
        # The figure background goes under the canvas.
        @under.concat(@elements.slice!(0..)) unless @elements.empty?
      end

      def with_group(css_class, &block)
        return super unless %w[rp-axes-bg rp-grid].include?(css_class)

        mark = @elements.length
        super
        @under.concat(@elements.slice!(mark..))
      end

      def with_clip(x, y, width, height, &block)
        super(x, y, width, height) do
          @clip_id = @elements.last[/url\(#([^)]+)\)/, 1]
          block.call
        end
        @clip_id = nil
      end

      # Series drawn before the first GPU layer of their plot area have a lower z-order:
      # in areas that end up with GPU layers they move under the canvas (with their clip).
      def with_series(**kwargs, &block)
        area = @plot_areas.length - 1
        before = @layers.length
        mark = @elements.length
        super
        return if @layers.length > before || @layers.any? { |l| l[:area] == area }

        (@below ||= []) << [area, mark, @elements.length, @clip_id]
      end

      # Map tiles make their plot area zoomable even without GPU layers, so the widget re-tiles.
      def draw_tiles(layer, box, view, transform = nil)
        super
        return unless transform.instance_of?(Axes::Transform)

        idx = @plot_areas.length - 1
        area = @plot_areas[idx]
        @gl_areas[idx] ||= area_info(transform) if area && same_box?(area, transform.plot_box)
      end

      def capture_gpu(series, transform)
        return false unless transform.instance_of?(Axes::Transform)
        return false unless GPU_SCALES.any? { |k| transform.xscale.instance_of?(k) } &&
                            GPU_SCALES.any? { |k| transform.yscale.instance_of?(k) }

        idx = @plot_areas.length - 1
        area = @plot_areas[idx]
        return false unless area && same_box?(area, transform.plot_box)

        info = (@gl_areas[idx] ||= area_info(transform))
        case series
        when Artist::ScatterSeries then capture_scatter(series, transform, idx, info)
        when Artist::Line2D then capture_line(series, transform, idx, info)
        else return false
        end
        true
      end

      def end_figure
        gpu_areas = @layers.map { |l| l[:area] }.uniq
        moved = []
        (@below || []).reverse_each do |area, from, to, clip|
          next unless gpu_areas.include?(area)

          moved.unshift([clip, @elements.slice!(from...to)])
        end
        moved.each do |clip, els|
          @under << (clip ? %(<g clip-path="url(##{clip})">) : "<g>")
          @under.concat(els)
          @under << "</g>"
        end
        main_uid = @uid
        main_elements = @elements
        @uid = "#{main_uid}-under"
        @elements = @under
        super
        @under_svg = @svg.sub("<svg ", %(<svg class="rp-under" aria-hidden="true" ))
        @uid = main_uid
        @elements = main_elements
        super
        @svg = @svg.sub("<svg ", %(<svg class="rp-over" ))
        @html = build_widget
      end

      def to_html
        @html || ""
      end

      def to_document
        t = figure.theme
        title = figure.accessible_title || figure.suptitle || figure.axes.first&.title || "Rbplot chart"
        <<~HTML
          <!DOCTYPE html>
          <html lang="en">
          <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1" />
            <title>#{esc(title)}</title>
            <style>body{margin:0;padding:24px;background:#{t.figure_facecolor};display:flex;justify-content:center;}</style>
          </head>
          <body>#{to_html}</body>
          </html>
        HTML
      end

      def save(path)
        yield if block_given?
        File.write(path, to_document)
        path
      end

      def view
        yield if block_given?
        to_html
      end

      # Number of points sent to the GPU (for tests and diagnostics).
      def gpu_point_count
        @layers.sum { |l| l[:n] }
      end

      private

      def same_box?(area, box)
        (area[:x] - box[:x].round(2)).abs < 0.01 && (area[:y] - box[:y].round(2)).abs < 0.01 &&
          (area[:width] - box[:width].round(2)).abs < 0.01
      end

      def scale_info(scale)
        case scale
        when Scale::Log then ["log", scale.base]
        when Scale::DateTime then ["datetime", nil]
        else ["linear", nil]
        end
      end

      def area_info(transform)
        xs, xb = scale_info(transform.xscale)
        ys, yb = scale_info(transform.yscale)
        tx0 = transform.xscale.transform(transform.xlim[0])
        tx1 = transform.xscale.transform(transform.xlim[1])
        ty0 = transform.yscale.transform(transform.ylim[0])
        ty1 = transform.yscale.transform(transform.ylim[1])
        { xscale: xs, yscale: ys, xbase: xb, ybase: yb, view: [tx0, tx1, ty0, ty1],
          origin: [(tx0 + tx1) / 2.0, (ty0 + ty1) / 2.0] }
      end

      def b64(packed)
        [packed].pack("m0")
      end

      def rgb_hex(hex)
        Color.hex_to_rgb(Color.resolve(hex)).map { |c| c.to_i.clamp(0, 255) }
      end

      # Valid points in transformed axis space, relative to the area origin.
      def collect(xs, ys, transform, info)
        ox, oy = info[:origin]
        xsc = transform.xscale
        ysc = transform.yscale
        out = []
        idx = []
        xs.each_with_index do |xv, i|
          yv = ys[i]
          next unless transform.valid_point?(xv, yv)

          out << (xsc.transform(xv) - ox) << (ysc.transform(yv) - oy)
          idx << i
        end
        [out, idx]
      end

      def capture_scatter(s, transform, area, info)
        flat, idx = collect(s.x, s.y, transform, info)
        n = idx.length
        return if n.zero?

        layer = { area: area, kind: "points", label: s.label&.to_s, n: n, xy: b64(flat.pack("e*")),
                  rows: @link ? b64(idx.pack("L<*")) : nil,
                  color: Color.resolve(s.color), alpha: s.alpha.to_f,
                  shape: SQUARE_MARKERS.include?(s.marker) ? "square" : "circle",
                  edge: s.edgecolor, edgew: s.edgecolor ? s.instance_variable_get(:@edgewidth).to_f : 0.0 }
        sizes = idx.map { |i| s.sizes[i] || s.sizes.first || 5.0 }
        sizes = sizes.map { |sz| [sz * 0.45, 1.5].max } if s.marker == :dot
        if sizes.uniq.length == 1
          layer[:size] = sizes.first
        else
          layer[:size] = sizes.max
          layer[:sizes] = b64(sizes.pack("e*"))
        end
        if s.cvalues || s.instance_variable_get(:@point_colors)
          layer[:rgba] = b64(point_colors(s, idx).pack("C*"))
        end
        @layers << layer
      end

      # Per-point RGB; colormapped values go through a 256-entry table.
      def point_colors(s, idx)
        if s.cvalues
          span = (s.vmax - s.vmin).abs < 1e-12 ? 1.0 : (s.vmax - s.vmin)
          lut = Array.new(256) { |k| rgb_hex(Color.colormap(s.cmap, k / 255.0)) }
          idx.flat_map do |i|
            c = s.cvalues[i]
            t = c.finite? ? ((c - s.vmin) / span).clamp(0.0, 1.0) : 0.0
            lut[(t * 255).round] + [255]
          end
        else
          cache = {}
          idx.flat_map { |i| (cache[s.point_color_at(i)] ||= rgb_hex(s.point_color_at(i))) + [255] }
        end
      end

      def capture_line(s, transform, area, info)
        segments = []
        current = []
        s.x.each_with_index do |xv, i|
          yv = s.y[i]
          if transform.valid_point?(xv, yv)
            current << [xv, yv, i]
          elsif !current.empty?
            segments << current
            current = []
          end
        end
        segments << current unless current.empty?
        return if segments.empty?

        unless s.linestyle == :none
          flat = []
          segs = []
          segments.each do |seg|
            next if seg.length < 2

            pts = s.step ? s.send(:expand_step, seg) : seg.map { |xv, yv, _| [xv, yv] }
            pts = Data.monotone_spline(pts) if s.smooth && !s.step && pts.length <= 5000
            xy, = collect(pts.map(&:first), pts.map(&:last), transform, info)
            segs << [flat.length / 2, xy.length / 2]
            flat.concat(xy)
          end
          unless segs.empty?
            @layers << { area: area, kind: "line", label: s.label&.to_s, n: flat.length / 2, xy: b64(flat.pack("e*")),
                         segs: segs, color: Color.resolve(s.color), alpha: s.alpha.to_f, width: s.linewidth }
          end
        end
        return unless s.marker

        pts = segments.flatten(1)
        flat, = collect(pts.map(&:first), pts.map { |p| p[1] }, transform, info)
        @layers << { area: area, kind: "points", label: s.label&.to_s, n: flat.length / 2, xy: b64(flat.pack("e*")),
                     color: Color.resolve(s.markercolor || s.color), alpha: s.alpha.to_f,
                     shape: SQUARE_MARKERS.include?(s.marker) ? "square" : "circle",
                     size: s.markersize || [4.0, s.linewidth * 2.0].max, edgew: 0.0 }
      end

      def build_widget
        t = figure.theme
        areas = @gl_areas.map do |idx, info|
          a = @plot_areas[idx]
          { index: idx, x: a[:x], y: a[:y], width: a[:width], height: a[:height] }.merge(info)
        end
        if t.adaptive?
          @layers.each do |l|
            l[:dark] = ADAPTIVE_COLOR_MAP.dig(l[:color].to_s.downcase, 2)
            l[:edge_dark] = ADAPTIVE_COLOR_MAP.dig(l[:edge].to_s.downcase, 2) if l[:edge]
          end
        end
        payload = { width: @width, height: @height, adaptive: t.adaptive?, areas: areas, layers: @layers.map(&:compact),
                    live: @live, link: @link }
        nonce_attr = @nonce ? %( nonce="#{esc(@nonce)}") : ""
        dark = Color.relative_luminance(t.figure_facecolor) < 0.25
        pill_bg = dark ? "rgba(15,17,23,0.96)" : "rgba(24,24,27,0.95)"
        label = figure.accessible_title || figure.suptitle || figure.axes.first&.title || "Interactive chart"
        bg = t.adaptive? ? "transparent" : (@page_background || t.figure_facecolor)
        <<~HTML
          <div class="rp-gl" id="#{@uid}-wrap"#{@live ? %( data-rbplot-live="#{esc(@live[:stream])}") : ""} tabindex="0" role="application" aria-roledescription="zoomable chart" aria-label="#{esc(label)}. Scroll or press plus and minus to zoom, drag or use arrow keys to pan, 0 to reset." style="position:relative;display:block;width:100%;max-width:#{fmt(@width)}px;background:#{esc(bg)};font-family:#{esc(t.font_family)};outline-offset:3px;touch-action:none;user-select:none;">
            <style#{nonce_attr}>
              ##{@uid}-wrap svg{display:block;width:100%;height:auto;}
              ##{@uid}-wrap svg.rp-over{position:absolute;left:0;top:0;z-index:2;}
              ##{@uid}-wrap canvas{position:absolute;z-index:1;pointer-events:none;}
              ##{@uid}-wrap .rp-gl-tip{position:absolute;z-index:4;display:none;pointer-events:none;padding:6px 10px;border-radius:6px;background:#{pill_bg};color:#faf9f6;font-size:11.5px;line-height:1.4;font-variant-numeric:tabular-nums;white-space:nowrap;box-shadow:0 4px 14px rgba(0,0,0,0.22);}
              ##{@uid}-wrap .rp-gl-bar{position:absolute;top:8px;right:10px;z-index:5;display:flex;gap:6px;align-items:center;}
              ##{@uid}-wrap .rp-gl-bar span{font-size:11px;font-variant-numeric:tabular-nums;padding:2px 8px;border-radius:4px;background:#{pill_bg};color:#faf9f6;display:none;}
              ##{@uid}-wrap .rp-gl-bar button{display:none;font:inherit;font-size:11px;padding:2px 8px;border-radius:5px;border:1px solid rgba(127,127,127,0.45);background:transparent;color:inherit;cursor:pointer;}
              ##{@uid}-wrap .rp-gl-box{position:absolute;z-index:3;display:none;border:1px solid #{t.color_at(0)};background:#{t.color_at(0)}22;pointer-events:none;}
              ##{@uid}-wrap:focus-visible{outline:2px solid #{t.color_at(0)};border-radius:6px;}
            </style>
            #{@under_svg}
            #{@svg}
            <div class="rp-gl-box"></div>
            <div class="rp-gl-tip"></div>
            <div class="rp-gl-bar"><span class="rp-gl-read"></span><button type="button" class="rp-gl-reset">Reset</button></div>
            <script#{nonce_attr}>
            (function(){
              var wrap = document.getElementById("#{@uid}-wrap");
              if (!wrap) return;
              var P = #{Rbplot.script_json(payload)};
              var RP_LOCALE = "#{NumberFormat.bcp47}";
              #{WEBGL_JS}
            })();
            </script>
          </div>
        HTML
      end

      WEBGL_JS = <<~'JS'.sub("#TICKS#", TICK_JS).freeze
        var MONTHS = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
        #TICKS#
        var over = wrap.querySelector("svg.rp-over"), under = wrap.querySelector("svg.rp-under");
        var tip = wrap.querySelector(".rp-gl-tip"), read = wrap.querySelector(".rp-gl-read");
        var resetBtn = wrap.querySelector(".rp-gl-reset"), boxEl = wrap.querySelector(".rp-gl-box");
        var NS = "http://www.w3.org/2000/svg";
        var dpr = Math.max(1, window.devicePixelRatio || 1);

        function bytes(s) { var b = atob(s), n = b.length, u = new Uint8Array(n); for (var i = 0; i < n; i++) u[i] = b.charCodeAt(i); return u; }
        function f32(s) { return new Float32Array(bytes(s).buffer); }
        function hexRgb(h) { h = h.replace("#", ""); return [parseInt(h.slice(0, 2), 16) / 255, parseInt(h.slice(2, 4), 16) / 255, parseInt(h.slice(4, 6), 16) / 255]; }

        // ---------------------------------------------------------------- areas and layers
        var areas = P.areas.map(function(a) {
          a.base = a.view.slice();
          a.cur = a.view.slice();
          a.follow = !!P.live;
          a.layers = [];
          var c = document.createElement("canvas");
          c.style.left = (a.x / P.width * 100) + "%";
          c.style.top = (a.y / P.height * 100) + "%";
          c.style.width = (a.width / P.width * 100) + "%";
          c.style.height = (a.height / P.height * 100) + "%";
          wrap.insertBefore(c, over);
          a.canvas = c;
          return a;
        });
        var byIndex = {};
        areas.forEach(function(a) { byIndex[a.index] = a; });
        P.layers.forEach(function(L) {
          var a = byIndex[L.area];
          if (!a) return;
          L.xyArr = f32(L.xy);
          L.rgbaArr = L.rgba ? bytes(L.rgba) : null;
          L.sizeArr = L.sizes ? f32(L.sizes) : null;
          a.layers.push(L);
        });

        // Adaptive themes: follow the page's light/dark state like the SVG's CSS does
        // (nearest data-theme or .dark/.light, then the system preference).
        function isDark() {
          for (var el = wrap; el && el.getAttribute; el = el.parentNode) {
            var t = el.getAttribute("data-theme");
            if (t === "dark" || (el.classList && el.classList.contains("dark"))) return true;
            if (t === "light" || (el.classList && el.classList.contains("light"))) return false;
          }
          return !!(window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches);
        }
        function applyScheme() {
          var dark = P.adaptive && isDark();
          P.layers.forEach(function(L) {
            L.cur = dark && L.dark ? L.dark : L.color;
            L.rgb = hexRgb(L.cur);
            var e = dark && L.edge_dark ? L.edge_dark : L.edge;
            L.edgeRgb = e ? hexRgb(e) : null;
          });
        }
        applyScheme();
        if (P.adaptive) {
          var rescheme = function() { applyScheme(); if (typeof schedule === "function") schedule(); };
          if (window.matchMedia) {
            var mq = window.matchMedia("(prefers-color-scheme: dark)");
            if (mq.addEventListener) mq.addEventListener("change", rescheme);
          }
          if (window.MutationObserver) {
            var mo = new MutationObserver(rescheme);
            [document.documentElement, document.body].forEach(function(n) { if (n) mo.observe(n, { attributes: true, attributeFilter: ["class", "data-theme"] }); });
          }
        }

        // ---------------------------------------------------------------- WebGL2
        var VS_POINTS = "#version 300 es\n" +
          "in vec2 a_pos; in vec4 a_rgba; in float a_size; in float a_sel;\n" +
          "uniform vec4 u_view; uniform float u_dpr; uniform float u_size; uniform float u_usesize; uniform float u_usecolor; uniform vec3 u_rgb;\n" +
          "out vec3 v_rgb; out float v_px; out float v_r; out float v_sel;\n" +
          "void main(){ vec2 n = vec2((a_pos.x - u_view.x) / (u_view.y - u_view.x), (a_pos.y - u_view.z) / (u_view.w - u_view.z));\n" +
          " gl_Position = vec4(n * 2.0 - 1.0, 0.0, 1.0); float r = (u_usesize > 0.5 ? a_size : u_size) * u_dpr;\n" +
          " v_r = r; v_px = 2.0 * r + 2.0; gl_PointSize = v_px; v_rgb = u_usecolor > 0.5 ? a_rgba.rgb : u_rgb; v_sel = a_sel; }";
        var FS_POINTS = "#version 300 es\nprecision highp float;\n" +
          "in vec3 v_rgb; in float v_px; in float v_r; in float v_sel; uniform float u_alpha; uniform float u_square; uniform vec3 u_edge; uniform float u_edgew;\n" +
          "out vec4 o;\n" +
          "void main(){ vec2 p = (gl_PointCoord - 0.5) * v_px; float d = u_square > 0.5 ? max(abs(p.x), abs(p.y)) : length(p);\n" +
          " float cov = clamp(v_r - d + 0.5, 0.0, 1.0); if (cov <= 0.0) discard; vec3 c = v_rgb;\n" +
          " if (u_edgew > 0.0) c = mix(c, u_edge, clamp(d - (v_r - u_edgew) + 0.5, 0.0, 1.0));\n" +
          " float a = cov * u_alpha * (v_sel > 0.5 ? 1.0 : 0.12); if (v_sel > 1.5) a = cov * max(u_alpha, 0.85); o = vec4(c * a, a); }";
        var VS_LINES = "#version 300 es\n" +
          "in vec2 a_corner; in vec2 a_p0; in vec2 a_p1;\n" +
          "uniform vec4 u_view; uniform vec2 u_res; uniform float u_width; out float v_d;\n" +
          "void main(){ vec2 lo = vec2(u_view.x, u_view.z), span = vec2(u_view.y - u_view.x, u_view.w - u_view.z);\n" +
          " vec2 s0 = (a_p0 - lo) / span * u_res, s1 = (a_p1 - lo) / span * u_res; vec2 dir = s1 - s0; float len = length(dir);\n" +
          " vec2 t = len > 1e-6 ? dir / len : vec2(1.0, 0.0); vec2 nrm = vec2(-t.y, t.x); float hw = u_width * 0.5 + 1.0;\n" +
          " vec2 p = mix(s0, s1, a_corner.x) + t * (a_corner.x * 2.0 - 1.0) * u_width * 0.5 + nrm * a_corner.y * hw;\n" +
          " v_d = a_corner.y * hw; gl_Position = vec4(p / u_res * 2.0 - 1.0, 0.0, 1.0); }";
        var FS_LINES = "#version 300 es\nprecision highp float;\n" +
          "in float v_d; uniform vec3 u_rgb; uniform float u_alpha; uniform float u_width; out vec4 o;\n" +
          "void main(){ float cov = clamp(u_width * 0.5 + 0.5 - abs(v_d), 0.0, 1.0); float a = cov * u_alpha; o = vec4(u_rgb * a, a); }";

        function compile(gl, vs, fs) {
          function sh(type, src) {
            var s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s);
            if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s));
            return s;
          }
          var p = gl.createProgram();
          gl.attachShader(p, sh(gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fs));
          gl.linkProgram(p);
          if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
          var u = {}, n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS);
          for (var i = 0; i < n; i++) { var name = gl.getActiveUniform(p, i).name; u[name] = gl.getUniformLocation(p, name); }
          return { p: p, u: u, a: function(name) { return gl.getAttribLocation(p, name); } };
        }

        function setupGL(a) {
          var gl = null;
          try { gl = a.canvas.getContext("webgl2", { premultipliedAlpha: true, antialias: false, alpha: true }); } catch (e) { gl = null; }
          if (!gl) return false;
          try {
            a.gl = gl;
            a.progP = compile(gl, VS_POINTS, FS_POINTS);
            a.progL = compile(gl, VS_LINES, FS_LINES);
          } catch (e) {
            if (window.console) console.warn("rbplot: WebGL2 unavailable, using Canvas 2D (" + e.message + ")");
            a.gl = null;
            var fresh = a.canvas.cloneNode(false);
            a.canvas.parentNode.replaceChild(fresh, a.canvas);
            a.canvas = fresh;
            return false;
          }
          a.corner = gl.createBuffer();
          gl.bindBuffer(gl.ARRAY_BUFFER, a.corner);
          gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, -1, 0, 1, 1, -1, 1, 1]), gl.STATIC_DRAW);
          a.layers.forEach(function(L) {
            L.buf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, L.buf); gl.bufferData(gl.ARRAY_BUFFER, L.xyArr, gl.STATIC_DRAW);
            if (L.rgbaArr) { L.cbuf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, L.cbuf); gl.bufferData(gl.ARRAY_BUFFER, L.rgbaArr, gl.STATIC_DRAW); }
            if (L.sizeArr) { L.sbuf = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, L.sbuf); gl.bufferData(gl.ARRAY_BUFFER, L.sizeArr, gl.STATIC_DRAW); }
          });
          return true;
        }

        function rel(a) { return [a.cur[0] - a.origin[0], a.cur[1] - a.origin[0], a.cur[2] - a.origin[1], a.cur[3] - a.origin[1]]; }

        function drawGL(a) {
          var gl = a.gl, v = rel(a);
          gl.viewport(0, 0, a.canvas.width, a.canvas.height);
          gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
          gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
          a.layers.forEach(function(L) {
            if (L.hidden) return;
            if (L.kind === "line") {
              var q = a.progL; gl.useProgram(q.p);
              gl.uniform4f(q.u.u_view, v[0], v[1], v[2], v[3]);
              gl.uniform2f(q.u.u_res, a.canvas.width, a.canvas.height);
              gl.uniform1f(q.u.u_width, Math.max(1, L.width * dpr * a.scale));
              gl.uniform3f(q.u.u_rgb, L.rgb[0], L.rgb[1], L.rgb[2]);
              gl.uniform1f(q.u.u_alpha, L.alpha);
              var ac = q.a("a_corner"), a0 = q.a("a_p0"), a1 = q.a("a_p1");
              gl.bindBuffer(gl.ARRAY_BUFFER, a.corner); gl.enableVertexAttribArray(ac); gl.vertexAttribPointer(ac, 2, gl.FLOAT, false, 0, 0); gl.vertexAttribDivisor(ac, 0);
              gl.bindBuffer(gl.ARRAY_BUFFER, L.buf);
              gl.enableVertexAttribArray(a0); gl.enableVertexAttribArray(a1);
              gl.vertexAttribDivisor(a0, 1); gl.vertexAttribDivisor(a1, 1);
              L.segs.forEach(function(sg) {
                if (sg[1] < 2) return;
                gl.vertexAttribPointer(a0, 2, gl.FLOAT, false, 8, sg[0] * 8);
                gl.vertexAttribPointer(a1, 2, gl.FLOAT, false, 8, sg[0] * 8 + 8);
                gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, sg[1] - 1);
              });
              gl.vertexAttribDivisor(a0, 0); gl.vertexAttribDivisor(a1, 0);
              gl.disableVertexAttribArray(a0); gl.disableVertexAttribArray(a1); gl.disableVertexAttribArray(ac);
            } else {
              var p = a.progP; gl.useProgram(p.p);
              gl.uniform4f(p.u.u_view, v[0], v[1], v[2], v[3]);
              gl.uniform1f(p.u.u_dpr, dpr * a.scale);
              gl.uniform1f(p.u.u_size, L.size);
              gl.uniform1f(p.u.u_usesize, L.sbuf ? 1 : 0);
              gl.uniform1f(p.u.u_usecolor, L.cbuf ? 1 : 0);
              gl.uniform3f(p.u.u_rgb, L.rgb[0], L.rgb[1], L.rgb[2]);
              gl.uniform1f(p.u.u_alpha, L.alpha);
              gl.uniform1f(p.u.u_square, L.shape === "square" ? 1 : 0);
              var e = L.edgeRgb || [0, 0, 0];
              gl.uniform3f(p.u.u_edge, e[0], e[1], e[2]);
              gl.uniform1f(p.u.u_edgew, (L.edgew || 0) * dpr * a.scale);
              var ap = p.a("a_pos"), ar = p.a("a_rgba"), as = p.a("a_size"), asel = p.a("a_sel");
              if (asel >= 0) {
                if (L.selArr) {
                  if (!L.selBuf || L.selDirty) { L.selBuf = L.selBuf || gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, L.selBuf); gl.bufferData(gl.ARRAY_BUFFER, L.selArr.subarray(0, L.n), gl.DYNAMIC_DRAW); L.selDirty = false; }
                  gl.bindBuffer(gl.ARRAY_BUFFER, L.selBuf); gl.enableVertexAttribArray(asel); gl.vertexAttribPointer(asel, 1, gl.UNSIGNED_BYTE, false, 0, 0);
                } else {
                  gl.disableVertexAttribArray(asel); gl.vertexAttrib1f(asel, 1.0);
                }
              }
              gl.bindBuffer(gl.ARRAY_BUFFER, L.buf); gl.enableVertexAttribArray(ap); gl.vertexAttribPointer(ap, 2, gl.FLOAT, false, 0, 0);
              if (L.cbuf && ar >= 0) { gl.bindBuffer(gl.ARRAY_BUFFER, L.cbuf); gl.enableVertexAttribArray(ar); gl.vertexAttribPointer(ar, 4, gl.UNSIGNED_BYTE, true, 0, 0); }
              if (L.sbuf && as >= 0) { gl.bindBuffer(gl.ARRAY_BUFFER, L.sbuf); gl.enableVertexAttribArray(as); gl.vertexAttribPointer(as, 1, gl.FLOAT, false, 0, 0); }
              gl.drawArrays(gl.POINTS, 0, L.n);
              gl.disableVertexAttribArray(ap);
              if (ar >= 0) gl.disableVertexAttribArray(ar);
              if (as >= 0) gl.disableVertexAttribArray(as);
              if (asel >= 0) gl.disableVertexAttribArray(asel);
            }
          });
        }

        // Canvas 2D fallback (no WebGL2): same picture, slower.
        function draw2D(a) {
          var ctx = a.ctx || (a.ctx = a.canvas.getContext("2d"));
          var W = a.canvas.width, H = a.canvas.height, v = rel(a);
          var sx = W / (v[1] - v[0]), sy = H / (v[3] - v[2]);
          ctx.clearRect(0, 0, W, H);
          a.layers.forEach(function(L) {
            if (L.hidden) return;
            var xy = L.xyArr, i;
            ctx.globalAlpha = L.alpha;
            if (L.kind === "line") {
              ctx.strokeStyle = L.cur; ctx.lineWidth = L.width * dpr * a.scale; ctx.lineJoin = "round";
              L.segs.forEach(function(sg) {
                ctx.beginPath();
                for (i = sg[0]; i < sg[0] + sg[1]; i++) {
                  var px = (xy[2 * i] - v[0]) * sx, py = H - (xy[2 * i + 1] - v[2]) * sy;
                  if (i === sg[0]) ctx.moveTo(px, py); else ctx.lineTo(px, py);
                }
                ctx.stroke();
              });
            } else {
              for (i = 0; i < L.n; i++) {
                var x = (xy[2 * i] - v[0]) * sx, y = H - (xy[2 * i + 1] - v[2]) * sy;
                if (x < -20 || y < -20 || x > W + 20 || y > H + 20) continue;
                var r = (L.sizeArr ? L.sizeArr[i] : L.size) * dpr * a.scale;
                ctx.globalAlpha = L.selArr ? (L.selArr[i] === 2 ? Math.max(L.alpha, 0.85) : L.selArr[i] ? L.alpha : L.alpha * 0.12) : L.alpha;
                ctx.fillStyle = L.rgbaArr ? "rgb(" + L.rgbaArr[4 * i] + "," + L.rgbaArr[4 * i + 1] + "," + L.rgbaArr[4 * i + 2] + ")" : L.cur;
                if (L.shape === "square") ctx.fillRect(x - r, y - r, 2 * r, 2 * r);
                else { ctx.beginPath(); ctx.arc(x, y, r, 0, 6.2832); ctx.fill(); }
              }
            }
          });
          ctx.globalAlpha = 1;
        }

        areas.forEach(function(a) { a.mode = setupGL(a) ? "webgl2" : "canvas2d"; });
        wrap.setAttribute("data-renderer", areas.length ? areas[0].mode : "none");

        // ---------------------------------------------------------------- axes in data space
        function fwd(scale, base, v) { return scale === "log" ? Math.log(v) / Math.log(base) : v; }
        function inv(scale, base, t) { return scale === "log" ? Math.pow(base, t) : t; }
        function ticksFor(scale, base, t0, t1) {
          var lo = Math.min(t0, t1), hi = Math.max(t0, t1);
          var r0 = inv(scale, base, lo), r1 = inv(scale, base, hi);
          var list = scale === "datetime" ? dateTicks(r0, r1) : numberTicks(r0, r1, scale === "log" ? "log" : "linear");
          return list.map(function(tk) { return [fwd(scale, base, tk[0]), tk[1]]; });
        }
        function protos(group) {
          if (!group) return null;
          var lines = group.querySelectorAll("line"), texts = group.querySelectorAll("text");
          return { line: lines.length ? lines[lines.length - 1] : null, text: texts.length ? texts[texts.length - 1] : null };
        }
        function liveGroup(svg, cls, ai, orig) {
          var live = svg.querySelector("." + cls + '-live[data-area="' + ai + '"]');
          if (live) live.remove();
          live = document.createElementNS(NS, "g");
          live.setAttribute("class", cls + "-live");
          live.setAttribute("data-area", ai);
          orig.parentNode.insertBefore(live, orig.nextSibling);
          orig.style.display = "none";
          return live;
        }
        function redrawAxes(a) {
          var ai = a.index, b = a.base, c = a.cur;
          var moved = b[0] !== c[0] || b[1] !== c[1] || b[2] !== c[2] || b[3] !== c[3];
          var xg = over.querySelector('.rp-xaxis[data-area="' + ai + '"]');
          var yg = over.querySelector('.rp-yaxis[data-area="' + ai + '"]');
          var gg = under.querySelector('.rp-grid[data-area="' + ai + '"]');
          [[xg, over, "rp-xaxis"], [yg, over, "rp-yaxis"], [gg, under, "rp-grid"]].forEach(function(e) {
            if (!e[0]) return;
            var old = e[1].querySelector("." + e[2] + '-live[data-area="' + ai + '"]');
            if (!moved) { if (old) old.remove(); e[0].style.display = ""; }
          });
          if (!moved) return;
          var xt = ticksFor(a.xscale, a.xbase, c[0], c[1]), yt = ticksFor(a.yscale, a.ybase, c[2], c[3]);
          function px(t) { return a.x + (t - c[0]) / (c[1] - c[0]) * a.width; }
          function py(t) { return a.y + a.height - (t - c[2]) / (c[3] - c[2]) * a.height; }
          if (xg) {
            var pr = protos(xg), live = liveGroup(over, "rp-xaxis", ai, xg);
            xt.forEach(function(tk) {
              var x = px(tk[0]); if (x < a.x - 0.5 || x > a.x + a.width + 0.5) return;
              if (pr.line) { var ln = pr.line.cloneNode(false); ln.setAttribute("x1", x); ln.setAttribute("x2", x); live.appendChild(ln); }
              if (pr.text) { var tx = pr.text.cloneNode(false); tx.setAttribute("x", x); tx.removeAttribute("transform"); tx.setAttribute("text-anchor", "middle"); tx.textContent = tk[1]; live.appendChild(tx); }
            });
          }
          if (yg) {
            var pry = protos(yg), livey = liveGroup(over, "rp-yaxis", ai, yg);
            yt.forEach(function(tk) {
              var y = py(tk[0]); if (y < a.y - 0.5 || y > a.y + a.height + 0.5) return;
              if (pry.line) { var ln = pry.line.cloneNode(false); ln.setAttribute("y1", y); ln.setAttribute("y2", y); livey.appendChild(ln); }
              if (pry.text) { var tx = pry.text.cloneNode(false); tx.setAttribute("y", y); tx.textContent = tk[1]; livey.appendChild(tx); }
            });
          }
          if (gg) {
            // Regular grid lines share the most common style; others (a zero line) keep their data position.
            var vert = [], horiz = [], count = {};
            gg.querySelectorAll("line").forEach(function(l) {
              var key = (l.getAttribute("stroke") || "") + "|" + (l.getAttribute("stroke-width") || "");
              count[key] = (count[key] || 0) + 1;
              if (l.getAttribute("x1") === l.getAttribute("x2")) vert.push(l); else if (l.getAttribute("y1") === l.getAttribute("y2")) horiz.push(l);
            });
            function styleKey(l) { return (l.getAttribute("stroke") || "") + "|" + (l.getAttribute("stroke-width") || ""); }
            function pick(list) { var best = null; list.forEach(function(l) { if (!best || count[styleKey(l)] > count[styleKey(best)]) best = l; }); return best; }
            var vline = pick(vert), hline = pick(horiz);
            var liveg = liveGroup(under, "rp-grid", ai, gg);
            if (vline) xt.forEach(function(tk) { var x = px(tk[0]); if (x < a.x || x > a.x + a.width) return; var l = vline.cloneNode(false); l.setAttribute("x1", x); l.setAttribute("x2", x); l.setAttribute("y1", a.y); l.setAttribute("y2", a.y + a.height); liveg.appendChild(l); });
            if (hline) yt.forEach(function(tk) { var y = py(tk[0]); if (y < a.y || y > a.y + a.height) return; var l = hline.cloneNode(false); l.setAttribute("y1", y); l.setAttribute("y2", y); l.setAttribute("x1", a.x); l.setAttribute("x2", a.x + a.width); liveg.appendChild(l); });
            horiz.forEach(function(l) {
              if (!hline || styleKey(l) === styleKey(hline)) return;
              var v = b[2] + (a.y + a.height - parseFloat(l.getAttribute("y1"))) / a.height * (b[3] - b[2]), y = py(v);
              if (y < a.y || y > a.y + a.height) return;
              var c2 = l.cloneNode(false); c2.setAttribute("y1", y); c2.setAttribute("y2", y); liveg.appendChild(c2);
            });
            vert.forEach(function(l) {
              if (!vline || styleKey(l) === styleKey(vline)) return;
              var v = b[0] + (parseFloat(l.getAttribute("x1")) - a.x) / a.width * (b[1] - b[0]), x = px(v);
              if (x < a.x || x > a.x + a.width) return;
              var c2 = l.cloneNode(false); c2.setAttribute("x1", x); c2.setAttribute("x2", x); liveg.appendChild(c2);
            });
          }
          // SVG series in the same axes (bars, areas, annotations) follow the view.
          var kx = (b[1] - b[0]) / (c[1] - c[0]), ky = (b[3] - b[2]) / (c[3] - c[2]);
          var tx0 = a.x + (b[0] - c[0]) / (c[1] - c[0]) * a.width - kx * a.x;
          var ty0 = (a.y + a.height) * (1 - ky) - (b[2] - c[2]) / (c[3] - c[2]) * a.height;
          wrap.querySelectorAll('.rp-series[data-area="' + ai + '"]').forEach(function(g) {
            if (!g.firstElementChild || g.querySelector(".rp-tiles")) return;
            g.setAttribute("transform", "matrix(" + kx + ",0,0," + ky + "," + tx0 + "," + ty0 + ")");
            g.style.vectorEffect = "non-scaling-stroke";
          });
        }

        // Slippy-map tiles (Axes#tiles): web mercator, so the view in degrees maps straight to
        // tile numbers. Tiles still in view are kept; new ones are added and old ones dropped.
        var XLINK = "http://www.w3.org/1999/xlink";
        function retile(a) {
          wrap.querySelectorAll('.rp-tiles[data-area="' + a.index + '"]').forEach(function(g) {
            var o; try { o = JSON.parse(g.getAttribute("data-tiles")); } catch (e) { return; }
            var c = a.cur, sx = c[1] - c[0], sy = c[3] - c[2];
            if (!(sx > 0 && sy > 0)) return;
            var ppd = a.width * (a.scale || 1) * dpr / sx;
            var z = Math.max(0, Math.min(o.maxzoom, Math.ceil(Math.log(ppd * 360 / 256) / Math.LN2)));
            var n = Math.pow(2, z), deg = 360 / n;
            var tx0 = Math.floor((c[0] + 180) / deg), tx1 = Math.ceil((c[1] + 180) / deg) - 1;
            var ty0 = Math.max(0, Math.floor((180 - c[3]) / deg)), ty1 = Math.min(n - 1, Math.ceil((180 - c[2]) / deg) - 1);
            if ((tx1 - tx0 + 1) * (ty1 - ty0 + 1) > 256) return;
            var old = {};
            g.querySelectorAll("image").forEach(function(im) { old[im.getAttributeNS(XLINK, "href") || im.getAttribute("href")] = im; });
            for (var ty = ty0; ty <= ty1; ty++) {
              for (var tx = tx0; tx <= tx1; tx++) {
                var x = ((tx % n) + n) % n, sub = o.subdomains ? o.subdomains.charAt((x + ty) % o.subdomains.length) : "";
                var url = o.url.replace("{z}", z).replace("{x}", x).replace("{y}", ty).replace("{s}", sub).replace("{r}", dpr > 1 ? "@2x" : "");
                var im = old[url];
                if (im) { delete old[url]; } else {
                  im = document.createElementNS(NS, "image");
                  im.setAttribute("preserveAspectRatio", "none");
                  im.setAttributeNS(XLINK, "xlink:href", url);
                  g.appendChild(im);
                }
                im.setAttribute("x", a.x + (tx * deg - 180 - c[0]) / sx * a.width);
                im.setAttribute("y", a.y + a.height - (180 - ty * deg - c[2]) / sy * a.height);
                im.setAttribute("width", deg / sx * a.width + 0.4);
                im.setAttribute("height", deg / sy * a.height + 0.4);
              }
            }
            Object.keys(old).forEach(function(k) { old[k].remove(); });
          });
        }
        function clearSeriesTransforms(a) {
          wrap.querySelectorAll('.rp-series[data-area="' + a.index + '"]').forEach(function(g) { g.removeAttribute("transform"); });
        }

        // ---------------------------------------------------------------- frame loop
        var pending = false;
        function render() {
          pending = false;
          var rect = over.getBoundingClientRect();
          var scale = rect.width / P.width || 1;
          areas.forEach(function(a) {
            a.scale = scale;
            var w = Math.max(1, Math.round(a.width * scale * dpr)), h = Math.max(1, Math.round(a.height * scale * dpr));
            if (a.canvas.width !== w || a.canvas.height !== h) { a.canvas.width = w; a.canvas.height = h; }
            if (a.mode === "webgl2") drawGL(a); else draw2D(a);
          });
        }
        function schedule() { if (!pending) { pending = true; requestAnimationFrame(render); } }
        function changed(a) {
          var b = a.base, c = a.cur, moved = b[0] !== c[0] || b[1] !== c[1] || b[2] !== c[2] || b[3] !== c[3];
          redrawAxes(a);
          retile(a);
          if (!moved) clearSeriesTransforms(a);
          resetBtn.style.display = areas.some(function(x) { return x.base.join() !== x.cur.join(); }) ? "inline-block" : "none";
          schedule();
        }
        if (window.ResizeObserver) new ResizeObserver(schedule).observe(wrap); else window.addEventListener("resize", schedule);
        render();

        // ---------------------------------------------------------------- interaction
        function svgPoint(ev) {
          var r = over.getBoundingClientRect(), k = P.width / r.width;
          return [(ev.clientX - r.left) * k, (ev.clientY - r.top) * k];
        }
        function areaAt(p) {
          for (var i = 0; i < areas.length; i++) {
            var a = areas[i];
            if (p[0] >= a.x && p[0] <= a.x + a.width && p[1] >= a.y && p[1] <= a.y + a.height) return a;
          }
          return null;
        }
        function toData(a, p) {
          var c = a.cur;
          return [c[0] + (p[0] - a.x) / a.width * (c[1] - c[0]), c[2] + (a.y + a.height - p[1]) / a.height * (c[3] - c[2])];
        }
        function zoomAt(a, d, fx, fy) {
          var c = a.cur;
          a.cur = [d[0] + (c[0] - d[0]) * fx, d[0] + (c[1] - d[0]) * fx, d[1] + (c[2] - d[1]) * fy, d[1] + (c[3] - d[1]) * fy];
          changed(a);
        }
        function reset(a) { (a ? [a] : areas).forEach(function(x) { x.follow = !!P.live; x.cur = x.base.slice(); changed(x); }); }

        wrap.addEventListener("wheel", function(ev) {
          var p = svgPoint(ev), a = areaAt(p);
          if (!a) return;
          ev.preventDefault();
          a.follow = false;
          var f = Math.exp(ev.deltaY * 0.0015);
          zoomAt(a, toData(a, p), ev.altKey ? 1 : f, ev.shiftKey ? 1 : f);
          hideTip();
        }, { passive: false });

        var drag = null;
        wrap.addEventListener("pointerdown", function(ev) {
          var p = svgPoint(ev), a = areaAt(p);
          if (!a || ev.button !== 0) return;
          drag = { a: a, p0: p, cur0: a.cur.slice(), box: ev.shiftKey || ev.ctrlKey || ev.metaKey, select: ev.ctrlKey || ev.metaKey };
          a.follow = false;
          wrap.setPointerCapture(ev.pointerId);
          hideTip();
        });
        wrap.addEventListener("pointermove", function(ev) {
          var p = svgPoint(ev);
          if (drag) {
            var a = drag.a;
            if (drag.box) {
              var r = over.getBoundingClientRect(), wr = wrap.getBoundingClientRect(), k = r.width / P.width;
              var x0 = Math.min(drag.p0[0], p[0]), y0 = Math.min(drag.p0[1], p[1]);
              boxEl.style.display = "block";
              boxEl.style.left = (r.left - wr.left + x0 * k) + "px"; boxEl.style.top = (r.top - wr.top + y0 * k) + "px";
              boxEl.style.width = (Math.abs(p[0] - drag.p0[0]) * k) + "px"; boxEl.style.height = (Math.abs(p[1] - drag.p0[1]) * k) + "px";
            } else {
              var c = drag.cur0, dx = (p[0] - drag.p0[0]) / a.width * (c[1] - c[0]), dy = (p[1] - drag.p0[1]) / a.height * (c[3] - c[2]);
              a.cur = [c[0] - dx, c[1] - dx, c[2] + dy, c[3] + dy];
              changed(a);
            }
            return;
          }
          hover(p);
        });
        wrap.addEventListener("pointerup", function(ev) {
          if (!drag) return;
          var p = svgPoint(ev), a = drag.a;
          if (drag.select && Math.abs(p[0] - drag.p0[0]) > 4 && Math.abs(p[1] - drag.p0[1]) > 4) {
            brushSelect(a, toData(a, drag.p0), toData(a, p));
          } else if (drag.box && Math.abs(p[0] - drag.p0[0]) > 4 && Math.abs(p[1] - drag.p0[1]) > 4) {
            var d0 = toData(a, drag.p0), d1 = toData(a, p);
            var c = a.cur;
            a.cur = [c[0] < c[1] ? Math.min(d0[0], d1[0]) : Math.max(d0[0], d1[0]), c[0] < c[1] ? Math.max(d0[0], d1[0]) : Math.min(d0[0], d1[0]),
                     c[2] < c[3] ? Math.min(d0[1], d1[1]) : Math.max(d0[1], d1[1]), c[2] < c[3] ? Math.max(d0[1], d1[1]) : Math.min(d0[1], d1[1])];
            changed(a);
          }
          boxEl.style.display = "none";
          drag = null;
        });
        wrap.addEventListener("pointerleave", function() { if (!drag) hideTip(); });
        wrap.addEventListener("dblclick", function(ev) { clearSelection(true); reset(areaAt(svgPoint(ev))); });
        resetBtn.addEventListener("click", function() { clearSelection(true); reset(null); });
        wrap.addEventListener("keydown", function(ev) {
          var a = areas[0];
          if (!a) return;
          var c = a.cur, mid = [(c[0] + c[1]) / 2, (c[2] + c[3]) / 2], sx = (c[1] - c[0]) * 0.1, sy = (c[3] - c[2]) * 0.1;
          var k = ev.key;
          if (k === "Escape") { clearSelection(true); ev.preventDefault(); return; }
          if (k !== "0") a.follow = false;
          if (k === "+" || k === "=") zoomAt(a, mid, 0.8, 0.8);
          else if (k === "-" || k === "_") zoomAt(a, mid, 1.25, 1.25);
          else if (k === "0") reset(null);
          else if (k === "ArrowLeft") { a.cur = [c[0] - sx, c[1] - sx, c[2], c[3]]; changed(a); }
          else if (k === "ArrowRight") { a.cur = [c[0] + sx, c[1] + sx, c[2], c[3]]; changed(a); }
          else if (k === "ArrowUp") { a.cur = [c[0], c[1], c[2] + sy, c[3] + sy]; changed(a); }
          else if (k === "ArrowDown") { a.cur = [c[0], c[1], c[2] - sy, c[3] - sy]; changed(a); }
          else return;
          ev.preventDefault();
        });

        // ---------------------------------------------------------------- nearest point
        var GRID = 128;
        function buildIndex(a, L) {
          var b = a.base, xy = L.xyArr, n = L.n, ox = a.origin[0], oy = a.origin[1];
          var x0 = Math.min(b[0], b[1]) - ox, x1 = Math.max(b[0], b[1]) - ox, y0 = Math.min(b[2], b[3]) - oy, y1 = Math.max(b[2], b[3]) - oy;
          var cell = new Uint32Array(n), counts = new Uint32Array(GRID * GRID + 1), i;
          function ci(v, lo, hi) { var k = Math.floor((v - lo) / (hi - lo) * GRID); return k < 0 ? 0 : (k >= GRID ? GRID - 1 : k); }
          for (i = 0; i < n; i++) { var c = ci(xy[2 * i + 1], y0, y1) * GRID + ci(xy[2 * i], x0, x1); cell[i] = c; counts[c + 1]++; }
          for (i = 0; i < GRID * GRID; i++) counts[i + 1] += counts[i];
          var order = new Uint32Array(n), fill = counts.slice(0, GRID * GRID);
          for (i = 0; i < n; i++) order[fill[cell[i]]++] = i;
          L.index = { x0: x0, x1: x1, y0: y0, y1: y1, start: counts, order: order, ci: ci };
        }
        function nearest(a, p) {
          var best = null, bestD = 14 * 14, c = a.cur;
          var d = toData(a, p), ox = a.origin[0], oy = a.origin[1];
          var rx = 14 / a.width * Math.abs(c[1] - c[0]), ry = 14 / a.height * Math.abs(c[3] - c[2]);
          a.layers.forEach(function(L) {
            if (L.hidden) return;
            if (!L.index) buildIndex(a, L);
            var I = L.index, xy = L.xyArr;
            var cx0 = I.ci(d[0] - ox - rx, I.x0, I.x1), cx1 = I.ci(d[0] - ox + rx, I.x0, I.x1);
            var cy0 = I.ci(d[1] - oy - ry, I.y0, I.y1), cy1 = I.ci(d[1] - oy + ry, I.y0, I.y1);
            if ((cx1 - cx0 + 1) * (cy1 - cy0 + 1) > 4096) return;
            for (var gy = cy0; gy <= cy1; gy++) {
              for (var gx = cx0; gx <= cx1; gx++) {
                var cell = gy * GRID + gx;
                for (var k = I.start[cell]; k < I.start[cell + 1]; k++) {
                  var i = I.order[k];
                  var sx = a.x + (xy[2 * i] + ox - c[0]) / (c[1] - c[0]) * a.width;
                  var sy = a.y + a.height - (xy[2 * i + 1] + oy - c[2]) / (c[3] - c[2]) * a.height;
                  var dd = (sx - p[0]) * (sx - p[0]) + (sy - p[1]) * (sy - p[1]);
                  if (dd < bestD) { bestD = dd; best = { L: L, i: i, sx: sx, sy: sy }; }
                }
              }
            }
          });
          return best;
        }
        function fmtVal(scale, base, t) {
          var v = inv(scale, base, t);
          if (scale === "datetime") return new Date(v * 1000).toISOString().replace("T", " ").replace(/:00\.000Z$|\.000Z$/, "").replace(/ 00:00$/, "");
          var s = Math.abs(v) >= 1e6 || (Math.abs(v) < 1e-3 && v !== 0) ? v.toExponential(3) : Number(v.toPrecision(6)).toLocaleString(RP_LOCALE, { maximumFractionDigits: 6 });
          return s;
        }
        function esc(s) { return String(s).replace(/[&<>"]/g, function(ch) { return ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[ch]; }); }
        function hideTip() { tip.style.display = "none"; read.style.display = "none"; }
        function hover(p) {
          var a = areaAt(p);
          if (!a) { hideTip(); return; }
          var d = toData(a, p);
          read.style.display = "inline-block";
          read.textContent = fmtVal(a.xscale, a.xbase, d[0]) + ", " + fmtVal(a.yscale, a.ybase, d[1]);
          var hit = nearest(a, p);
          if (!hit) { tip.style.display = "none"; return; }
          var L = hit.L, i = hit.i;
          var xv = fmtVal(a.xscale, a.xbase, L.xyArr[2 * i] + a.origin[0]), yv = fmtVal(a.yscale, a.ybase, L.xyArr[2 * i + 1] + a.origin[1]);
          tip.innerHTML = '<span style="display:inline-block;width:8px;height:8px;border-radius:50%;margin-right:6px;background:' + esc(L.cur) + '"></span>' +
            (L.label ? esc(L.label) + ": " : "") + "<strong>" + esc(yv) + "</strong> at " + esc(xv);
          var r = over.getBoundingClientRect(), wr = wrap.getBoundingClientRect(), k = r.width / P.width;
          tip.style.display = "block";
          var left = r.left - wr.left + hit.sx * k + 12, top = r.top - wr.top + hit.sy * k - 34;
          if (left + tip.offsetWidth > wr.width) left -= tip.offsetWidth + 24;
          tip.style.left = left + "px"; tip.style.top = Math.max(0, top) + "px";
        }

        // ---------------------------------------------------------------- linked brushing
        var selection = null; // Set of source row indices, or null
        function rowsOf(L) {
          if (!L.rowsArr) L.rowsArr = L.rows ? new Uint32Array(bytes(L.rows).buffer) : null;
          return L.rowsArr;
        }
        function applySelection(rows, brushed) {
          selection = rows ? new Set(rows) : null;
          var count = 0;
          areas.forEach(function(a) {
            a.layers.forEach(function(L) {
              if (L.kind !== "points") return;
              if (!selection) { L.selArr = null; return; }
              var r = rowsOf(L);
              L.selArr = L.selArr && L.selArr.length >= L.n ? L.selArr : new Uint8Array(L.n);
              for (var i = 0; i < L.n; i++) {
                var hit = selection.has(r ? r[i] : i);
                L.selArr[i] = hit ? (brushed ? 1 : 2) : 0;
                if (hit) count++;
              }
              L.selDirty = true;
            });
          });
          read.style.display = selection ? "inline-block" : "none";
          if (selection) read.textContent = count.toLocaleString(RP_LOCALE) + " selected";
          resetBtn.style.display = selection || areas.some(function(x) { return x.base.join() !== x.cur.join(); }) ? "inline-block" : "none";
          schedule();
          return count;
        }
        function brushSelect(a, d0, d1) {
          var x0 = Math.min(d0[0], d1[0]) - a.origin[0], x1 = Math.max(d0[0], d1[0]) - a.origin[0];
          var y0 = Math.min(d0[1], d1[1]) - a.origin[1], y1 = Math.max(d0[1], d1[1]) - a.origin[1];
          var rows = [];
          a.layers.forEach(function(L) {
            if (L.kind !== "points") return;
            var r = rowsOf(L), xy = L.xyArr;
            for (var i = 0; i < L.n; i++) {
              var x = xy[2 * i], y = xy[2 * i + 1];
              if (x >= x0 && x <= x1 && y >= y0 && y <= y1) rows.push(r ? r[i] : i);
            }
          });
          applySelection(rows, true);
          if (P.link) document.dispatchEvent(new CustomEvent("rbplot:select", { detail: { group: P.link, source: wrap.id, rows: rows } }));
          wrap.dispatchEvent(new CustomEvent("rbplot:brush", { bubbles: true, detail: { rows: rows } }));
          return rows.length;
        }
        function clearSelection(broadcast) {
          if (!selection) return;
          applySelection(null);
          if (broadcast && P.link) document.dispatchEvent(new CustomEvent("rbplot:select", { detail: { group: P.link, source: wrap.id, rows: null } }));
        }
        if (P.link) {
          document.addEventListener("rbplot:select", function(ev) {
            var d = ev.detail || {};
            if (d.group !== P.link || d.source === wrap.id) return;
            applySelection(d.rows, false);
          });
        }

        // ---------------------------------------------------------------- live data
        function toAxis(scale, base, v) {
          if (scale === "datetime" && typeof v === "string") v = Date.parse(v) / 1000;
          else if (v instanceof Date) v = v.getTime() / 1000;
          return scale === "log" ? Math.log(v) / Math.log(base) : +v;
        }
        function grow(arr, need, Ctor) {
          if (arr.length >= need) return arr;
          var next = new Ctor(Math.max(need, arr.length * 2, 64));
          next.set(arr);
          return next;
        }
        function findLayer(sel) {
          var all = [];
          areas.forEach(function(a) { a.layers.forEach(function(L) { all.push([a, L]); }); });
          if (typeof sel === "string") return all.find(function(p) { return p[1].label === sel; }) || null;
          return all[sel || 0] || null;
        }
        function refit(a) {
          var live = P.live || {}, xmax = -Infinity, xmin = Infinity;
          a.layers.forEach(function(L) {
            for (var i = 0; i < L.n; i++) { var x = L.xyArr[2 * i]; if (x > xmax) xmax = x; if (x < xmin) xmin = x; }
          });
          if (!isFinite(xmax)) return;
          var x1 = xmax + a.origin[0], x0 = live.window ? x1 - live.window : xmin + a.origin[0];
          if (x1 - x0 <= 0) x0 = x1 - 1;
          var lo = Infinity, hi = -Infinity;
          a.layers.forEach(function(L) {
            for (var i = 0; i < L.n; i++) {
              var x = L.xyArr[2 * i] + a.origin[0];
              if (x < x0 || x > x1) continue;
              var y = L.xyArr[2 * i + 1] + a.origin[1];
              if (y < lo) lo = y; if (y > hi) hi = y;
            }
          });
          if (!isFinite(lo)) { lo = a.cur[2]; hi = a.cur[3]; }
          var pad = (hi - lo) * 0.06 || Math.abs(hi) * 0.1 || 1;
          a.base = [x0, x1, lo - pad, hi + pad];
          if (a.follow) { a.cur = a.base.slice(); changed(a); } else { schedule(); }
        }
        function append(d) {
          var hit = findLayer(d.series);
          if (!hit) return 0;
          var a = hit[0], L = hit[1];
          var xs = [].concat(d.x), ys = [].concat(d.y), add = Math.min(xs.length, ys.length), cap = (P.live && P.live.max_points) || 0;
          L.xyArr = grow(L.xyArr, 2 * (L.n + add), Float32Array);
          if (L.rgbaArr) L.rgbaArr = grow(L.rgbaArr, 4 * (L.n + add), Uint8Array);
          if (L.sizeArr) L.sizeArr = grow(L.sizeArr, L.n + add, Float32Array);
          var n0 = L.n;
          for (var i = 0; i < add; i++) {
            var k = L.n++;
            L.xyArr[2 * k] = toAxis(a.xscale, a.xbase, xs[i]) - a.origin[0];
            L.xyArr[2 * k + 1] = toAxis(a.yscale, a.ybase, ys[i]) - a.origin[1];
            if (L.rgbaArr) { var c = L.rgb; L.rgbaArr.set([c[0] * 255, c[1] * 255, c[2] * 255, 255], 4 * k); }
            if (L.sizeArr) L.sizeArr[k] = L.size;
          }
          if (L.kind === "line") {
            var last = L.segs[L.segs.length - 1];
            if (last && last[0] + last[1] === n0) last[1] += add; else L.segs.push([n0, add]);
          }
          if (cap && L.n > cap) {
            var drop = L.n - cap;
            L.xyArr.copyWithin(0, 2 * drop, 2 * L.n);
            if (L.rgbaArr) L.rgbaArr.copyWithin(0, 4 * drop, 4 * L.n);
            if (L.sizeArr) L.sizeArr.copyWithin(0, drop, L.n);
            L.n = cap;
            if (L.segs) L.segs = L.segs.map(function(sg) { return [sg[0] - drop, sg[1]]; }).filter(function(sg) { return sg[0] + sg[1] > 0; })
              .map(function(sg) { return sg[0] < 0 ? [0, sg[1] + sg[0]] : sg; });
          }
          L.index = null;
          if (a.gl) {
            var gl = a.gl;
            gl.bindBuffer(gl.ARRAY_BUFFER, L.buf); gl.bufferData(gl.ARRAY_BUFFER, L.xyArr.subarray(0, 2 * L.n), gl.DYNAMIC_DRAW);
            if (L.cbuf) { gl.bindBuffer(gl.ARRAY_BUFFER, L.cbuf); gl.bufferData(gl.ARRAY_BUFFER, L.rgbaArr.subarray(0, 4 * L.n), gl.DYNAMIC_DRAW); }
            if (L.sbuf) { gl.bindBuffer(gl.ARRAY_BUFFER, L.sbuf); gl.bufferData(gl.ARRAY_BUFFER, L.sizeArr.subarray(0, L.n), gl.DYNAMIC_DRAW); }
          }
          refit(a);
          return add;
        }
        if (P.live) {
          document.addEventListener("rbplot:append", function(ev) {
            var d = ev.detail || {};
            if (d.stream === P.live.stream) append(d);
          });
          // Turbo Streams: <turbo-stream action="rbplot_append" target="stream"><template>{...}</template></turbo-stream>
          var registerTurbo = function() {
            var T = window.Turbo;
            if (!T || !T.StreamActions || T.StreamActions.rbplot_append) return;
            T.StreamActions.rbplot_append = function() {
              var tpl = this.templateContent || (this.querySelector("template") || {}).content;
              var data = JSON.parse(tpl ? tpl.textContent : this.textContent);
              data.stream = data.stream || this.getAttribute("target");
              document.dispatchEvent(new CustomEvent("rbplot:append", { detail: data }));
            };
          };
          registerTurbo();
          document.addEventListener("turbo:load", registerTurbo);
          window.addEventListener("load", registerTurbo);
        }

        wrap.rbplot = { areas: areas, render: render, append: append, select: function(i, d0, d1) { return brushSelect(areas[i], d0, d1); },
                        selected: function() { return selection ? Array.from(selection) : null; }, clearSelection: function() { clearSelection(true); }, reset: function() { reset(null); }, zoom: function(i, view) { var a = areas[i]; a.cur = view.slice(); changed(a); } };
      JS
    end

    register(:webgl, WebglBackend)
  end
end
