# frozen_string_literal: true

module Rbplot
  module Backends
    # Tick generation shared by the interactive HTML and WebGL widgets (browser-side
    # re-ticking after zoom). Expects MONTHS and RP_LOCALE (a BCP 47 tag) in scope.
    TICK_JS = <<~'JS'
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
        return v.toLocaleString(RP_LOCALE, { minimumFractionDigits: dec, maximumFractionDigits: dec, useGrouping: Math.abs(v) >= 10000 });
      }
      function numberTicks(d0, d1, scale) {
        if (scale === "log" && d0 > 0 && Math.log10(d1 / d0) >= 1.5) {
          var out = [];
          for (var e = Math.ceil(Math.log10(d0)); e <= Math.floor(Math.log10(d1)); e++) out.push([Math.pow(10, e), Math.pow(10, e).toLocaleString(RP_LOCALE)]);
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
    JS
  end
end
