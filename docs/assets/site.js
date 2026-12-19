(function(){
  var root = document.documentElement;
  root.classList.add("js");
  if (location.hash === "#embed" || window.self !== window.top) root.classList.add("embed");
  try { var t = localStorage.getItem("rbplot-theme"); if (t) root.setAttribute("data-theme", t); } catch (e) {}
  document.addEventListener("DOMContentLoaded", function(){
    var btn = document.querySelector("[data-theme-toggle]");
    if (btn) btn.addEventListener("click", function(){
      var cur = root.getAttribute("data-theme") || (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
      var next = cur === "dark" ? "light" : "dark";
      root.setAttribute("data-theme", next);
      try { localStorage.setItem("rbplot-theme", next); } catch (e) {}
    });
    document.querySelectorAll(".code").forEach(function(box){
      var b = box.querySelector(".copy"); if (!b) return;
      b.addEventListener("click", function(){
        navigator.clipboard.writeText(box.querySelector("pre").innerText).then(function(){ b.textContent = "Copied"; setTimeout(function(){ b.textContent = "Copy"; }, 1400); });
      });
    });
    document.querySelectorAll("[data-copy]").forEach(function(b){
      b.addEventListener("click", function(){
        navigator.clipboard.writeText(b.getAttribute("data-copy")).then(function(){ var old = b.textContent; b.textContent = "Copied"; setTimeout(function(){ b.textContent = old; }, 1400); });
      });
    });
    // Search: press / or the search button; the index loads on first use.
    var sbtn = document.querySelector("[data-search]"), dlg = document.getElementById("search"), idx = null;
    if (sbtn && dlg) {
      var input = dlg.querySelector("input"), list = dlg.querySelector("ol"), base = sbtn.getAttribute("data-search");
      var open = function(){
        if (!dlg.open) dlg.showModal();
        input.focus();
        if (!idx) fetch(base + "search.json").then(function(r){ return r.json(); }).then(function(d){ idx = d; render(); });
      };
      var render = function(){
        if (!idx) return;
        var q = input.value.trim().toLowerCase(), words = q.split(/\s+/).filter(Boolean);
        var hits = idx.filter(function(e){ var hay = (e.t + " " + e.s + " " + e.k).toLowerCase(); return words.every(function(w){ return hay.indexOf(w) >= 0; }); });
        hits.sort(function(a, b){ return (b.t.toLowerCase().indexOf(q) === 0) - (a.t.toLowerCase().indexOf(q) === 0); });
        list.innerHTML = "";
        hits.slice(0, 30).forEach(function(e, i){
          var li = document.createElement("li"), a = document.createElement("a");
          a.href = base + e.u; if (i === 0) a.setAttribute("aria-selected", "true");
          var k = document.createElement("span"); k.className = "kind"; k.textContent = e.k;
          var t = document.createElement("strong"); t.textContent = e.t;
          var s = document.createElement("small"); s.textContent = e.s;
          a.appendChild(k); a.appendChild(t); a.appendChild(s); li.appendChild(a); list.appendChild(li);
        });
      };
      sbtn.addEventListener("click", open);
      input.addEventListener("input", render);
      input.addEventListener("keydown", function(e){ if (e.key === "Enter") { var a = list.querySelector("a"); if (a) location.href = a.href; } });
      document.addEventListener("keydown", function(e){
        if (e.key === "/" && !/input|textarea|select/i.test((document.activeElement || {}).tagName)) { e.preventDefault(); open(); }
      });
    }
    // Long rails open at the current station.
    var rail = document.querySelector(".rail"), here = rail && rail.querySelector("[aria-current]");
    if (here && rail.scrollHeight > rail.clientHeight) rail.scrollTop = here.offsetTop - rail.clientHeight / 2;
    // The one authored moment: the trains run their paths across the diagram, once.
    var d = document.querySelector(".diagram");
    if (d && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      d.querySelectorAll(".rp-series path, .rp-series polyline").forEach(function(p, i){
        var len = p.getTotalLength ? Math.ceil(p.getTotalLength()) + 2 : 2400;
        p.style.setProperty("--len", len); p.style.setProperty("--i", i);
      });
      requestAnimationFrame(function(){ d.classList.add("run"); });
    }
  });
})();
