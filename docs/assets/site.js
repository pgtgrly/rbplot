(function(){
  var root = document.documentElement;
  var stored = null;
  try { stored = localStorage.getItem("rbplot-theme"); } catch (e) {}
  if (stored) root.setAttribute("data-theme", stored);
  document.addEventListener("DOMContentLoaded", function(){
    var btn = document.querySelector("[data-theme-toggle]");
    if (btn) btn.addEventListener("click", function(){
      var dark = root.getAttribute("data-theme") ? root.getAttribute("data-theme") === "dark" : matchMedia("(prefers-color-scheme: dark)").matches;
      var next = dark ? "light" : "dark";
      root.setAttribute("data-theme", next);
      try { localStorage.setItem("rbplot-theme", next); } catch (e) {}
    });
    var top = document.querySelector(".top");
    var onScroll = function(){ if (top) top.classList.toggle("scrolled", window.scrollY > 8); };
    onScroll(); window.addEventListener("scroll", onScroll, { passive: true });
    document.querySelectorAll(".copy, [data-copy]").forEach(function(b){
      b.addEventListener("click", function(){
        var text = b.getAttribute("data-copy") || b.parentNode.querySelector("pre").innerText;
        navigator.clipboard && navigator.clipboard.writeText(text).then(function(){
          var t = b.textContent; b.textContent = "Copied"; setTimeout(function(){ b.textContent = t; }, 1400);
        });
      });
    });
    var reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
    document.querySelectorAll("[data-replay]").forEach(function(btn){
      var svg = document.querySelector(btn.getAttribute("data-replay") + " svg");
      var play = function(){ if (svg && svg.setCurrentTime) { svg.setCurrentTime(0); svg.unpauseAnimations(); } };
      if (svg && reduce && svg.pauseAnimations) { svg.setCurrentTime(10); svg.pauseAnimations(); }
      btn.addEventListener("click", play);
    });
  });
})();
