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
        supports_images? raster_scale draw_image with_group
      ].freeze

      # CSP nonce for the inline <style> and <script>, and a link group name: widgets
      # sharing a group zoom together.
      attr_accessor :nonce, :link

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
        has_data = !@svg_backend.interactive_points.empty?
        dark = Color.relative_luminance(t.figure_facecolor) < 0.25
        adaptive = t.adaptive?
        pill_bg = dark ? "rgba(15,17,23,0.96)" : "rgba(24,24,27,0.95)"
        pill_fg = "#faf9f6"
        accent = t.color_at(0)
        chart_label = figure.accessible_title || figure.suptitle || figure.axes.first&.title || "Interactive chart"
        nonce_attr = @nonce ? %( nonce="#{escape_attr(@nonce)}") : ""
        link_attr = @link ? %( data-rbplot-link="#{escape_attr(@link)}") : ""

        light_ui = "--rp-btn-bg:#ffffff;--rp-btn-fg:#18181b;--rp-btn-bdr:#d4d4d8;--rp-tbl-bg:#ffffff;--rp-tbl-head:#f4f4f5;--rp-tbl-bdr:#e4e4e7;--rp-accent:#{accent};"
        dark_ui  = "--rp-btn-bg:#161b26;--rp-btn-fg:#e2e8f0;--rp-btn-bdr:#2d3548;--rp-tbl-bg:#10141c;--rp-tbl-head:#181e2c;--rp-tbl-bdr:#252c3d;--rp-accent:#2dd4bf;"
        ui_vars = if adaptive
                    "##{uid}-wrap{#{light_ui}}\n@media (prefers-color-scheme:dark){##{uid}-wrap{#{dark_ui}}}\n.dark ##{uid}-wrap,[data-theme=\"dark\"] ##{uid}-wrap{#{dark_ui}}\n.light ##{uid}-wrap,[data-theme=\"light\"] ##{uid}-wrap{#{light_ui}}"
                  elsif dark
                    "##{uid}-wrap{#{dark_ui}}"
                  else
                    "##{uid}-wrap{#{light_ui}}"
                  end

        <<~HTML
          <div class="rp-widget" id="#{uid}-wrap" tabindex="0" role="application" aria-roledescription="interactive chart" aria-label="#{escape_attr(chart_label)}. Use Left and Right arrow keys to explore points, Up and Down to switch series, Home and End to jump, T to toggle the data table, and S to hear the series."#{link_attr} style="position:relative;display:inline-block;width:100%;max-width:#{figure.width}px;font-family:#{escape_attr(t.font_family)};user-select:none;outline-offset:3px;">
            <style#{nonce_attr}>
              #{ui_vars}
              ##{uid}-wrap .rp-series path, ##{uid}-wrap .rp-series line, ##{uid}-wrap .rp-series polyline, ##{uid}-wrap .rp-series polygon, ##{uid}-wrap .rp-series rect{vector-effect:non-scaling-stroke;}
              ##{uid}-wrap svg.rp-linkable{cursor:pointer;}
              ##{uid}-wrap:focus-visible{outline:2px solid var(--rp-accent);border-radius:8px;}
              ##{uid}-wrap .rp-sr-live{position:absolute;width:1px;height:1px;padding:0;margin:-1px;overflow:hidden;clip:rect(0,0,0,0);white-space:nowrap;border:0;}
              ##{uid}-wrap .rp-btn{padding:2px 8px;border-radius:5px;border:1px solid var(--rp-btn-bdr);background:var(--rp-btn-bg);color:var(--rp-btn-fg);font-size:11px;line-height:1.4;cursor:pointer;font-family:inherit;transition:border-color 120ms ease,color 120ms ease;}
              ##{uid}-wrap .rp-btn:hover{border-color:var(--rp-accent);color:var(--rp-accent);}
              ##{uid}-wrap .rp-btn[aria-pressed="true"]{background:var(--rp-accent);color:#090b0f;border-color:var(--rp-accent);font-weight:600;}
              ##{uid}-wrap .rp-table-wrap{display:none;max-height:#{[figure.height - 44, 240].max}px;overflow:auto;border:1px solid var(--rp-tbl-bdr);border-radius:8px;background:var(--rp-tbl-bg);color:var(--rp-btn-fg);margin-top:34px;user-select:text;}
              ##{uid}-wrap .rp-table-wrap table{width:100%;border-collapse:collapse;font-size:12px;font-variant-numeric:tabular-nums;}
              ##{uid}-wrap .rp-table-wrap th{position:sticky;top:0;text-align:left;padding:7px 10px;background:var(--rp-tbl-head);border-bottom:1px solid var(--rp-tbl-bdr);font-weight:600;}
              ##{uid}-wrap .rp-table-wrap td{padding:6px 10px;border-bottom:1px solid var(--rp-tbl-bdr);}
              @media (max-width:520px){
                ##{uid}-wrap .rp-toolbar{position:static !important;justify-content:flex-end;flex-wrap:wrap;margin-bottom:6px;}
                ##{uid}-wrap .rp-table-wrap{margin-top:6px;}
              }
            </style>
            <div class="rp-sr-live" aria-live="polite" aria-atomic="true"></div>
            <div class="rp-toolbar" style="position:absolute;top:8px;right:10px;display:flex;gap:5px;align-items:center;z-index:5;">
              <span class="rp-readout" style="display:none;padding:2px 8px;border-radius:4px;font-size:11px;font-variant-numeric:tabular-nums;background:#{pill_bg};color:#{pill_fg};pointer-events:none;"></span>
              <button type="button" class="rp-btn rp-reset" style="display:none;">Reset</button>
              #{has_data ? %(<button type="button" class="rp-btn rp-listen" title="Hear the series as rising and falling pitch (S)">Listen</button><button type="button" class="rp-btn rp-table-btn" aria-pressed="false" title="Toggle accessible data table (T)">Table</button><button type="button" class="rp-btn rp-csv" title="Export CSV">CSV</button>) : ""}
              <button type="button" class="rp-btn rp-dl" title="Download SVG">SVG</button>
            </div>
            <div class="rp-tooltip" style="display:none;position:absolute;pointer-events:none;z-index:6;padding:6px 10px;border-radius:6px;background:#{pill_bg};color:#{pill_fg};font-size:11.5px;line-height:1.4;font-variant-numeric:tabular-nums;box-shadow:0 4px 14px rgba(0,0,0,0.22);white-space:nowrap;"></div>
            #{@svg_backend.to_svg}
            #{has_data ? %(<div class="rp-table-wrap" role="region" aria-label="Chart data table"></div>) : ""}
            <script#{nonce_attr}>
            (function(){
              var wrap = document.getElementById("#{uid}-wrap");
              if (!wrap) return;
              var svg = wrap.querySelector("svg");
              var readout = wrap.querySelector(".rp-readout");
              var tooltip = wrap.querySelector(".rp-tooltip");
              var srLive = wrap.querySelector(".rp-sr-live");
              var resetBtn = wrap.querySelector(".rp-reset");
              var dlBtn = wrap.querySelector(".rp-dl");
              var csvBtn = wrap.querySelector(".rp-csv");
              var tblBtn = wrap.querySelector(".rp-table-btn");
              var tblWrap = wrap.querySelector(".rp-table-wrap");
              var areas = #{areas_json};
              var seriesData = #{series_json};
              var hidden = {};
              var zoomed = false;
              var zoomState = {};
              var linkGroup = wrap.getAttribute("data-rbplot-link");
              var listenBtn = wrap.querySelector(".rp-listen");
              var NS = "http://www.w3.org/2000/svg";
              var MONTHS = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];

              // --- Data-space zoom: series move, markers and text keep their size, ticks are recomputed.
              function frac(v, lim, scale) {
                if (scale === "log" && v > 0 && lim[0] > 0 && lim[1] > 0) {
                  return (Math.log10(v) - Math.log10(lim[0])) / (Math.log10(lim[1]) - Math.log10(lim[0]));
                }
                return (v - lim[0]) / (lim[1] - lim[0]);
              }
              function curXlim(ai) { var z = zoomState[ai]; return z ? [z.d0, z.d1] : areas[ai].xlim; }
              function effX(ai, px) {
                var z = zoomState[ai];
                return (z && ai !== undefined) ? px * z.k + z.tx : px;
              }
              function niceStep(raw) {
                var mag = Math.pow(10, Math.floor(Math.log10(raw)));
                var steps = [1, 2, 2.5, 5, 10];
                for (var i = 0; i < steps.length; i++) { if (steps[i] * mag >= raw * 0.999) return steps[i] * mag; }
                return 10 * mag;
              }
              function fmtTick(v, step) {
                if (Math.abs(v) < step * 1e-9) v = 0;
                if (Math.abs(v) >= 1e6) return Number((v / 1e6).toPrecision(3)) + "M";
                var dec = Math.max(0, -Math.floor(Math.log10(step) + 1e-9) + (String(step / Math.pow(10, Math.floor(Math.log10(step)))).indexOf(".") >= 0 ? 1 : 0));
                return v.toLocaleString("en-US", { minimumFractionDigits: dec, maximumFractionDigits: dec, useGrouping: Math.abs(v) >= 10000 });
              }
              function numberTicks(d0, d1, scale) {
                if (scale === "log" && d0 > 0 && Math.log10(d1 / d0) >= 1.5) {
                  var out = [];
                  for (var e = Math.ceil(Math.log10(d0)); e <= Math.floor(Math.log10(d1)); e++) out.push([Math.pow(10, e), Math.pow(10, e).toLocaleString("en-US")]);
                  return out;
                }
                var step = niceStep((d1 - d0) / 5);
                var ticks = [];
                for (var v = Math.ceil(d0 / step) * step; v <= d1 + step * 1e-9; v += step) ticks.push([v, fmtTick(v, step)]);
                return ticks;
              }
              function dateTicks(d0, d1) {
                var span = d1 - d0, day = 86400;
                var fixed = [1, 5, 15, 30, 60, 300, 900, 1800, 3600, 10800, 21600, 43200, day, 2 * day, 7 * day, 14 * day];
                var ticks = [], i, v, d;
                for (i = 0; i < fixed.length; i++) {
                  if (span / fixed[i] <= 7) {
                    var st = fixed[i];
                    for (v = Math.ceil(d0 / st) * st; v <= d1; v += st) ticks.push(v);
                    break;
                  }
                }
                if (!ticks.length) {
                  var months = [1, 2, 3, 6, 12, 24, 60, 120, 300, 600].find(function(m){ return span / (m * 30.44 * day) <= 7; }) || 1200;
                  d = new Date(d0 * 1000);
                  var y = d.getUTCFullYear(), m = Math.floor(d.getUTCMonth() / Math.min(months, 12)) * Math.min(months, 12);
                  if (months >= 12) { y = Math.floor(y / (months / 12)) * (months / 12); m = 0; }
                  for (var guard = 0; guard < 200; guard++) {
                    v = Date.UTC(y, m, 1) / 1000;
                    if (v > d1) break;
                    if (v >= d0) ticks.push(v);
                    m += months;
                    while (m >= 12) { m -= 12; y += 1; }
                  }
                }
                return ticks.map(function(t, idx){
                  d = new Date(t * 1000);
                  var lbl;
                  if (span < 2 * day) lbl = String(d.getUTCHours()).padStart(2, "0") + ":" + String(d.getUTCMinutes()).padStart(2, "0");
                  else if (span < 120 * day) lbl = MONTHS[d.getUTCMonth()] + " " + d.getUTCDate();
                  else if (span < 3 * 365 * day) lbl = d.getUTCMonth() === 0 || idx === 0 ? MONTHS[d.getUTCMonth()] + " " + d.getUTCFullYear() : MONTHS[d.getUTCMonth()];
                  else lbl = String(d.getUTCFullYear());
                  return [t, lbl];
                });
              }
              function redrawTicks(ai, d0, d1) {
                var a = areas[ai];
                var orig = svg.querySelector('.rp-xaxis[data-area="' + ai + '"]');
                var live = svg.querySelector('.rp-xaxis-live[data-area="' + ai + '"]');
                if (live) live.remove();
                if (!orig) return;
                var proto = orig.querySelector("text"), tickProto = orig.querySelector("line");
                orig.style.display = "none";
                live = document.createElementNS(NS, "g");
                live.setAttribute("class", "rp-xaxis-live");
                live.setAttribute("data-area", ai);
                var ticks = a.xscale === "datetime" ? dateTicks(d0, d1) : numberTicks(d0, d1, a.xscale);
                ticks.forEach(function(tk){
                  var px = a.x + frac(tk[0], [d0, d1], a.xscale) * a.width;
                  if (px < a.x - 0.5 || px > a.x + a.width + 0.5) return;
                  if (tickProto) {
                    var ln = tickProto.cloneNode(false);
                    ln.setAttribute("x1", px); ln.setAttribute("x2", px);
                    live.appendChild(ln);
                  }
                  if (proto) {
                    var tx = proto.cloneNode(false);
                    tx.setAttribute("x", px);
                    tx.removeAttribute("transform");
                    tx.setAttribute("text-anchor", "middle");
                    tx.textContent = tk[1];
                    live.appendChild(tx);
                  }
                });
                orig.parentNode.insertBefore(live, orig.nextSibling);
              }
              function zoomTo(ai, d0, d1, fromLink) {
                var a = areas[ai];
                if (!a || a.polar) return;
                var f0 = frac(d0, a.xlim, a.xscale), f1 = frac(d1, a.xlim, a.xscale);
                if (!(f1 > f0) || !isFinite(f0) || !isFinite(f1)) return;
                var k = 1 / (f1 - f0);
                var tx = a.x - (a.x + f0 * a.width) * k;
                zoomState[ai] = { k: k, tx: tx, d0: d0, d1: d1 };
                svg.querySelectorAll('.rp-series[data-area="' + ai + '"]').forEach(function(g){
                  g.setAttribute("transform", "matrix(" + k + ",0,0,1," + tx + ",0)");
                  g.querySelectorAll("circle, text").forEach(function(el){
                    var cx = parseFloat(el.getAttribute(el.tagName === "circle" ? "cx" : "x")) || 0;
                    el.setAttribute("transform", "matrix(" + (1 / k) + ",0,0,1," + (cx * (1 - 1 / k)) + ",0)");
                  });
                });
                redrawTicks(ai, d0, d1);
                zoomed = true;
                updateResetBtn();
                if (!fromLink && linkGroup) {
                  document.dispatchEvent(new CustomEvent("rbplot:link", { detail: { group: linkGroup, source: wrap.id, xlim: [d0, d1], xscale: a.xscale } }));
                }
              }
              function resetZoom(fromLink) {
                Object.keys(zoomState).forEach(function(ai){
                  svg.querySelectorAll('.rp-series[data-area="' + ai + '"]').forEach(function(g){
                    g.removeAttribute("transform");
                    g.querySelectorAll("circle, text").forEach(function(el){ el.removeAttribute("transform"); });
                  });
                  var live = svg.querySelector('.rp-xaxis-live[data-area="' + ai + '"]');
                  if (live) live.remove();
                  var orig = svg.querySelector('.rp-xaxis[data-area="' + ai + '"]');
                  if (orig) orig.style.display = "";
                });
                zoomState = {};
                zoomed = false;
                if (!fromLink && linkGroup) {
                  document.dispatchEvent(new CustomEvent("rbplot:link", { detail: { group: linkGroup, source: wrap.id, reset: true } }));
                }
              }
              if (linkGroup) {
                document.addEventListener("rbplot:link", function(ev){
                  var d = ev.detail || {};
                  if (d.group !== linkGroup || d.source === wrap.id) return;
                  if (d.reset) { resetZoom(true); updateResetBtn(); return; }
                  areas.forEach(function(a, ai){ if (!a.polar && a.xscale === d.xscale) zoomTo(ai, d.xlim[0], d.xlim[1], true); });
                });
              }

              // --- Sonification: pitch follows the series from left to right.
              var audioCtx = null;
              function sonify(series) {
                if (!series || !series.points.length) return;
                var AC = window.AudioContext || window.webkitAudioContext;
                if (!AC) { announce("Audio is not available in this browser"); return; }
                audioCtx = audioCtx || new AC();
                var pts = series.points.slice().sort(function(p, q){ return p[0] - q[0]; });
                var ys = pts.map(function(p){ return p[1]; });
                var top = Math.min.apply(null, ys), bottom = Math.max.apply(null, ys);
                var dur = Math.min(4, Math.max(1.5, pts.length * 0.03));
                var osc = audioCtx.createOscillator(), gain = audioCtx.createGain();
                var t0 = audioCtx.currentTime + 0.05;
                osc.type = "sine";
                pts.forEach(function(p, i){
                  var f = bottom === top ? 0.5 : (bottom - p[1]) / (bottom - top);
                  osc.frequency.setValueAtTime(220 * Math.pow(4, f), t0 + dur * i / Math.max(1, pts.length - 1));
                });
                gain.gain.setValueAtTime(0.0001, t0);
                gain.gain.exponentialRampToValueAtTime(0.18, t0 + 0.05);
                gain.gain.setValueAtTime(0.18, t0 + dur - 0.08);
                gain.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
                osc.connect(gain); gain.connect(audioCtx.destination);
                osc.start(t0); osc.stop(t0 + dur + 0.02);
                announce("Playing " + series.label + ": higher pitch means higher values");
              }
              function sonifyCurrent() {
                var visible = seriesData.filter(function(s){ return !hidden[s.id] && s.points.length > 0; });
                sonify(visible[Math.min(kbSeries, visible.length - 1)]);
              }
              if (listenBtn) listenBtn.addEventListener("click", sonifyCurrent);
              var tableOpen = false;
              var tableBuilt = false;
              var kbSeries = 0;
              var kbPoint = -1;

              function esc(s) {
                return String(s).replace(/[&<>"]/g, function(c){ return ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'})[c]; });
              }

              function announce(msg) {
                if (srLive) srLive.textContent = msg;
              }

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

              function toggleTable(forceState) {
                if (!tblBtn || !tblWrap) return;
                tableOpen = typeof forceState === "boolean" ? forceState : !tableOpen;
                tblBtn.setAttribute("aria-pressed", tableOpen ? "true" : "false");
                if (tableOpen && !tableBuilt) {
                  var html = '<table><thead><tr><th scope="col">Series</th><th scope="col">X</th><th scope="col">Y</th></tr></thead><tbody>';
                  seriesData.forEach(function(s){
                    s.points.forEach(function(p){
                      html += '<tr><td><span style="display:inline-block;width:8px;height:8px;border-radius:50%;background:' + esc(s.color || "#{accent}") + ';margin-right:6px;"></span>' + esc(s.label) + '</td><td>' + esc(p[2]) + '</td><td><strong>' + esc(p[3]) + '</strong></td></tr>';
                    });
                  });
                  html += '</tbody></table>';
                  tblWrap.innerHTML = html;
                  tableBuilt = true;
                }
                svg.style.display = tableOpen ? "none" : "";
                tblWrap.style.display = tableOpen ? "block" : "none";
                if (tableOpen) {
                  tooltip.style.display = "none";
                  readout.style.display = "none";
                }
                announce(tableOpen ? "Showing accessible data table view" : "Showing interactive chart view");
              }

              if (tblBtn) tblBtn.addEventListener("click", function(){ toggleTable(); });

              function resetAll() {
                hidden = {};
                kbPoint = -1;
                resetZoom(false);
                syncLegend();
                if (tableOpen) toggleTable(false);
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

                function clearHover() {
                  vline.style.display = "none";
                  hline.style.display = "none";
                  snapRing.style.display = "none";
                  readout.style.display = "none";
                  tooltip.style.display = "none";
                }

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

                function svgToWrapPx(sx, sy) {
                  var rect = svg.getBoundingClientRect();
                  var vb = svg.viewBox.baseVal;
                  if (!rect.width || !vb.width) return { x: 16, y: 16, w: 300 };
                  return {
                    x: ((sx - vb.x) / vb.width) * rect.width,
                    y: ((sy - vb.y) / vb.height) * rect.height,
                    w: rect.width
                  };
                }

                function showSnappedPoint(series, pt, hitArea, labelNote) {
                  var cx = effX(series.area, pt[0]), cy = pt[1];
                  if (hitArea) {
                    vline.setAttribute("x1", cx); vline.setAttribute("x2", cx);
                    vline.setAttribute("y1", hitArea.y); vline.setAttribute("y2", hitArea.y + hitArea.height);
                    hline.setAttribute("x1", hitArea.x); hline.setAttribute("x2", hitArea.x + hitArea.width);
                    hline.setAttribute("y1", cy); hline.setAttribute("y2", cy);
                    vline.style.display = ""; hline.style.display = "";
                  }
                  snapRing.setAttribute("cx", cx);
                  snapRing.setAttribute("cy", cy);
                  snapRing.setAttribute("stroke", series.color || "#{accent}");
                  snapRing.style.display = "";
                  var body = pt[4] ? esc(pt[4]) : '<strong>' + esc(series.label) + '</strong><br/>' + esc(pt[2]) + ' &middot; <strong>' + esc(pt[3]) + '</strong>';
                  tooltip.innerHTML = '<span style="display:inline-block;width:8px;height:8px;border-radius:50%;background:' + esc(series.color || "#{accent}") + ';margin-right:6px;"></span>' + body;
                  svg.classList.toggle("rp-linkable", !!pt[5]);
                  tooltip.style.display = "block";
                  var pos = svgToWrapPx(cx, cy);
                  var leftPx = pos.x + 14;
                  var topPx = pos.y - 16;
                  if (leftPx + 180 > pos.w) leftPx = Math.max(6, pos.x - 185);
                  if (topPx < 6) topPx = 12;
                  tooltip.style.left = leftPx + "px";
                  tooltip.style.top = topPx + "px";
                  readout.style.display = "none";
                  if (labelNote) announce(labelNote);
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
                      var d = Math.hypot(effX(s.area, p[0]) - sx, p[1] - sy);
                      if (d < bestD) { bestD = d; best = { series: s, pt: p }; }
                    }
                  });
                  return best;
                }

                // Chartability / Data Navigator Keyboard Exploration
                wrap.addEventListener("keydown", function(ev){
                  if (ev.key === "t" || ev.key === "T") {
                    if (tblBtn) { ev.preventDefault(); toggleTable(); }
                    return;
                  }
                  if (ev.key === "s" || ev.key === "S") {
                    if (listenBtn) { ev.preventDefault(); sonifyCurrent(); }
                    return;
                  }
                  if (ev.key === "Escape") {
                    ev.preventDefault();
                    clearHover();
                    if (tableOpen) toggleTable(false);
                    return;
                  }
                  if (tableOpen) return;
                  var visible = seriesData.filter(function(s){ return !hidden[s.id] && s.points.length > 0; });
                  if (visible.length === 0) return;

                  if (ev.key === "ArrowRight" || ev.key === "ArrowLeft" || ev.key === "ArrowUp" || ev.key === "ArrowDown" || ev.key === "Home" || ev.key === "End") {
                    ev.preventDefault();
                    if (kbSeries >= visible.length) kbSeries = 0;
                    var s = visible[kbSeries];
                    if (ev.key === "ArrowUp" || ev.key === "ArrowDown") {
                      kbSeries = (kbSeries + (ev.key === "ArrowDown" ? 1 : -1) + visible.length) % visible.length;
                      s = visible[kbSeries];
                      kbPoint = Math.min(Math.max(kbPoint, 0), s.points.length - 1);
                    } else if (ev.key === "Home") {
                      kbPoint = 0;
                    } else if (ev.key === "End") {
                      kbPoint = s.points.length - 1;
                    } else if (ev.key === "ArrowRight") {
                      kbPoint = kbPoint < 0 ? 0 : (kbPoint + 1) % s.points.length;
                    } else if (ev.key === "ArrowLeft") {
                      kbPoint = kbPoint <= 0 ? s.points.length - 1 : kbPoint - 1;
                    }
                    var pt = s.points[kbPoint];
                    var hit = areas[s.area] || areas[0];
                    showSnappedPoint(s, pt, hit, s.label + ", x " + pt[2] + ", y " + pt[3] + ", point " + (kbPoint + 1) + " of " + s.points.length);
                  }
                });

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
                      var ai = areas.indexOf(dragArea);
                      var lim = curXlim(ai);
                      var fx0 = (x0 - dragArea.x) / dragArea.width;
                      var fx1 = (x1 - dragArea.x) / dragArea.width;
                      var dx0 = invScale(fx0, lim, dragArea.xscale);
                      var dx1 = invScale(fx1, lim, dragArea.xscale);
                      zoomTo(ai, dx0, dx1, false);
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
                  if (!hit) { clearHover(); return; }

                  var nearest = findNearest(sx, sy);
                  if (nearest) {
                    showSnappedPoint(nearest.series, nearest.pt, hit, null);
                  } else {
                    vline.setAttribute("x1", sx); vline.setAttribute("x2", sx);
                    vline.setAttribute("y1", hit.y); vline.setAttribute("y2", hit.y + hit.height);
                    hline.setAttribute("x1", hit.x); hline.setAttribute("x2", hit.x + hit.width);
                    hline.setAttribute("y1", sy); hline.setAttribute("y2", sy);
                    vline.style.display = ""; hline.style.display = "";
                    snapRing.style.display = "none";
                    tooltip.style.display = "none";
                    var fx = (sx - hit.x) / hit.width;
                    var fy = 1.0 - (sy - hit.y) / hit.height;
                    var dx = invScale(fx, curXlim(areas.indexOf(hit)), hit.xscale);
                    var dy = invScale(fy, hit.ylim, hit.yscale);
                    readout.textContent = "x: " + fmtVal(dx, hit.xscale) + "  y: " + fmtVal(dy, hit.yscale);
                    readout.style.display = "inline-block";
                  }
                });

                svg.addEventListener("mouseleave", clearHover);

                svg.addEventListener("click", function(ev){
                  var pos = clientToSvg(ev);
                  if (!pos) return;
                  var nearest = findNearest(pos.sx, pos.sy);
                  if (!nearest || !nearest.pt[5]) return;
                  if (window.Turbo && window.Turbo.visit) window.Turbo.visit(nearest.pt[5]);
                  else window.location.href = nearest.pt[5];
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
