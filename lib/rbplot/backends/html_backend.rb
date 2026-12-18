# frozen_string_literal: true

require "json"
require_relative "base"
require_relative "svg_backend"

module Rbplot
  module Backends
    # Self-contained interactive HTML widget backend (ZERO external CDN JS/CSS).
    # Wraps Rbplot's Impeccable SVG output with:
    # - True nearest-point snapping tooltip (colored swatch, series name, formatted X/Y + halo ring)
    # - Real-time hover crosshair + tabular-nums coordinate readout (linear, log, datetime)
    # - Click-drag zoom & brush selection (dispatches `rbplot:brush` CustomEvent for Rails/Stimulus/Turbo!)
    # - Click-to-toggle legend series isolation
    # - One-click client-side SVG & CSV export + double-click reset
    class HtmlBackend < Base
      DELEGATED_METHODS = %i[
        begin_figure with_clip with_series with_legend_item register_plot_area
        register_interactive_points draw_line draw_polyline draw_polygon draw_area_gradient
        draw_rect draw_gradient_rect draw_circle draw_marker draw_wedge draw_arrow draw_text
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
        series_json = JSON.generate(@svg_backend.interactive_points).gsub("</", "<\\/")
        has_csv = !@svg_backend.interactive_points.empty?
        dark = Color.relative_luminance(t.figure_facecolor) < 0.25
        pill_bg = dark ? "rgba(17,19,24,0.95)" : "rgba(24,24,27,0.94)"
        pill_fg = "#faf9f6"
        btn_border = dark ? "#3f4451" : "#d4d4d8"
        btn_bg = dark ? "#171a21" : "#ffffff"
        btn_fg = t.text_color
        accent = t.color_at(0)

        <<~HTML
          <div class="rp-widget" id="#{uid}-wrap" style="position:relative;display:inline-block;width:100%;max-width:#{figure.width}px;font-family:#{escape_attr(t.font_family)};user-select:none;">
            <div class="rp-toolbar" style="position:absolute;top:8px;right:10px;display:flex;gap:5px;align-items:center;z-index:5;">
              <span class="rp-readout" style="display:none;padding:2px 8px;border-radius:4px;font-size:11px;font-variant-numeric:tabular-nums;background:#{pill_bg};color:#{pill_fg};pointer-events:none;"></span>
              <button type="button" class="rp-reset" style="display:none;padding:2px 8px;border-radius:4px;border:1px solid #{btn_border};background:#{btn_bg};color:#{btn_fg};font-size:11px;cursor:pointer;">Reset</button>
              #{has_csv ? %(<button type="button" class="rp-csv" title="Export CSV" style="padding:2px 8px;border-radius:4px;border:1px solid #{btn_border};background:#{btn_bg};color:#{btn_fg};font-size:11px;cursor:pointer;">CSV</button>) : ""}
              <button type="button" class="rp-dl" title="Download SVG" style="padding:2px 8px;border-radius:4px;border:1px solid #{btn_border};background:#{btn_bg};color:#{btn_fg};font-size:11px;cursor:pointer;">SVG</button>
            </div>
            <div class="rp-tooltip" style="display:none;position:absolute;pointer-events:none;z-index:6;padding:6px 10px;border-radius:6px;background:#{pill_bg};color:#{pill_fg};font-size:11.5px;line-height:1.4;font-variant-numeric:tabular-nums;box-shadow:0 4px 14px rgba(0,0,0,0.22);white-space:nowrap;"></div>
            #{@svg_backend.to_svg}
            <script>
            (function(){
              var wrap = document.getElementById("#{uid}-wrap");
              if (!wrap) return;
              var svg = wrap.querySelector("svg");
              var readout = wrap.querySelector(".rp-readout");
              var tooltip = wrap.querySelector(".rp-tooltip");
              var resetBtn = wrap.querySelector(".rp-reset");
              var dlBtn = wrap.querySelector(".rp-dl");
              var csvBtn = wrap.querySelector(".rp-csv");
              var areas = #{areas_json};
              var seriesData = #{series_json};
              var hidden = {};
              var origVB = svg.getAttribute("viewBox");
              var zoomed = false;

              function updateResetBtn() {
                var anyHidden = Object.keys(hidden).some(function(k){ return hidden[k]; });
                resetBtn.style.display = (anyHidden || zoomed) ? "inline-block" : "none";
              }

              function syncLegend() {
                updateResetBtn();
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

              function resetAll() {
                hidden = {};
                zoomed = false;
                if (origVB) svg.setAttribute("viewBox", origVB);
                syncLegend();
              }
              resetBtn.addEventListener("click", resetAll);
              svg.addEventListener("dblclick", resetAll);

              dlBtn.addEventListener("click", function(){
                var blob = new Blob([svg.outerHTML], { type: "image/svg+xml;charset=utf-8" });
                var url = URL.createObjectURL(blob);
                var a = document.createElement("a");
                a.href = url; a.download = "#{uid}.svg"; a.click();
                setTimeout(function(){ URL.revokeObjectURL(url); }, 1000);
              });

              if (csvBtn) {
                csvBtn.addEventListener("click", function(){
                  var rows = ["series,x,y"];
                  seriesData.forEach(function(s){
                    s.points.forEach(function(p){
                      rows.push([s.label, p[2], p[3]].map(function(c){ return '"' + String(c).replace(/"/g, '""') + '"'; }).join(","));
                    });
                  });
                  var blob = new Blob([rows.join("\\n")], { type: "text/csv;charset=utf-8" });
                  var url = URL.createObjectURL(blob);
                  var a = document.createElement("a");
                  a.href = url; a.download = "#{uid}.csv"; a.click();
                  setTimeout(function(){ URL.revokeObjectURL(url); }, 1000);
                });
              }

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

                var snapRing = document.createElementNS(ns, "circle");
                snapRing.setAttribute("r", "5.5");
                snapRing.setAttribute("fill", "none");
                snapRing.setAttribute("stroke", "#{accent}");
                snapRing.setAttribute("stroke-width", "2.2");
                snapRing.setAttribute("pointer-events", "none");
                snapRing.style.display = "none";
                svg.appendChild(snapRing);

                var brushRect = document.createElementNS(ns, "rect");
                brushRect.setAttribute("fill", "#{accent}");
                brushRect.setAttribute("fill-opacity", "0.15");
                brushRect.setAttribute("stroke", "#{accent}");
                brushRect.setAttribute("stroke-width", "1");
                brushRect.setAttribute("pointer-events", "none");
                brushRect.style.display = "none";
                svg.appendChild(brushRect);

                function clientToSvg(ev) {
                  var rect = svg.getBoundingClientRect();
                  var vb = svg.viewBox.baseVal;
                  if (!rect.width || !vb.width) return null;
                  return {
                    sx: vb.x + (ev.clientX - rect.left) * (vb.width / rect.width),
                    sy: vb.y + (ev.clientY - rect.top) * (vb.height / rect.height),
                    rect: rect
                  };
                }

                function fmtVal(v, scale) {
                  if (scale === "datetime") return new Date(v * 1000).toISOString().slice(0, 10);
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

                function findNearest(sx, sy) {
                  var best = null, bestD = 34;
                  seriesData.forEach(function(s){
                    if (hidden[s.id]) return;
                    for (var i = 0; i < s.points.length; i++) {
                      var p = s.points[i];
                      var d = Math.hypot(p[0] - sx, p[1] - sy);
                      if (d < bestD) { bestD = d; best = { series: s, pt: p }; }
                    }
                  });
                  return best;
                }

                var dragStart = null;
                var dragArea = null;

                svg.addEventListener("mousedown", function(ev){
                  if (ev.button !== 0) return;
                  var pos = clientToSvg(ev);
                  if (!pos) return;
                  var hit = areas.find(function(a){
                    return !a.polar && pos.sx >= a.x && pos.sx <= a.x + a.width && pos.sy >= a.y && pos.sy <= a.y + a.height;
                  });
                  if (!hit) return;
                  dragStart = pos;
                  dragArea = hit;
                  brushRect.setAttribute("x", pos.sx);
                  brushRect.setAttribute("y", hit.y);
                  brushRect.setAttribute("width", "0");
                  brushRect.setAttribute("height", hit.height);
                  brushRect.style.display = "";
                });

                window.addEventListener("mouseup", function(ev){
                  if (!dragStart || !dragArea) return;
                  var pos = clientToSvg(ev);
                  brushRect.style.display = "none";
                  if (pos) {
                    var x0 = Math.max(dragArea.x, Math.min(dragStart.sx, pos.sx));
                    var x1 = Math.min(dragArea.x + dragArea.width, Math.max(dragStart.sx, pos.sx));
                    if (x1 - x0 > 12) {
                      var padX = (x1 - x0) * 0.08;
                      var fx0 = (x0 - dragArea.x) / dragArea.width;
                      var fx1 = (x1 - dragArea.x) / dragArea.width;
                      var dx0 = invScale(fx0, dragArea.xlim, dragArea.xscale);
                      var dx1 = invScale(fx1, dragArea.xlim, dragArea.xscale);
                      var vb = svg.viewBox.baseVal;
                      var targetW = Math.max(40, (x1 - x0) + padX * 2);
                      var targetH = targetW * (vb.height / vb.width);
                      var targetY = Math.max(0, dragArea.y - (targetH - dragArea.height) * 0.5);
                      svg.setAttribute("viewBox", (x0 - padX).toFixed(1) + " " + targetY.toFixed(1) + " " + targetW.toFixed(1) + " " + targetH.toFixed(1));
                      zoomed = true;
                      updateResetBtn();
                      wrap.dispatchEvent(new CustomEvent("rbplot:brush", {
                        bubbles: true,
                        detail: { xlim: [dx0, dx1], ylim: dragArea.ylim, xscale: dragArea.xscale }
                      }));
                    }
                  }
                  dragStart = null;
                  dragArea = null;
                });

                svg.addEventListener("mousemove", function(ev){
                  var pos = clientToSvg(ev);
                  if (!pos) return;
                  var sx = pos.sx, sy = pos.sy;

                  if (dragStart && dragArea) {
                    var bx0 = Math.max(dragArea.x, Math.min(dragStart.sx, sx));
                    var bx1 = Math.min(dragArea.x + dragArea.width, Math.max(dragStart.sx, sx));
                    brushRect.setAttribute("x", bx0);
                    brushRect.setAttribute("width", Math.max(0, bx1 - bx0));
                    return;
                  }

                  var hit = areas.find(function(a){
                    return !a.polar && sx >= a.x && sx <= a.x + a.width && sy >= a.y && sy <= a.y + a.height;
                  });
                  if (!hit) {
                    vline.style.display = "none";
                    hline.style.display = "none";
                    snapRing.style.display = "none";
                    readout.style.display = "none";
                    tooltip.style.display = "none";
                    return;
                  }

                  var nearest = findNearest(sx, sy);
                  var cx = nearest ? nearest.pt[0] : sx;
                  var cy = nearest ? nearest.pt[1] : sy;
                  vline.setAttribute("x1", cx); vline.setAttribute("x2", cx);
                  vline.setAttribute("y1", hit.y); vline.setAttribute("y2", hit.y + hit.height);
                  hline.setAttribute("x1", hit.x); hline.setAttribute("x2", hit.x + hit.width);
                  hline.setAttribute("y1", cy); hline.setAttribute("y2", cy);
                  vline.style.display = ""; hline.style.display = "";

                  if (nearest) {
                    snapRing.setAttribute("cx", cx);
                    snapRing.setAttribute("cy", cy);
                    snapRing.setAttribute("stroke", nearest.series.color || "#{accent}");
                    snapRing.style.display = "";
                    tooltip.innerHTML = '<span style="display:inline-block;width:8px;height:8px;border-radius:50%;background:' + (nearest.series.color || "#{accent}") + ';margin-right:6px;"></span><strong>' + nearest.series.label + '</strong><br/>' + nearest.pt[2] + ' &middot; <strong>' + nearest.pt[3] + '</strong>';
                    tooltip.style.display = "block";
                    var leftPx = ev.clientX - pos.rect.left + 14;
                    var topPx = ev.clientY - pos.rect.top - 16;
                    if (leftPx + 170 > pos.rect.width) leftPx = Math.max(6, leftPx - 190);
                    if (topPx < 6) topPx = 12;
                    tooltip.style.left = leftPx + "px";
                    tooltip.style.top = topPx + "px";
                    readout.style.display = "none";
                  } else {
                    snapRing.style.display = "none";
                    tooltip.style.display = "none";
                    var fx = (sx - hit.x) / hit.width;
                    var fy = 1.0 - (sy - hit.y) / hit.height;
                    var dx = invScale(fx, hit.xlim, hit.xscale);
                    var dy = invScale(fy, hit.ylim, hit.yscale);
                    readout.textContent = "x: " + fmtVal(dx, hit.xscale) + "  y: " + fmtVal(dy, hit.yscale);
                    readout.style.display = "inline-block";
                  }
                });

                svg.addEventListener("mouseleave", function(){
                  vline.style.display = "none";
                  hline.style.display = "none";
                  snapRing.style.display = "none";
                  readout.style.display = "none";
                  tooltip.style.display = "none";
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
