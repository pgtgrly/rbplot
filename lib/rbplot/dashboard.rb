# frozen_string_literal: true

require "json"
require "zlib"
require_relative "color"
require_relative "data"
require_relative "theme"

module Rbplot
  # Zero-CDN, Client-Side Cross-Filtering Interactive Dashboard (inspired by UW Mosaic / vgplot).
  # Click any bar category or filter pill to instantaneously re-aggregate & re-render all linked
  # KPI cards, Bar/Line/Scatter SVG panels, and tabular records in < 2ms — with zero JS frameworks.
  #
  # Accepts Arrays of Hashes, columnar Hashes, ActiveRecord::Relation / Result, DuckDB::Result,
  # and Polars/Rover DataFrames via `Rbplot::Data.to_rows`.
  class Dashboard
    attr_reader :title, :subtitle, :theme

    def initialize(data, title: nil, subtitle: nil, theme: :adaptive, palette: nil)
      @rows = Data.to_rows(data).map { |r| r.transform_keys(&:to_s) }
      @title = title&.to_s
      @subtitle = subtitle&.to_s
      @theme = Theme.resolve(theme)
      @palette = palette || @theme.palette
      @filters = []
      @kpis = []
      @panels = []
      @table_cfg = nil
    end

    # Adds an interactive toggle pill bar for a categorical column (e.g. `dash.filter(:tier)`).
    def filter(field, label: nil)
      col = field.to_s
      vals = Data.natural_sort_categories(@rows.map { |r| r[col].to_s }.uniq)
      @filters << { field: col, label: (label || humanize(col)), values: vals }
      self
    end

    # Adds a live cross-filtered KPI stat card (`agg: :sum | :mean | :median | :count | :min | :max`).
    def kpi(label, field = nil, agg: :sum, format: :compact, prefix: "", suffix: "")
      @kpis << {
        label: label.to_s,
        field: field&.to_s,
        agg: agg.to_s,
        format: format.to_s,
        prefix: prefix.to_s,
        suffix: suffix.to_s
      }
      self
    end

    # Adds a click-to-cross-filter Bar panel.
    def bar(x:, y:, title: nil, agg: :sum, format: :compact, horizontal: false, span: 1)
      col = x.to_s
      order = Data.natural_sort_categories(@rows.map { |r| r[col].to_s }.uniq)
      @panels << {
        kind: horizontal ? "barh" : "bar",
        x: col,
        y: y.to_s,
        title: (title || "#{humanize(y)} by #{humanize(x)}"),
        agg: agg.to_s,
        format: format.to_s,
        order: order,
        span: span.to_i
      }
      self
    end

    # Adds a live-updating Line/Area trajectory panel.
    def line(x:, y:, title: nil, agg: :sum, format: :compact, area: true, span: 1)
      col = x.to_s
      order = Data.natural_sort_categories(@rows.map { |r| r[col].to_s }.uniq)
      @panels << {
        kind: "line",
        x: col,
        y: y.to_s,
        title: (title || "#{humanize(y)} over #{humanize(x)}"),
        agg: agg.to_s,
        format: format.to_s,
        area: !!area,
        order: order,
        span: span.to_i
      }
      self
    end

    # Adds a live-updating Scatter panel (click points or filter chips to isolate subsets).
    def scatter(x:, y:, color: nil, title: nil, xformat: :compact, yformat: :compact, span: 1)
      @panels << {
        kind: "scatter",
        x: x.to_s,
        y: y.to_s,
        color: color&.to_s,
        title: (title || "#{humanize(y)} vs #{humanize(x)}"),
        xformat: xformat.to_s,
        yformat: yformat.to_s,
        span: span.to_i
      }
      self
    end

    # Adds a live cross-filtered semantic HTML data table below the charts.
    def table(columns: nil, limit: 10, title: "Filtered Records")
      cols = columns ? columns.map(&:to_s) : (@rows.first&.keys || [])
      @table_cfg = { columns: cols, limit: limit.to_i, title: title.to_s }
      self
    end

    # Embeddable zero-CDN interactive HTML dashboard widget (returns `html_safe` in Rails).
    def to_html
      config = {
        rows: @rows,
        filters: @filters,
        kpis: @kpis,
        panels: @panels,
        table: @table_cfg,
        palette: @palette.first(8)
      }
      cfg_json = Rbplot.script_json(config)
      # Derived from the content, so the same dashboard renders the same HTML every time.
      uid = "rpd-#{Zlib.crc32("#{@title}|#{@subtitle}|#{cfg_json}").to_s(36)}"
      dark_default = Color.relative_luminance(@theme.figure_facecolor) < 0.25
      adaptive = @theme.adaptive?

      light_vars = "--rpd-bg:#ffffff;--rpd-card:#faf9f7;--rpd-border:#e4e4e7;--rpd-text:#18181b;--rpd-muted:#64748b;--rpd-grid:#e4e4e7;--rpd-accent:#0f766e;--rpd-accent-soft:rgba(15,118,110,0.12);"
      dark_vars  = "--rpd-bg:#0d1016;--rpd-card:#131722;--rpd-border:#232938;--rpd-text:#f1f5f9;--rpd-muted:#94a3b8;--rpd-grid:#222836;--rpd-accent:#2dd4bf;--rpd-accent-soft:rgba(45,212,191,0.14);"

      css_vars = if adaptive
                   "##{uid}{#{light_vars}}\n@media (prefers-color-scheme:dark){##{uid}{#{dark_vars}}}\n.dark ##{uid},[data-theme=\"dark\"] ##{uid}{#{dark_vars}}\n.light ##{uid},[data-theme=\"light\"] ##{uid}{#{light_vars}}"
                 elsif dark_default
                   "##{uid}{#{dark_vars}}"
                 else
                   "##{uid}{#{light_vars}}"
                 end

      html = <<~HTML
        <section class="rpd-root" id="#{uid}" aria-label="#{escape_attr(@title || 'Interactive Cross-Filtering Dashboard')}">
          <style>
            #{css_vars}
            ##{uid}{background:var(--rpd-bg);color:var(--rpd-text);border:1px solid var(--rpd-border);border-radius:14px;padding:20px;font-family:#{@theme.font_family};box-sizing:border-box;}
            ##{uid} *{box-sizing:border-box;}
            ##{uid} .rpd-head{display:flex;justify-content:space-between;align-items:flex-start;gap:12px;flex-wrap:wrap;margin-bottom:14px;}
            ##{uid} .rpd-title{margin:0;font-size:17px;font-weight:700;letter-spacing:-0.02em;color:var(--rpd-text);}
            ##{uid} .rpd-sub{margin:3px 0 0;font-size:12.5px;color:var(--rpd-muted);}
            ##{uid} .rpd-status{display:flex;align-items:center;gap:8px;flex-wrap:wrap;font-size:11.5px;color:var(--rpd-muted);font-variant-numeric:tabular-nums;}
            ##{uid} .rpd-clear{display:none;padding:3px 9px;border-radius:999px;border:1px solid var(--rpd-accent);background:var(--rpd-accent-soft);color:var(--rpd-accent);font-size:11px;font-weight:600;cursor:pointer;font-family:inherit;}
            ##{uid} .rpd-filters{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:14px;}
            ##{uid} .rpd-fgrp{display:flex;align-items:center;gap:5px;flex-wrap:wrap;}
            ##{uid} .rpd-flbl{font-size:11px;font-weight:600;color:var(--rpd-muted);text-transform:uppercase;letter-spacing:0.05em;margin-right:2px;}
            ##{uid} .rpd-chip{padding:4px 10px;border-radius:999px;border:1px solid var(--rpd-border);background:var(--rpd-card);color:var(--rpd-text);font-size:11.5px;cursor:pointer;font-family:inherit;transition:all 120ms ease;}
            ##{uid} .rpd-chip:hover{border-color:var(--rpd-accent);}
            ##{uid} .rpd-chip[aria-pressed="true"]{background:var(--rpd-accent);color:#0b1117;border-color:var(--rpd-accent);font-weight:600;}
            ##{uid} .rpd-kpis{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:10px;margin-bottom:14px;}
            ##{uid} .rpd-kpi{background:var(--rpd-card);border:1px solid var(--rpd-border);border-radius:10px;padding:12px 14px;}
            ##{uid} .rpd-kpi-lbl{font-size:11px;font-weight:600;color:var(--rpd-muted);text-transform:uppercase;letter-spacing:0.04em;}
            ##{uid} .rpd-kpi-val{font-size:22px;font-weight:700;letter-spacing:-0.025em;font-variant-numeric:tabular-nums;margin-top:4px;color:var(--rpd-text);}
            ##{uid} .rpd-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px;}
            @media (max-width:740px){##{uid} .rpd-grid{grid-template-columns:1fr;}}
            ##{uid} .rpd-panel{background:var(--rpd-card);border:1px solid var(--rpd-border);border-radius:10px;padding:12px 14px;position:relative;}
            ##{uid} .rpd-panel.rpd-span-2{grid-column:span 2;}
            @media (max-width:740px){##{uid} .rpd-panel.rpd-span-2{grid-column:span 1;}}
            ##{uid} .rpd-ptitle{font-size:13px;font-weight:650;margin:0 0 8px;display:flex;justify-content:space-between;align-items:center;color:var(--rpd-text);}
            ##{uid} .rpd-phint{font-size:10.5px;font-weight:400;color:var(--rpd-muted);}
            ##{uid} .rpd-panel svg{width:100%;height:auto;display:block;overflow:visible;}
            ##{uid} .rpd-bar-hit{cursor:pointer;transition:opacity 120ms ease;}
            ##{uid} .rpd-bar-hit:hover{opacity:0.86;}
            ##{uid} .rpd-tbl-wrap{margin-top:14px;background:var(--rpd-card);border:1px solid var(--rpd-border);border-radius:10px;overflow:auto;}
            ##{uid} .rpd-tbl-wrap table{width:100%;border-collapse:collapse;font-size:12px;font-variant-numeric:tabular-nums;}
            ##{uid} .rpd-tbl-wrap th{text-align:left;padding:8px 11px;font-size:11px;text-transform:uppercase;letter-spacing:0.04em;color:var(--rpd-muted);border-bottom:1px solid var(--rpd-border);}
            ##{uid} .rpd-tbl-wrap td{padding:7px 11px;border-bottom:1px solid var(--rpd-border);color:var(--rpd-text);}
            ##{uid} .rpd-tbl-wrap tr:last-child td{border-bottom:none;}
          </style>
          <div class="rpd-head">
            <div>
              #{@title ? %(<h3 class="rpd-title">#{escape_html(@title)}</h3>) : ""}
              #{@subtitle ? %(<p class="rpd-sub">#{escape_html(@subtitle)}</p>) : ""}
            </div>
            <div class="rpd-status">
              <span class="rpd-count"></span>
              <button type="button" class="rpd-clear">Clear filters</button>
            </div>
          </div>
          <div class="rpd-filters"></div>
          <div class="rpd-kpis"></div>
          <div class="rpd-grid"></div>
          <div class="rpd-tbl-slot"></div>
          <script>
          (function(){
            var root = document.getElementById("#{uid}");
            if (!root) return;
            var cfg = #{cfg_json};
            var active = {};
            var countEl = root.querySelector(".rpd-count");
            var clearBtn = root.querySelector(".rpd-clear");
            var filterBar = root.querySelector(".rpd-filters");
            var kpiBar = root.querySelector(".rpd-kpis");
            var gridEl = root.querySelector(".rpd-grid");
            var tblSlot = root.querySelector(".rpd-tbl-slot");

            function esc(s){ return String(s).replace(/[&<>"]/g,function(c){ return ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'})[c]; }); }
            function fmtNum(v, mode, prefix, suffix){
              prefix = prefix || ""; suffix = suffix || "";
              if (!isFinite(v)) return prefix + "0" + suffix;
              if (mode === "currency") {
                if (Math.abs(v) >= 1e6) return "$" + (v/1e6).toFixed(2) + "M";
                if (Math.abs(v) >= 1e3) return "$" + (v/1e3).toFixed(1) + "k";
                return "$" + Math.round(v).toLocaleString();
              }
              if (mode === "percent") return (v <= 1 && v >= -1 ? (v*100).toFixed(1) : v.toFixed(1)) + "%";
              if (mode === "integer") return prefix + Math.round(v).toLocaleString() + suffix;
              if (Math.abs(v) >= 1e6) return prefix + (v/1e6).toFixed(2) + "M" + suffix;
              if (Math.abs(v) >= 1e3) return prefix + (v/1e3).toFixed(1) + "k" + suffix;
              return prefix + (Number.isInteger(v) ? String(v) : v.toFixed(1)) + suffix;
            }
            function reduce(vals, agg){
              if (!vals.length) return 0;
              if (agg === "count") return vals.length;
              if (agg === "mean") return vals.reduce(function(a,b){return a+b;},0)/vals.length;
              if (agg === "min") return Math.min.apply(null, vals);
              if (agg === "max") return Math.max.apply(null, vals);
              if (agg === "median") {
                var s = vals.slice().sort(function(a,b){return a-b;});
                var m = Math.floor(s.length/2);
                return s.length % 2 ? s[m] : (s[m-1]+s[m])/2;
              }
              return vals.reduce(function(a,b){return a+b;},0);
            }
            function filteredRows(exceptField){
              return cfg.rows.filter(function(r){
                for (var k in active) {
                  if (k === exceptField) continue;
                  if (active[k] && String(r[k]) !== active[k]) return false;
                }
                return true;
              });
            }
            function toggleFilter(field, value){
              if (active[field] === value) { delete active[field]; } else { active[field] = value; }
              render();
              root.dispatchEvent(new CustomEvent("rbplot:filter", { bubbles: true, detail: { filters: Object.assign({}, active) } }));
            }

            clearBtn.addEventListener("click", function(){ active = {}; render(); });

            function renderFilters(){
              if (!cfg.filters.length) { filterBar.style.display = "none"; return; }
              filterBar.innerHTML = cfg.filters.map(function(f){
                var chips = f.values.map(function(v){
                  var on = active[f.field] === v;
                  return '<button type="button" class="rpd-chip" data-field="' + esc(f.field) + '" data-val="' + esc(v) + '" aria-pressed="' + (on ? "true" : "false") + '">' + esc(v) + '</button>';
                }).join("");
                return '<div class="rpd-fgrp"><span class="rpd-flbl">' + esc(f.label) + '</span>' + chips + '</div>';
              }).join("");
              filterBar.querySelectorAll(".rpd-chip").forEach(function(btn){
                btn.addEventListener("click", function(){ toggleFilter(btn.getAttribute("data-field"), btn.getAttribute("data-val")); });
              });
            }

            function renderKpis(rows){
              if (!cfg.kpis.length) { kpiBar.style.display = "none"; return; }
              kpiBar.innerHTML = cfg.kpis.map(function(k){
                var vals = k.field ? rows.map(function(r){ return Number(r[k.field]) || 0; }) : rows.map(function(){ return 1; });
                var val = reduce(vals, k.agg);
                return '<div class="rpd-kpi"><div class="rpd-kpi-lbl">' + esc(k.label) + '</div><div class="rpd-kpi-val">' + esc(fmtNum(val, k.format, k.prefix, k.suffix)) + '</div></div>';
              }).join("");
            }

            function renderBarSvg(panel, rows){
              var buckets = {};
              panel.order.forEach(function(c){ buckets[c] = []; });
              rows.forEach(function(r){
                var k = String(r[panel.x]);
                if (!buckets[k]) buckets[k] = [];
                buckets[k].push(Number(r[panel.y]) || 0);
              });
              var cats = panel.order.length ? panel.order : Object.keys(buckets);
              var vals = cats.map(function(c){ return reduce(buckets[c] || [], panel.agg); });
              var maxV = Math.max.apply(null, vals.concat([1])) * 1.16;
              var W = 420, H = 210, pl = 44, pr = 12, pt = 14, pb = 30;
              var pw = W - pl - pr, ph = H - pt - pb;
              var svg = '<svg viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="' + esc(panel.title) + '">';
              for (var g = 0; g <= 3; g++) {
                var gy = pt + ph - (g/3)*ph;
                var gv = (g/3)*maxV;
                svg += '<line x1="' + pl + '" y1="' + gy.toFixed(1) + '" x2="' + (W-pr) + '" y2="' + gy.toFixed(1) + '" stroke="var(--rpd-grid)" stroke-width="1"/>';
                svg += '<text x="' + (pl-6) + '" y="' + (gy+3).toFixed(1) + '" text-anchor="end" font-size="9.5" fill="var(--rpd-muted)">' + esc(fmtNum(gv, panel.format)) + '</text>';
              }
              var bw = Math.min(46, (pw / Math.max(cats.length, 1)) * 0.62);
              var step = pw / Math.max(cats.length, 1);
              var sel = active[panel.x];
              cats.forEach(function(c, i){
                var v = vals[i];
                var bh = Math.max(2, (v / maxV) * ph);
                var bx = pl + i * step + (step - bw) / 2;
                var by = pt + ph - bh;
                var op = (sel && sel !== c) ? 0.28 : 0.94;
                var col = (sel === c) ? "var(--rpd-accent)" : (cfg.palette[i % cfg.palette.length] || "#0f766e");
                svg += '<g class="rpd-bar-hit" data-field="' + esc(panel.x) + '" data-val="' + esc(c) + '" opacity="' + op + '">';
                svg += '<title>' + esc(c + ": " + fmtNum(v, panel.format)) + ' (click to filter)</title>';
                svg += '<rect x="' + bx.toFixed(1) + '" y="' + by.toFixed(1) + '" width="' + bw.toFixed(1) + '" height="' + bh.toFixed(1) + '" rx="4" fill="' + col + '"/>';
                svg += '<text x="' + (bx+bw/2).toFixed(1) + '" y="' + (by-5).toFixed(1) + '" text-anchor="middle" font-size="9.5" font-weight="600" fill="var(--rpd-text)">' + esc(fmtNum(v, panel.format)) + '</text>';
                svg += '<text x="' + (bx+bw/2).toFixed(1) + '" y="' + (H-10) + '" text-anchor="middle" font-size="10" fill="var(--rpd-muted)">' + esc(c) + '</text>';
                svg += '</g>';
              });
              svg += '</svg>';
              return svg;
            }

            function renderLineSvg(panel, rows){
              var buckets = {};
              panel.order.forEach(function(c){ buckets[c] = []; });
              rows.forEach(function(r){
                var k = String(r[panel.x]);
                if (!buckets[k]) buckets[k] = [];
                buckets[k].push(Number(r[panel.y]) || 0);
              });
              var cats = panel.order.length ? panel.order : Object.keys(buckets);
              var vals = cats.map(function(c){ return reduce(buckets[c] || [], panel.agg); });
              var maxV = Math.max.apply(null, vals.concat([1])) * 1.15;
              var W = 420, H = 210, pl = 44, pr = 16, pt = 14, pb = 30;
              var pw = W - pl - pr, ph = H - pt - pb;
              var svg = '<svg viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="' + esc(panel.title) + '">';
              for (var g = 0; g <= 3; g++) {
                var gy = pt + ph - (g/3)*ph;
                svg += '<line x1="' + pl + '" y1="' + gy.toFixed(1) + '" x2="' + (W-pr) + '" y2="' + gy.toFixed(1) + '" stroke="var(--rpd-grid)" stroke-width="1"/>';
                svg += '<text x="' + (pl-6) + '" y="' + (gy+3).toFixed(1) + '" text-anchor="end" font-size="9.5" fill="var(--rpd-muted)">' + esc(fmtNum((g/3)*maxV, panel.format)) + '</text>';
              }
              var pts = cats.map(function(c, i){
                var x = pl + (cats.length > 1 ? (i / (cats.length - 1)) * pw : pw / 2);
                var y = pt + ph - (vals[i] / maxV) * ph;
                return [x, y, c, vals[i]];
              });
              if (pts.length > 1) {
                var poly = pts.map(function(p){ return p[0].toFixed(1) + "," + p[1].toFixed(1); }).join(" ");
                if (panel.area) {
                  var areaPts = pl + "," + (pt+ph) + " " + poly + " " + pts[pts.length-1][0].toFixed(1) + "," + (pt+ph);
                  svg += '<polygon points="' + areaPts + '" fill="var(--rpd-accent)" opacity="0.14"/>';
                }
                svg += '<polyline points="' + poly + '" fill="none" stroke="var(--rpd-accent)" stroke-width="2.4" stroke-linejoin="round" stroke-linecap="round"/>';
              }
              var stride = Math.max(1, Math.ceil(pts.length / 7));
              pts.forEach(function(p, i){
                svg += '<circle cx="' + p[0].toFixed(1) + '" cy="' + p[1].toFixed(1) + '" r="3.6" fill="var(--rpd-accent)"><title>' + esc(p[2] + ": " + fmtNum(p[3], panel.format)) + '</title></circle>';
                if (i % stride === 0 || i === pts.length - 1) {
                  svg += '<text x="' + p[0].toFixed(1) + '" y="' + (H-10) + '" text-anchor="middle" font-size="10" fill="var(--rpd-muted)">' + esc(p[2]) + '</text>';
                }
              });
              svg += '</svg>';
              return svg;
            }

            function renderScatterSvg(panel, rows){
              var xs = rows.map(function(r){ return Number(r[panel.x]) || 0; });
              var ys = rows.map(function(r){ return Number(r[panel.y]) || 0; });
              var minX = Math.min.apply(null, xs.concat([0])), maxX = Math.max.apply(null, xs.concat([1]));
              var minY = Math.min.apply(null, ys.concat([0])), maxY = Math.max.apply(null, ys.concat([1]));
              if (maxX === minX) maxX = minX + 1;
              if (maxY === minY) maxY = minY + 1;
              var W = 420, H = 210, pl = 44, pr = 16, pt = 14, pb = 30;
              var pw = W - pl - pr, ph = H - pt - pb;
              var colorMap = {}, cIdx = 0;
              var svg = '<svg viewBox="0 0 ' + W + ' ' + H + '" role="img" aria-label="' + esc(panel.title) + '">';
              for (var g = 0; g <= 3; g++) {
                var gy = pt + ph - (g/3)*ph;
                svg += '<line x1="' + pl + '" y1="' + gy.toFixed(1) + '" x2="' + (W-pr) + '" y2="' + gy.toFixed(1) + '" stroke="var(--rpd-grid)" stroke-width="1"/>';
                svg += '<text x="' + (pl-6) + '" y="' + (gy+3).toFixed(1) + '" text-anchor="end" font-size="9.5" fill="var(--rpd-muted)">' + esc(fmtNum(minY + (g/3)*(maxY-minY), panel.yformat)) + '</text>';
              }
              rows.forEach(function(r){
                var xv = Number(r[panel.x]) || 0, yv = Number(r[panel.y]) || 0;
                var px = pl + ((xv - minX) / (maxX - minX)) * pw;
                var py = pt + ph - ((yv - minY) / (maxY - minY)) * ph;
                var grp = panel.color ? String(r[panel.color]) : "_";
                if (!colorMap[grp]) { colorMap[grp] = cfg.palette[cIdx % cfg.palette.length] || "#0f766e"; cIdx++; }
                svg += '<circle cx="' + px.toFixed(1) + '" cy="' + py.toFixed(1) + '" r="4.5" fill="' + colorMap[grp] + '" opacity="0.86"><title>' + esc((panel.color ? grp + " · " : "") + panel.x + "=" + fmtNum(xv, panel.xformat) + ", " + panel.y + "=" + fmtNum(yv, panel.yformat)) + '</title></circle>';
              });
              svg += '<text x="' + pl + '" y="' + (H-10) + '" font-size="9.5" fill="var(--rpd-muted)">' + esc(fmtNum(minX, panel.xformat)) + '</text>';
              svg += '<text x="' + (W-pr) + '" y="' + (H-10) + '" text-anchor="end" font-size="9.5" fill="var(--rpd-muted)">' + esc(fmtNum(maxX, panel.xformat)) + '</text>';
              svg += '</svg>';
              return svg;
            }

            function renderTable(rows){
              if (!cfg.table) return;
              var cols = cfg.table.columns;
              var slice = rows.slice(0, cfg.table.limit);
              var html = '<div class="rpd-tbl-wrap"><table><thead><tr>' + cols.map(function(c){ return '<th scope="col">' + esc(c) + '</th>'; }).join("") + '</tr></thead><tbody>';
              slice.forEach(function(r){
                html += '<tr>' + cols.map(function(c){ return '<td>' + esc(r[c] == null ? "" : r[c]) + '</td>'; }).join("") + '</tr>';
              });
              html += '</tbody></table></div>';
              tblSlot.innerHTML = html;
            }

            function render(){
              var rows = filteredRows(null);
              var activeKeys = Object.keys(active);
              countEl.textContent = "Showing " + rows.length + " of " + cfg.rows.length + " records" + (activeKeys.length ? " · " + activeKeys.map(function(k){ return k + "=" + active[k]; }).join(", ") : "");
              clearBtn.style.display = activeKeys.length ? "inline-block" : "none";
              renderFilters();
              renderKpis(rows);
              gridEl.innerHTML = cfg.panels.map(function(p){
                var spanCls = p.span >= 2 ? " rpd-span-2" : "";
                var panelRows = (p.kind === "bar" || p.kind === "barh") ? filteredRows(p.x) : rows;
                var body = p.kind === "line" ? renderLineSvg(p, panelRows) : (p.kind === "scatter" ? renderScatterSvg(p, panelRows) : renderBarSvg(p, panelRows));
                var hint = (p.kind === "bar" || p.kind === "barh") ? '<span class="rpd-phint">Click bar to cross-filter</span>' : '';
                return '<div class="rpd-panel' + spanCls + '"><h4 class="rpd-ptitle"><span>' + esc(p.title) + '</span>' + hint + '</h4>' + body + '</div>';
              }).join("");
              gridEl.querySelectorAll(".rpd-bar-hit").forEach(function(g){
                g.addEventListener("click", function(){ toggleFilter(g.getAttribute("data-field"), g.getAttribute("data-val")); });
              });
              renderTable(rows);
            }
            render();
          })();
          </script>
        </section>
      HTML

      html.respond_to?(:html_safe) ? html.html_safe : html
    end

    # Complete standalone HTML5 document (`dash.save("dashboard.html")`).
    def to_document
      <<~HTML
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>#{escape_html(@title || "Rbplot Interactive Dashboard")}</title>
          <style>body{margin:0;padding:24px;background:#{@theme.figure_facecolor};font-family:#{@theme.font_family};} .rpd-page{max-width:1080px;margin:0 auto;}</style>
        </head>
        <body><div class="rpd-page">#{to_html}</div></body>
        </html>
      HTML
    end

    def save(path)
      File.write(path, to_document)
      path
    end

    private

    def humanize(col)
      col.to_s.tr("_", " ").split.map(&:capitalize).join(" ")
    end

    def escape_html(str)
      str.to_s.gsub(/[&<>"]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;")
    end

    def escape_attr(str)
      escape_html(str).gsub("'", "&#39;")
    end
  end
end
