# frozen_string_literal: true

require "json"
require_relative "base"
require_relative "svg_backend"

module Rbplot
  module Backends
    # Self-contained interactive HTML widget backend (ZERO external CDN JS/CSS).
    # Wraps Rbplot's Impeccable SVG output with:
    # - Real-time hover crosshair + tabular-nums coordinate readout (linear, log, datetime)
    # - Click-to-toggle legend series isolation
    # - One-click client-side SVG download & reset
    class HtmlBackend < Base
      DELEGATED_METHODS = %i[
        begin_figure with_clip with_series with_legend_item register_plot_area
        draw_line draw_polyline draw_polygon draw_area_gradient draw_rect
        draw_gradient_rect draw_circle draw_marker draw_wedge draw_arrow draw_text
      ].freeze

      def initialize(figure)
        super
        @svg_backend = SvgBackend.new(figure)
        @html = nil
      end

      DELEGATED_METHODS.each do |meth|
        define_method(meth) do |*args, **kwargs, &block|
          @svg_backend.public_send(meth, *args, **kwargs, &block)
        end
      end

      def end_figure
        @svg_backend.end_figure
        @html = build_widget_html
      end

      # Embeddable widget snippet (for Rails views, Turbo frames, ViewComponents).
      def to_html
        @html || ""
      end

      # Complete standalone HTML5 document for `fig.save("chart.html")`.
      def to_document
        t = figure.theme
        <<~HTML
          <!DOCTYPE html>
          <html lang="en">
          <head>
            <meta charset="utf-8" />
            <meta name="viewport" content="width=device-width, initial-scale=1" />
            <title>#{escape_html(figure.accessible_title || figure.suptitle || figure.axes.first&.title || "Rbplot Chart")}</title>
            <style>
              body { margin: 0; padding: 24px; background: #{t.figure_facecolor}; color: #{t.text_color}; font-family: #{t.font_family}; display: flex; justify-content: center; }
              .rp-page-wrap { width: 100%; max-width: #{figure.width + 24}px; }
            </style>
          </head>
          <body>
            <div class="rp-page-wrap">#{to_html}</div>
          </body>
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

      private

      def build_widget_html
        uid = @svg_backend.uid
        t = figure.theme
        areas_json = JSON.generate(@svg_backend.plot_areas).gsub("</", "<\\/")
        dark = Color.relative_luminance(t.figure_facecolor) < 0.25
        pill_bg = dark ? "rgba(17,19,24,0.92)" : "rgba(24,24,27,0.92)"
        pill_fg = "#faf9f6"
        btn_border = dark ? "#3f4451" : "#d4d4d8"
        btn_bg = dark ? "#171a21" : "#ffffff"
        btn_fg = t.text_color

        <<~HTML
          <div class="rp-widget" id="#{uid}-wrap" style="position:relative;display:inline-block;width:100%;max-width:#{figure.width}px;font-family:#{escape_attr(t.font_family)};">
            <div class="rp-toolbar" style="position:absolute;top:8px;right:10px;display:flex;gap:6px;align-items:center;z-index:4;">
              <span class="rp-readout" style="display:none;padding:2px 8px;border-radius:4px;font-size:11px;font-variant-numeric:tabular-nums;background:#{pill_bg};color:#{pill_fg};pointer-events:none;"></span>
              <button type="button" class="rp-reset" style="display:none;padding:2px 8px;border-radius:4px;border:1px solid #{btn_border};background:#{btn_bg};color:#{btn_fg};font-size:11px;cursor:pointer;">Reset</button>
              <button type="button" class="rp-dl" title="Download SVG" style="padding:2px 8px;border-radius:4px;border:1px solid #{btn_border};background:#{btn_bg};color:#{btn_fg};font-size:11px;cursor:pointer;">SVG</button>
            </div>
            #{@svg_backend.to_svg}
            <script>
            (function(){
              var wrap = document.getElementById("#{uid}-wrap");
              if (!wrap) return;
              var svg = wrap.querySelector("svg");
              var readout = wrap.querySelector(".rp-readout");
              var resetBtn = wrap.querySelector(".rp-reset");
              var dlBtn = wrap.querySelector(".rp-dl");
              var areas = #{areas_json};
              var hidden = {};

              function syncLegend() {
                var anyHidden = Object.keys(hidden).some(function(k){ return hidden[k]; });
                resetBtn.style.display = anyHidden ? "inline-block" : "none";
                svg.querySelectorAll(".rp-series").forEach(function(g){
                  var id = g.getAttribute("data-series-id");
                  g.style.display = hidden[id] ? "none" : "";
                });
                svg.querySelectorAll(".rp-legend-item").forEach(function(g){
                  var id = g.getAttribute("data-series-id");
                  g.style.opacity = hidden[id] ? "0.35" : "1";
                });
              }

              svg.querySelectorAll(".rp-legend-item").forEach(function(item){
                item.style.cursor = "pointer";
                item.addEventListener("click", function(){
                  var id = item.getAttribute("data-series-id");
                  hidden[id] = !hidden[id];
                  syncLegend();
                });
              });

              resetBtn.addEventListener("click", function(){ hidden = {}; syncLegend(); });

              dlBtn.addEventListener("click", function(){
                var blob = new Blob([svg.outerHTML], { type: "image/svg+xml;charset=utf-8" });
                var url = URL.createObjectURL(blob);
                var a = document.createElement("a");
                a.href = url;
                a.download = "#{uid}.svg";
                a.click();
                setTimeout(function(){ URL.revokeObjectURL(url); }, 1000);
              });

              if (areas.length > 0) {
                var ns = "http://www.w3.org/2000/svg";
                var vline = document.createElementNS(ns, "line");
                var hline = document.createElementNS(ns, "line");
                [vline, hline].forEach(function(l){
                  l.setAttribute("stroke", "#{t.spine_color}");
                  l.setAttribute("stroke-width", "0.85");
                  l.setAttribute("stroke-dasharray", "3,3");
                  l.setAttribute("pointer-events", "none");
                  l.style.display = "none";
                  svg.appendChild(l);
                });

                function fmtVal(v, scale) {
                  if (scale === "datetime") {
                    var d = new Date(v * 1000);
                    return d.toISOString().slice(0, 10);
                  }
                  if (Math.abs(v) >= 1e5 || (Math.abs(v) > 0 && Math.abs(v) < 1e-2)) return v.toExponential(2);
                  return Number(v.toFixed(3)).toString();
                }

                function invScale(frac, lim, scale) {
                  if (scale === "log" && lim[0] > 0 && lim[1] > 0) {
                    var l0 = Math.log10(lim[0]), l1 = Math.log10(lim[1]);
                    return Math.pow(10, l0 + frac * (l1 - l0));
                  }
                  return lim[0] + frac * (lim[1] - lim[0]);
                }

                svg.addEventListener("mousemove", function(ev){
                  var rect = svg.getBoundingClientRect();
                  var vb = svg.viewBox.baseVal;
                  if (!rect.width || !vb.width) return;
                  var sx = (ev.clientX - rect.left) * (vb.width / rect.width);
                  var sy = (ev.clientY - rect.top) * (vb.height / rect.height);
                  var hit = areas.find(function(a){
                    return !a.polar && sx >= a.x && sx <= a.x + a.width && sy >= a.y && sy <= a.y + a.height;
                  });
                  if (!hit) {
                    vline.style.display = "none";
                    hline.style.display = "none";
                    readout.style.display = "none";
                    return;
                  }
                  vline.setAttribute("x1", sx); vline.setAttribute("x2", sx);
                  vline.setAttribute("y1", hit.y); vline.setAttribute("y2", hit.y + hit.height);
                  hline.setAttribute("x1", hit.x); hline.setAttribute("x2", hit.x + hit.width);
                  hline.setAttribute("y1", sy); hline.setAttribute("y2", sy);
                  vline.style.display = ""; hline.style.display = "";

                  var fx = (sx - hit.x) / hit.width;
                  var fy = 1.0 - (sy - hit.y) / hit.height;
                  var dx = invScale(fx, hit.xlim, hit.xscale);
                  var dy = invScale(fy, hit.ylim, hit.yscale);
                  readout.textContent = "x: " + fmtVal(dx, hit.xscale) + "  y: " + fmtVal(dy, hit.yscale);
                  readout.style.display = "inline-block";
                });

                svg.addEventListener("mouseleave", function(){
                  vline.style.display = "none";
                  hline.style.display = "none";
                  readout.style.display = "none";
                });
              }
            })();
            </script>
          </div>
        HTML
      end

      def escape_html(str)
        str.to_s.gsub(/[&<>"]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;")
      end

      def escape_attr(str)
        escape_html(str).gsub("'", "&#39;")
      end
    end

    register(:html, HtmlBackend)
  end
end
