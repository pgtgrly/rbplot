// Edit a cookbook recipe and run it in the page with rbplot on ruby.wasm. Ruby loads on
// first use (about 8 MB, cached by the browser); nothing is sent to a server.
(function(){
  var vm = null, loading = null;
  function loadScript(src){ return new Promise(function(ok, fail){ var s = document.createElement("script"); s.src = src; s.onload = ok; s.onerror = fail; document.head.appendChild(s); }); }
  function boot(say){
    if (loading) return loading;
    loading = (async function(){
      say("Downloading Ruby…");
      await loadScript("https://cdn.jsdelivr.net/npm/@ruby/wasm-wasi@2.10.1/dist/browser.umd.js");
      var mod = await WebAssembly.compileStreaming(fetch("https://cdn.jsdelivr.net/npm/@ruby/3.3-wasm-wasi@2.10.1/dist/ruby+stdlib.wasm"));
      say("Starting Ruby…");
      vm = (await window["ruby-wasm-wasi"].DefaultRubyVM(mod, { consolePrint: false })).vm;
      say("Loading rbplot…");
      vm.eval(await (await fetch("../playground/rbplot.rb")).text());
      vm.eval('require "js"; require "date"; Rbplot::Style.use(:adaptive)');
      return vm;
    })();
    loading.catch(function(){ loading = null; });
    return loading;
  }
  document.addEventListener("DOMContentLoaded", function(){
    var btn = document.querySelector("[data-recipe-edit]");
    if (!btn) return;
    var code = document.querySelector("[data-recipe-code]"), out = document.querySelector("[data-recipe-out]"), status = document.querySelector("[data-recipe-status]");
    var say = function(m, err){ status.textContent = m; status.className = "status" + (err ? " err" : ""); };
    var run = async function(){
      btn.disabled = true;
      try {
        await boot(say);
        say("Running…");
        var t0 = performance.now();
        window.__rbplotCode = code.value;
        var svg = vm.eval('__obj = eval(JS.global[:__rbplotCode].to_s, TOPLEVEL_BINDING.dup, "recipe")\n__obj = __obj.first if __obj.is_a?(Array)\n__obj.respond_to?(:to_svg) ? __obj.to_svg : raise("The last line should return the figure (fig)")').toString();
        out.innerHTML = svg;
        say("Rendered in " + Math.round(performance.now() - t0) + " ms by rbplot __VERSION__ in your browser.");
      } catch (e) {
        say(String(e.message || e).split("\n").slice(0, 4).join(" "), true);
      } finally { btn.disabled = false; }
    };
    btn.addEventListener("click", function(){
      if (code.hidden) { code.hidden = false; btn.textContent = "Run"; code.focus(); return; }
      run();
    });
    code.addEventListener("keydown", function(e){ if ((e.ctrlKey || e.metaKey) && e.key === "Enter") { e.preventDefault(); run(); } });
  });
})();
