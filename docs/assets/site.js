(function(){
  var root = document.documentElement;
  root.classList.add("js");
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
