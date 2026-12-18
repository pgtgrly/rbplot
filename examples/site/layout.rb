# frozen_string_literal: true

require_relative "support"

module Site
  SITE_URL = "https://pranavgarg.in/rbplot/"
  REPO = "https://github.com/pgtgrly/rbplot"

  NAV = [
    ["Gallery", "index.html#gallery", :home],
    ["Rails", "index.html#rails", :home],
    ["Agents", "index.html#agents", :home],
    ["Playground", "playground.html", :playground],
    ["Reference", "reference.html", :reference],
    ["Guides", "guides/rails-dashboards.html", :guides]
  ].freeze

  FONTS = "https://fonts.googleapis.com/css2?family=Newsreader:ital,opsz,wght@0,6..72,400;0,6..72,500;1,6..72,400" \
          "&family=Geist:wght@400;500;600&family=Geist+Mono:wght@400;500&display=swap"

  CSS = <<~CSS
    :root{
      --paper:#faf9f6; --paper-2:#f3f1ec; --ink:#18181b; --ink-2:#27272a; --muted:#52525b; --faint:#71717a;
      --rule:#e4e2dc; --accent:#0f766e; --accent-2:#c2410c; --sel:#ccfbf1;
      --t-kw:#9a3412; --t-str:#166534; --t-sym:#1d4ed8; --t-key:#0f766e; --t-num:#b45309; --t-com:#78716c; --t-const:#6d28d9;
      --serif:"Newsreader","Iowan Old Style","Palatino Linotype",Georgia,serif;
      --sans:"Geist",ui-sans-serif,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;
      --mono:"Geist Mono",ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;
      --wrap:1160px; --prose:64ch; --pad:clamp(20px,4vw,40px);
      color-scheme:light;
    }
    @media (prefers-color-scheme:dark){:root:not([data-theme="light"]){
      --paper:#111318; --paper-2:#171a21; --ink:#f9fafb; --ink-2:#e5e7eb; --muted:#9ca3af; --faint:#8b93a1;
      --rule:#262b36; --accent:#2dd4bf; --accent-2:#fb923c; --sel:#134e4a;
      --t-kw:#fdba74; --t-str:#86efac; --t-sym:#93c5fd; --t-key:#5eead4; --t-num:#fcd34d; --t-com:#8b93a1; --t-const:#c4b5fd;
      color-scheme:dark;
    }}
    :root[data-theme="dark"]{
      --paper:#111318; --paper-2:#171a21; --ink:#f9fafb; --ink-2:#e5e7eb; --muted:#9ca3af; --faint:#8b93a1;
      --rule:#262b36; --accent:#2dd4bf; --accent-2:#fb923c; --sel:#134e4a;
      --t-kw:#fdba74; --t-str:#86efac; --t-sym:#93c5fd; --t-key:#5eead4; --t-num:#fcd34d; --t-com:#8b93a1; --t-const:#c4b5fd;
      color-scheme:dark;
    }
    *,*::before,*::after{box-sizing:border-box}
    html{-webkit-text-size-adjust:100%;scroll-behavior:smooth;scroll-padding-top:84px}
    @media (prefers-reduced-motion:reduce){html{scroll-behavior:auto}*{transition:none!important}}
    body{margin:0;overflow-x:hidden;background:var(--paper);color:var(--ink-2);font:400 17px/1.62 var(--sans);font-feature-settings:"ss01","cv11";-webkit-font-smoothing:antialiased;text-rendering:optimizeLegibility}
    ::selection{background:var(--sel)}
    a{color:var(--ink);text-decoration:underline;text-decoration-color:color-mix(in oklab,var(--accent) 55%,transparent);text-underline-offset:3px;text-decoration-thickness:1px}
    a:hover{text-decoration-color:var(--accent)}
    :focus-visible{outline:2px solid var(--accent);outline-offset:3px;border-radius:4px}
    img,svg{max-width:100%}
    .skip{position:absolute;left:-999px;top:8px;background:var(--ink);color:var(--paper);padding:8px 14px;border-radius:6px;z-index:20}
    .skip:focus{left:12px}
    .wrap{max-width:var(--wrap);margin:0 auto;padding:0 var(--pad)}

    /* header */
    .top{position:sticky;top:0;z-index:10;background:color-mix(in oklab,var(--paper) 88%,transparent);backdrop-filter:saturate(1.4) blur(10px);-webkit-backdrop-filter:saturate(1.4) blur(10px);border-bottom:1px solid transparent;transition:border-color .2s}
    .top.scrolled{border-bottom-color:var(--rule)}
    .top .wrap{display:flex;align-items:center;gap:28px;height:64px}
    .brand{display:flex;align-items:center;gap:9px;font:600 17px/1 var(--sans);letter-spacing:-.01em;color:var(--ink);text-decoration:none}
    .brand svg{width:22px;height:22px}
    .brand .ver{font:500 11.5px/1 var(--mono);color:var(--faint);letter-spacing:0}
    .nav{display:flex;gap:22px;margin-left:auto}
    .nav a{font-size:14.5px;color:var(--muted);text-decoration:none}
    .nav a:hover,.nav a[aria-current="page"]{color:var(--ink)}
    .tools{display:flex;align-items:center;gap:6px}
    .icon-btn{display:inline-grid;place-items:center;width:34px;height:34px;border-radius:8px;border:0;background:transparent;color:var(--muted);cursor:pointer}
    .icon-btn:hover{color:var(--ink);background:var(--paper-2)}
    .icon-btn svg{width:18px;height:18px}
    @media (max-width:860px){.nav{display:none}.tools{margin-left:auto}}

    /* type */
    h1,h2,h3{font-family:var(--serif);font-weight:400;color:var(--ink);letter-spacing:-.015em;text-wrap:balance}
    h1{font-size:clamp(2.7rem,6.2vw,5.1rem);line-height:1.02;margin:0;font-variation-settings:"opsz" 72}
    h1 em,h2 em{font-style:italic;color:var(--accent)}
    h2{font-size:clamp(2rem,3.8vw,3rem);line-height:1.08;margin:0 0 18px;font-variation-settings:"opsz" 60}
    h3{font-size:1.45rem;line-height:1.2;margin:0 0 8px}
    p{margin:0 0 1em}
    .lede{font-size:clamp(1.12rem,1.6vw,1.32rem);line-height:1.55;color:var(--muted);max-width:52ch;margin-top:22px}
    .prose{max-width:var(--prose)}
    .muted{color:var(--muted)}
    code{font:500 .86em/1 var(--mono);background:var(--paper-2);border:1px solid var(--rule);border-radius:5px;padding:.14em .38em}

    /* sections */
    section.band{padding:clamp(64px,9vw,124px) 0;border-top:1px solid var(--rule)}
    .hero{padding:clamp(56px,9vw,112px) 0 clamp(40px,6vw,72px)}
    .intro{display:grid;grid-template-columns:minmax(0,1fr);gap:8px;margin-bottom:clamp(32px,5vw,56px)}
    .intro p{max-width:60ch;color:var(--muted);font-size:1.08rem}
    .split{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,6fr);gap:clamp(28px,5vw,64px);align-items:start}
    @media (max-width:900px){.split{grid-template-columns:minmax(0,1fr)}}

    /* install row */
    .install{display:flex;flex-wrap:wrap;align-items:center;gap:14px 22px;margin-top:34px}
    .cmd{display:inline-flex;align-items:center;gap:12px;font:500 14.5px/1 var(--mono);color:var(--ink);background:var(--paper-2);border:1px solid var(--rule);border-radius:10px;padding:12px 12px 12px 16px}
    .cmd .dollar{color:var(--faint)}
    .cmd button{font:500 12px/1 var(--sans);color:var(--muted);background:transparent;border:1px solid var(--rule);border-radius:6px;padding:6px 9px;cursor:pointer}
    .cmd button:hover{color:var(--ink);border-color:var(--faint)}
    .link-arrow{font-size:15.5px;font-weight:500;color:var(--ink);text-decoration:none;border-bottom:1px solid color-mix(in oklab,var(--accent) 60%,transparent);padding-bottom:2px}
    .link-arrow:hover{border-bottom-color:var(--accent)}

    /* figures */
    figure{margin:0}
    .figure{display:flex;flex-direction:column;gap:14px}
    .figure .chart svg{display:block;width:100%;height:auto}
    .figure .chart .rp-widget{max-width:100%!important}
    figcaption{font-size:15px;color:var(--muted);line-height:1.5;max-width:70ch}
    figcaption strong{display:block;font:400 1.22rem/1.3 var(--serif);color:var(--ink);margin-bottom:3px;letter-spacing:-.01em}
    .hero-figure{margin-top:clamp(40px,6vw,72px)}
    .hero-figure figcaption{max-width:none;display:flex;gap:18px;flex-wrap:wrap;justify-content:space-between;border-top:1px solid var(--rule);padding-top:14px}
    kbd{font:500 12px/1 var(--mono);border:1px solid var(--rule);border-bottom-width:2px;border-radius:5px;padding:2px 6px;color:var(--ink);background:var(--paper)}

    /* gallery */
    .gallery{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:clamp(40px,5vw,64px) clamp(28px,4vw,48px)}
    .gallery .wide{grid-column:1/-1}
    @media (max-width:860px){.gallery{grid-template-columns:minmax(0,1fr)}}
    details.src{border-top:1px solid var(--rule);padding-top:10px}
    details.src summary{cursor:pointer;font:500 13px/1.4 var(--mono);color:var(--muted);list-style:none;display:inline-flex;gap:8px;align-items:center}
    details.src summary::-webkit-details-marker{display:none}
    details.src summary::before{content:"";width:7px;height:7px;border-right:1.5px solid currentColor;border-bottom:1.5px solid currentColor;transform:rotate(-45deg);transition:transform .15s}
    details.src[open] summary::before{transform:rotate(45deg)}
    details.src summary:hover{color:var(--ink)}
    details.src .code{margin-top:12px}

    /* code */
    .code{position:relative}
    .code pre{margin:0;overflow:auto;background:var(--paper-2);border:1px solid var(--rule);border-radius:10px;padding:18px 20px;font:400 13px/1.65 var(--mono);color:var(--ink-2);tab-size:2;white-space:pre-wrap;overflow-wrap:anywhere}
    .code code{font:inherit;background:none;border:0;padding:0}
    .code .copy{position:absolute;top:10px;right:10px;font:500 11.5px/1 var(--sans);color:var(--muted);background:var(--paper);border:1px solid var(--rule);border-radius:6px;padding:6px 9px;cursor:pointer;opacity:0;transition:opacity .15s}
    .code:hover .copy,.code .copy:focus-visible{opacity:1}
    .t-kw{color:var(--t-kw)}.t-str{color:var(--t-str)}.t-sym{color:var(--t-sym)}.t-key{color:var(--t-key)}.t-num{color:var(--t-num)}
    .t-com{color:var(--t-com);font-style:italic}.t-const{color:var(--t-const)}.t-ivar{color:var(--t-sym)}

    /* feature list (Rails, agents) */
    .points{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:clamp(36px,5vw,56px) clamp(28px,4vw,48px)}
    @media (max-width:860px){.points{grid-template-columns:minmax(0,1fr)}}
    .point h3{margin-bottom:6px}
    .point p{color:var(--muted);margin-bottom:14px;max-width:56ch}

    /* honest-by-default */
    .critique{list-style:none;margin:0;padding:0;border-top:1px solid var(--rule)}
    .critique li{display:grid;grid-template-columns:auto 1fr;gap:12px;padding:12px 0;border-bottom:1px solid var(--rule);font-size:15px}
    .sev{font:500 11px/1.9 var(--mono);text-transform:uppercase;letter-spacing:.04em;padding:0 7px;border-radius:5px;border:1px solid currentColor;height:fit-content}
    .sev.error{color:var(--accent-2)}.sev.warning{color:#b45309}.sev.info{color:var(--faint)}
    :root[data-theme="dark"] .sev.warning{color:#fbbf24}

    /* numbers table */
    .table{overflow:auto}
    table{border-collapse:collapse;width:100%;font-size:15px;font-variant-numeric:tabular-nums}
    th{text-align:left;font-weight:500;color:var(--muted);font-size:13px;padding:10px 12px 10px 0;border-bottom:1px solid var(--ink)}
    td{padding:11px 12px 11px 0;border-bottom:1px solid var(--rule);vertical-align:top}
    td.num,th.num{text-align:right}

    /* doc pages */
    .doc{display:grid;grid-template-columns:220px minmax(0,1fr);gap:clamp(32px,5vw,72px);padding:clamp(40px,6vw,72px) 0 96px}
    @media (max-width:900px){.doc{grid-template-columns:minmax(0,1fr)}.doc aside{display:none}}
    .doc aside{position:sticky;top:88px;align-self:start;max-height:calc(100vh - 110px);overflow:auto;font-size:14px}
    .doc aside a{display:block;color:var(--muted);text-decoration:none;padding:4px 0}
    .doc aside a:hover,.doc aside a[aria-current="page"]{color:var(--ink)}
    .doc aside .group{font:500 11.5px/1 var(--mono);color:var(--faint);text-transform:uppercase;letter-spacing:.06em;margin:22px 0 8px}
    .doc article{max-width:78ch}
    .doc article h1{font-size:clamp(2.3rem,4.6vw,3.4rem);margin-bottom:18px}
    .doc article h2{font-size:1.85rem;margin:56px 0 14px}
    .doc article h3{margin:34px 0 10px}
    .doc article p,.doc article li{color:var(--ink-2)}
    .doc article ul,.doc article ol{padding-left:1.2em}
    .doc article li{margin:4px 0}
    .doc article .code{margin:18px 0 22px}
    blockquote{margin:18px 0;padding:2px 0 2px 18px;border-left:2px solid var(--accent);color:var(--muted)}

    /* reference */
    .ref-entry{padding:26px 0;border-top:1px solid var(--rule)}
    .ref-entry h3{font:500 1.05rem/1.3 var(--mono);color:var(--ink);letter-spacing:0}
    .ref-entry .sig{font:400 13px/1.6 var(--mono);color:var(--muted);margin:6px 0 10px;overflow-wrap:anywhere}
    .ref-entry .sig b{color:var(--ink);font-weight:500}
    .ref-entry .meta{font-size:13.5px;color:var(--faint)}

    /* playground */
    .pg{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:24px;align-items:start;padding:32px 0 96px}
    @media (max-width:980px){.pg{grid-template-columns:minmax(0,1fr)}}
    .pg textarea{width:100%;min-height:440px;resize:vertical;background:var(--paper-2);color:var(--ink-2);border:1px solid var(--rule);border-radius:10px;padding:18px 20px;font:400 13.5px/1.65 var(--mono);tab-size:2;white-space:pre;overflow-wrap:normal;overflow:auto}
    .pg .bar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:12px}
    .btn{font:500 14px/1 var(--sans);border-radius:8px;padding:11px 16px;cursor:pointer;border:1px solid var(--ink);background:var(--ink);color:var(--paper)}
    .btn:disabled{opacity:.55;cursor:progress}
    .btn.ghost{background:transparent;color:var(--ink);border-color:var(--rule)}
    select{font:500 14px/1 var(--sans);color:var(--ink);background:var(--paper);border:1px solid var(--rule);border-radius:8px;padding:10px 12px}
    .pg .out{min-height:440px;border:1px dashed var(--rule);border-radius:10px;display:grid;place-items:center;padding:12px}
    .pg .out svg{width:100%;height:auto}
    .status{font:400 13px/1.5 var(--mono);color:var(--muted);min-height:1.5em}
    .status.err{color:var(--accent-2);white-space:pre-wrap}

    /* footer */
    footer{border-top:1px solid var(--rule);padding:56px 0 64px;font-size:14.5px;color:var(--muted)}
    footer .wrap{display:grid;grid-template-columns:2fr repeat(3,1fr);gap:28px}
    footer h4{font:500 12px/1 var(--mono);text-transform:uppercase;letter-spacing:.06em;color:var(--faint);margin:0 0 14px}
    footer a{display:block;color:var(--muted);text-decoration:none;padding:3px 0}
    footer a:hover{color:var(--ink)}
    @media (max-width:760px){footer .wrap{grid-template-columns:1fr 1fr}}
  CSS

  JS = <<~JS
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
  JS

  LOGO = %(<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="1" y="1" width="22" height="22" rx="6" fill="var(--ink)"/>) +
         %(<path d="M5.5 16.5 9.5 12l3.2 2.4L18.5 7" fill="none" stroke="var(--paper)" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>) +
         %(<circle cx="18.5" cy="7" r="1.9" fill="var(--accent)"/></svg>)

  SUN = %(<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4"/></svg>)
  GITHUB = %(<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2a10 10 0 0 0-3.16 19.49c.5.09.68-.22.68-.48v-1.7c-2.78.6-3.37-1.34-3.37-1.34-.45-1.16-1.11-1.47-1.11-1.47-.91-.62.07-.61.07-.61 1 .07 1.53 1.03 1.53 1.03.9 1.53 2.35 1.09 2.92.83.09-.65.35-1.09.63-1.34-2.22-.25-4.55-1.11-4.55-4.94 0-1.09.39-1.98 1.03-2.68-.1-.25-.45-1.27.1-2.65 0 0 .84-.27 2.75 1.02a9.6 9.6 0 0 1 5 0c1.91-1.29 2.75-1.02 2.75-1.02.55 1.38.2 2.4.1 2.65.64.7 1.03 1.59 1.03 2.68 0 3.84-2.34 4.69-4.57 4.94.36.31.68.92.68 1.85v2.74c0 .27.18.58.69.48A10 10 0 0 0 12 2Z"/></svg>)

  module_function

  def page(title:, description:, body:, active: nil, path: "index.html", depth: 0, extra_head: "")
    up = "../" * depth
    nav = NAV.map do |label, href, key|
      current = key == active && (key != :home || label == "Gallery") ? %( aria-current="page") : ""
      %(<a href="#{up}#{href}"#{current}>#{label}</a>)
    end.join
    canonical = "#{SITE_URL}#{path == 'index.html' ? '' : path}"
    <<~HTML
      <!DOCTYPE html>
      <html lang="en">
      <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>#{h(title)}</title>
        <meta name="description" content="#{h(description)}">
        <link rel="canonical" href="#{canonical}">
        <meta name="color-scheme" content="light dark">
        <meta name="theme-color" content="#faf9f6" media="(prefers-color-scheme: light)">
        <meta name="theme-color" content="#111318" media="(prefers-color-scheme: dark)">
        <meta property="og:type" content="website">
        <meta property="og:title" content="#{h(title)}">
        <meta property="og:description" content="#{h(description)}">
        <meta property="og:url" content="#{canonical}">
        <meta property="og:image" content="#{SITE_URL}og-image.png">
        <meta name="twitter:card" content="summary_large_image">
        <link rel="icon" href="#{up}favicon.svg" type="image/svg+xml">
        <link rel="alternate" type="text/plain" href="#{up}llms.txt" title="llms.txt">
        <link rel="preconnect" href="https://fonts.googleapis.com">
        <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
        <link rel="stylesheet" href="#{FONTS}">
        <link rel="stylesheet" href="#{up}assets/site.css">
        <script src="#{up}assets/site.js"></script>
        #{extra_head}
      </head>
      <body>
        <a class="skip" href="#main">Skip to content</a>
        <header class="top">
          <div class="wrap">
            <a class="brand" href="#{up}index.html">#{LOGO}<span>rbplot</span><span class="ver">#{Rbplot::VERSION}</span></a>
            <nav class="nav" aria-label="Main">#{nav}</nav>
            <div class="tools">
              <button class="icon-btn" type="button" data-theme-toggle aria-label="Switch light or dark theme">#{SUN}</button>
              <a class="icon-btn" href="#{REPO}" aria-label="rbplot on GitHub">#{GITHUB}</a>
            </div>
          </div>
        </header>
        <main id="main">
      #{body}
        </main>
        #{footer(up)}
      </body>
      </html>
    HTML
  end

  def footer(up)
    <<~HTML
      <footer>
        <div class="wrap">
          <div>
            <a class="brand" href="#{up}index.html" style="margin-bottom:12px">#{LOGO}<span>rbplot</span></a>
            <p style="max-width:34ch;margin-top:12px">Charts for Ruby, in pure Ruby. MIT licensed. Built by <a href="https://pranavgarg.in/" style="display:inline">Pranav Garg</a>.</p>
          </div>
          <div><h4>Learn</h4><a href="#{up}guides/rails-dashboards.html">Rails dashboards</a><a href="#{up}guides/rails-emails.html">Charts in emails</a><a href="#{up}guides/pdf-reports.html">PDF reports</a><a href="#{up}guides/maps-and-networks.html">Maps and networks</a><a href="#{up}guides/admin-panels.html">Admin panels</a><a href="#{up}guides/big-data.html">Big data</a></div>
          <div><h4>Reference</h4><a href="#{up}reference.html">API reference</a><a href="#{up}schemas/spec.v1.json">Chart Spec schema</a><a href="#{up}llms.txt">llms.txt</a><a href="#{up}playground.html">Playground</a></div>
          <div><h4>Project</h4><a href="#{REPO}">GitHub</a><a href="#{REPO}/blob/main/CHANGELOG.md">Changelog</a><a href="#{REPO}/blob/main/ROADMAP.md">Roadmap</a><a href="#{REPO}/blob/main/SECURITY.md">Security</a></div>
        </div>
      </footer>
    HTML
  end
end
