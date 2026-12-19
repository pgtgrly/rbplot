# frozen_string_literal: true

require_relative "support"

# Page frame for the documentation site: Tokyo station signage (see examples/site/DESIGN.md).
# Navy masthead with the site's sections as stations on a line, a platform band in the
# section's line colour, a calm reading ground for documents.
module Site
  SITE_URL = "https://pranavgarg.in/rbplot/"
  REPO = "https://github.com/pgtgrly/rbplot"

  # Each section of the site is a line with its own colour: the band under the masthead,
  # the route rail and the current-station marker.
  SECTIONS = [
    ["Home", "index.html", :home, "red"],
    ["Guides", "guides/rails-dashboards.html", :guides, "green"],
    ["Cookbook", "cookbook/index.html", :cookbook, "orange"],
    ["Styles", "styles/index.html", :styles, "pink"],
    ["Features", "features/index.html", :features, "purple"],
    ["Reference", "reference.html", :reference, "sky"],
    ["Playground", "playground.html", :playground, "yellow"]
  ].freeze

  LOGO = <<~SVG.strip
    <svg class="mark" viewBox="0 0 32 32" aria-hidden="true"><path d="M3 22.5h7.5l5.5-9h13" fill="none" stroke="#e23b35" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/><circle cx="16" cy="13.5" r="5" fill="#fff" stroke="#0e2240" stroke-width="2.4"/></svg>
  SVG

  ICON_THEME = %(<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="8.5"/><path d="M12 3.5a8.5 8.5 0 0 0 0 17Z" fill="currentColor"/></svg>)
  ICON_GITHUB = %(<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 2a10 10 0 0 0-3.16 19.49c.5.09.68-.22.68-.48v-1.7c-2.78.6-3.37-1.34-3.37-1.34-.45-1.16-1.11-1.47-1.11-1.47-.91-.62.07-.61.07-.61 1 .07 1.53 1.03 1.53 1.03.9 1.53 2.35 1.09 2.92.83.09-.65.35-1.09.63-1.34-2.22-.25-4.55-1.11-4.55-4.94 0-1.09.39-1.98 1.03-2.68-.1-.25-.45-1.27.1-2.65 0 0 .84-.27 2.75 1.02a9.6 9.6 0 0 1 5 0c1.91-1.29 2.75-1.02 2.75-1.02.55 1.38.2 2.4.1 2.65.64.7 1.03 1.59 1.03 2.68 0 3.84-2.34 4.69-4.57 4.94.36.31.68.92.68 1.85v2.74c0 .27.18.58.69.48A10 10 0 0 0 12 2Z"/></svg>)
  ICON_SEARCH = %(<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 5 5"/></svg>)
  ICON_ARROW = %(<svg class="arrow" viewBox="0 0 16 16" aria-hidden="true"><path d="M3 8h9M8.5 4.5 12 8l-3.5 3.5" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>)

  DARK_TOKENS = "--navy:#0a1830;--navy-2:#11244a;--navy-rule:#22385e;--ground:#0d1522;--surface:#131d2d;--tint:#18243a;" \
                "--ink:#e4eaf2;--ink-2:#a9b6c8;--rule:#24324a;--red:#ff6a5e;--red-ink:#1a0806;--focus:#4cc3f5;" \
                "--green:#6cc24a;--orange:#ff8a4c;--sky:#2bb3ee;--yellow:#f2c200;--pink:#ff7ab8;--purple:#a690ff;color-scheme:dark;"
  DARK_CHART = "--rbp-spine:#43546f!important;--rbp-zero:#5d6f8a!important;--rbp-grid:#22304a!important;--rbp-mgrid:#1b2740!important;" \
               "--rbp-c0:#2bb3ee!important;--rbp-c1:#ff8a4c!important;--rbp-c2:#6cc24a!important;--rbp-c3:#ff6a5e!important;" \
               "--rbp-c4:#a690ff!important;--rbp-c5:#d08a5a!important;--rbp-c6:#f2c200!important;--rbp-c7:#9fb0c4!important;"
  DARK_CODE = ".t-kw{color:#ff8b80}.t-str{color:#8fd16f}.t-sym{color:#ffae6b}.t-key,.t-ivar{color:#6fcaf3}.t-num{color:#f2c200}.t-com{color:#8193ab}.t-const{color:#b9a6ff}" \
              ".sev.error{background:#4a1714;color:#ffb3ac}.sev.warning{background:#3f3305;color:#ffe27a}.sev.info{background:#0b3550;color:#9fdcfa}"

  # Dark mode applies by system preference unless the reader picked light, or when they picked dark.
  def self.dark_rules(selector_prefix)
    scoped = DARK_CODE.gsub(/(\A|\})([^{}]+)\{/) do
      close, sels = Regexp.last_match(1), Regexp.last_match(2)
      "#{close}#{sels.split(',').map { |s| "#{selector_prefix} #{s.strip}" }.join(',')}{"
    end
    "#{selector_prefix}{#{DARK_TOKENS}}#{selector_prefix} .chart svg{#{DARK_CHART}}#{scoped}"
  end

  CSS = <<~CSS
    @font-face{font-family:"M PLUS 1";font-style:normal;font-weight:100 900;font-display:swap;src:url(fonts/MPLUS1-latin.woff2) format("woff2");unicode-range:U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD}
    @font-face{font-family:"M PLUS 1";font-style:normal;font-weight:100 900;font-display:swap;src:url(fonts/MPLUS1-latin-ext.woff2) format("woff2");unicode-range:U+0100-02BA,U+02BD-02C5,U+02C7-02CC,U+02CE-02D7,U+02DD-02FF,U+1D00-1DBF,U+1E00-1E9F,U+1EF2-1EFF,U+2020,U+20A0-20AB,U+20AD-20C4,U+2113,U+2C60-2C7F,U+A720-A7FF}
    @font-face{font-family:"M PLUS 1 Code";font-style:normal;font-weight:100 700;font-display:swap;src:url(fonts/MPLUS1Code-latin.woff2) format("woff2");unicode-range:U+0000-00FF,U+0131,U+0152-0153,U+02BB-02BC,U+02C6,U+02DA,U+02DC,U+0304,U+0308,U+0329,U+2000-206F,U+20AC,U+2122,U+2191,U+2193,U+2212,U+2215,U+FEFF,U+FFFD}
    @font-face{font-family:"M PLUS 1 Code";font-style:normal;font-weight:100 700;font-display:swap;src:url(fonts/MPLUS1Code-latin-ext.woff2) format("woff2");unicode-range:U+0100-02BA,U+02BD-02C5,U+02C7-02CC,U+02CE-02D7,U+02DD-02FF,U+1D00-1DBF,U+1E00-1E9F,U+1EF2-1EFF,U+2020,U+20A0-20AB,U+20AD-20C4,U+2113,U+2C60-2C7F,U+A720-A7FF}

    :root{
      --navy:#0e2240;--navy-2:#16305a;--navy-ink:#eaf0f7;--navy-muted:#a8b8cf;--navy-rule:#2a4470;
      --ground:#f7f9fb;--surface:#ffffff;--tint:#eef2f6;--ink:#142033;--ink-2:#46556b;--rule:#d9e0e8;
      --red:#d7322c;--red-ink:#ffffff;--focus:#0078b0;
      --green:#3a8a25;--orange:#d4561c;--sky:#0078b0;--yellow:#a87f00;--pink:#c2367a;--purple:#6b4fd0;
      --sans:"M PLUS 1",ui-sans-serif,system-ui,sans-serif;
      --mono:"M PLUS 1 Code",ui-monospace,SFMono-Regular,Menlo,monospace;
      --measure:68ch;--wrap:1240px;--gutter:clamp(20px,4vw,48px);
      --ease:cubic-bezier(.16,1,.3,1);
      color-scheme:light;
    }
    #{dark_rules(':root[data-theme="dark"]')}
    @media (prefers-color-scheme:dark){#{dark_rules(':root:not([data-theme="light"])')}}
    body{--line:#e23b35}
    body[data-line="green"]{--line:#4f9e2e} body[data-line="orange"]{--line:#ef6c24}
    body[data-line="sky"]{--line:#0090c8} body[data-line="yellow"]{--line:#e0b000}
    body[data-line="pink"]{--line:#e0458f} body[data-line="purple"]{--line:#7a5fd8}

    /* rbplot's adaptive charts take the site's palette (Theme :adaptive paints with these variables). */
    .chart svg{
      --rbp-bg:var(--surface)!important;--rbp-title:var(--ink)!important;--rbp-ink:var(--ink)!important;
      --rbp-muted:var(--ink-2)!important;--rbp-spine:#9aa8b9!important;--rbp-zero:#7d8ca0!important;
      --rbp-grid:#e3e8ee!important;--rbp-mgrid:#eef1f5!important;--rbp-legborder:var(--rule)!important;
      --rbp-c0:#0078b0!important;--rbp-c1:#d4561c!important;--rbp-c2:#3a8a25!important;--rbp-c3:#cf2f29!important;
      --rbp-c4:#7a5fc8!important;--rbp-c5:#9c5e31!important;--rbp-c6:#a88200!important;--rbp-c7:#5a6b80!important;
    }

    /* The cross-filtering dashboard (Rbplot.dashboard) in the site's colours. */
    .chart .rpd-root{border:0!important;border-radius:0!important;
      --rpd-bg:var(--surface)!important;--rpd-card:var(--ground)!important;--rpd-border:var(--rule)!important;
      --rpd-text:var(--ink)!important;--rpd-muted:var(--ink-2)!important;--rpd-grid:var(--rule)!important;
      --rpd-accent:var(--sky)!important;--rpd-accent-soft:color-mix(in srgb,var(--sky) 14%,transparent)!important;}

    *,*::before,*::after{box-sizing:border-box}
    html{-webkit-text-size-adjust:100%;scroll-padding-top:24px;scrollbar-color:var(--rule) transparent}
    body{margin:0;background:var(--ground);color:var(--ink);font:400 17px/1.65 var(--sans);-webkit-font-smoothing:antialiased}
    ::selection{background:color-mix(in srgb,var(--line) 28%,transparent);color:inherit}
    input,textarea,select{caret-color:var(--red)}
    a{color:inherit;text-decoration-color:color-mix(in srgb,currentColor 40%,transparent);text-underline-offset:.22em;text-decoration-thickness:1px}
    a:hover{text-decoration-color:currentColor}
    :focus-visible{outline:2.5px solid var(--focus);outline-offset:3px;border-radius:4px}
    img,svg{max-width:100%}
    h1,h2,h3,h4{line-height:1.12;letter-spacing:-.02em;margin:0;text-wrap:balance;font-weight:800}
    p{margin:0}
    p+p{margin-top:1em}
    code,kbd,pre{font-family:var(--mono)}
    code{font-size:.88em;background:var(--tint);border:1px solid var(--rule);border-radius:5px;padding:.08em .36em}
    kbd{font-size:.82em;border:1px solid var(--rule);border-bottom-width:2px;border-radius:5px;padding:.05em .42em;background:var(--surface)}
    .num,td.num,th.num{font-variant-numeric:tabular-nums;text-align:right}
    .wrap{max-width:var(--wrap);margin:0 auto;padding:0 var(--gutter)}
    .skip{position:absolute;left:-9999px;top:8px;background:var(--surface);color:var(--ink);padding:10px 14px;border-radius:6px;z-index:50}
    .skip:focus{left:12px}
    .muted{color:var(--ink-2)}

    /* Masthead: the site as a line, its sections as stations. */
    .mast{background:var(--navy);color:var(--navy-ink)}
    .mast .wrap{display:flex;align-items:center;gap:clamp(16px,3vw,40px);min-height:68px}
    .brand{display:flex;align-items:center;gap:10px;text-decoration:none;font-weight:800;font-size:20px;letter-spacing:-.01em;white-space:nowrap}
    .brand .mark{width:34px;height:34px;flex:none}
    .brand .ver{font:500 12px/1 var(--mono);color:var(--navy-muted);border:1px solid var(--navy-rule);border-radius:99px;padding:4px 8px;letter-spacing:0}
    .route{position:relative;display:flex;flex:0 1 auto;min-width:0;gap:clamp(10px,2vw,28px);overflow-x:auto;scrollbar-width:none;padding:8px 2px}
    .route::-webkit-scrollbar{display:none}
    .route::before{content:"";position:absolute;left:12px;right:12px;top:50%;height:3px;margin-top:-1.5px;background:var(--navy-rule);border-radius:2px}
    .route a{position:relative;display:flex;align-items:center;gap:8px;min-height:40px;padding:6px 12px 6px 8px;border-radius:99px;background:var(--navy);text-decoration:none;font-weight:600;font-size:15px;color:var(--navy-muted);white-space:nowrap;transition:color .2s var(--ease)}
    .route a::before{content:"";width:12px;height:12px;border-radius:50%;border:3px solid var(--navy-rule);background:var(--navy);flex:none;transition:border-color .2s var(--ease)}
    .route a:hover{color:var(--navy-ink)} .route a:hover::before{border-color:var(--navy-ink)}
    .route a[aria-current="page"]{color:var(--navy-ink)}
    .route a[aria-current="page"]::before{background:#fff;border-color:var(--line)}
    .tools{display:flex;gap:6px;margin-left:auto}
    .icon-btn{display:inline-grid;place-items:center;width:42px;height:42px;border-radius:10px;border:1px solid var(--navy-rule);background:transparent;color:var(--navy-ink);cursor:pointer;transition:background .2s var(--ease)}
    .icon-btn:hover{background:var(--navy-2)}
    .icon-btn svg{width:19px;height:19px}
    .band{height:6px;background:var(--line)}

    /* Buttons and the install command. */
    .btn{display:inline-flex;align-items:center;justify-content:center;gap:8px;min-height:44px;padding:10px 18px;border-radius:10px;border:0;background:var(--red);color:var(--red-ink);font:700 15px/1 var(--sans);text-decoration:none;cursor:pointer;transition:transform .2s var(--ease),box-shadow .2s var(--ease)}
    .btn:hover{transform:translateY(-1px);box-shadow:0 6px 16px -8px rgba(0,0,0,.45)}
    .btn:disabled{opacity:.55;cursor:progress;transform:none;box-shadow:none}
    .go{display:inline-flex;align-items:center;gap:6px;font-weight:700;text-decoration:none}
    .go .arrow{width:16px;height:16px;transition:transform .2s var(--ease)}
    .go:hover .arrow{transform:translateX(3px)}
    .install{display:flex;align-items:stretch;border-radius:12px;overflow:hidden;border:1px solid var(--navy-rule);background:#081830;max-width:100%}
    .install code{all:unset;flex:1;min-width:0;font:500 15px/1.4 var(--mono);color:#eaf0f7;padding:13px 16px;white-space:nowrap;overflow-x:auto}
    .install code::before{content:"$ ";color:#7f93b0}
    .install .btn{border-radius:0;min-height:0;background:#e23b35;color:#fff}

    /* Code. */
    .code{position:relative;margin:1.4em 0;border:1px solid var(--rule);border-radius:12px;background:var(--surface);overflow:hidden}
    .code pre{margin:0;padding:16px 18px;overflow:auto;font:450 14px/1.6 var(--mono);tab-size:2;color:var(--ink)}
    .code code{all:unset}
    .code .copy{position:absolute;top:8px;right:8px;font:600 12px/1 var(--sans);padding:8px 10px;border-radius:8px;border:1px solid var(--rule);background:var(--surface);color:var(--ink-2);cursor:pointer;opacity:0;transition:opacity .2s}
    .code:hover .copy,.code .copy:focus-visible{opacity:1}
    @media (hover:none){.code .copy{opacity:1}}
    .t-kw{color:#c4302b}.t-str{color:#2f7d1f}.t-sym{color:#9c4b0c}.t-key{color:#0068a0}.t-num{color:#8a5a00}.t-com{color:#5f6e83}.t-const{color:#5b44b8}.t-ivar{color:#0068a0}

    /* Charts and figures. */
    .chart{border-radius:14px;overflow:hidden;background:var(--surface);border:1px solid var(--rule)}
    .chart svg{display:block;width:100%;height:auto;max-width:100%!important}
    figure{margin:0}
    figcaption{margin-top:10px;font-size:14.5px;color:var(--ink-2);line-height:1.55}

    /* Home: the opening field. */
    .field{background:#0e2240;color:var(--navy-ink);padding:clamp(40px,6vw,84px) 0 clamp(36px,5vw,64px)}
    .field .wrap{display:grid;grid-template-columns:minmax(0,6fr) minmax(0,7fr);gap:clamp(28px,4vw,64px);align-items:center}
    .field h1{font-size:clamp(2.5rem,4.4vw,4.1rem);line-height:1.04;letter-spacing:-.035em;font-weight:800}
    .field h1 span{display:block;color:#ff7d72}
    .field .lede{margin-top:22px;font-size:clamp(1.05rem,1.4vw,1.2rem);color:var(--navy-muted);max-width:40ch}
    .field .actions{margin-top:30px;display:flex;flex-direction:column;align-items:flex-start;gap:18px}
    .field .go{color:var(--navy-ink)}
    .diagram svg{display:block;width:100%;height:auto}
    .diagram figcaption{color:var(--navy-muted);display:flex;justify-content:space-between;gap:6px 16px;flex-wrap:wrap}
    .js .diagram.run .rp-series path,.js .diagram.run .rp-series polyline{stroke-dasharray:var(--len);animation:run 2.6s var(--ease) both;animation-delay:calc(var(--i,0) * 70ms)}
    @keyframes run{from{stroke-dashoffset:var(--len)}to{stroke-dashoffset:0}}
    @media (prefers-reduced-motion:reduce){.js .diagram.run .rp-series path,.js .diagram.run .rp-series polyline{animation:none}}

    /* Home: sections ("stops"). */
    section.stop{padding:clamp(64px,9vw,120px) 0}
    section.stop+section.stop{border-top:1px solid var(--rule)}
    .stop h2{font-size:clamp(2rem,3.6vw,3rem);letter-spacing:-.03em;max-width:22ch}
    .stop .say{margin-top:16px;max-width:60ch;color:var(--ink-2);font-size:1.08rem}
    .stop .head{margin-bottom:clamp(32px,4vw,52px)}
    .drawn{background:var(--surface);border-bottom:1px solid var(--rule)}
    .drawn .wrap{display:grid;grid-template-columns:minmax(0,4fr) minmax(0,7fr);gap:clamp(24px,4vw,56px);align-items:start;padding-top:clamp(36px,5vw,56px);padding-bottom:clamp(36px,5vw,56px)}
    .drawn h2{font-size:1.5rem;letter-spacing:-.02em}
    .drawn p{margin-top:12px;color:var(--ink-2)}
    .drawn .code{margin:0}
    .drawn .wrap>div:first-child,.two.wide-right>div:last-child{position:sticky;top:24px}
    .two{display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:clamp(24px,4vw,56px);align-items:start}
    .two.wide-left{grid-template-columns:minmax(0,7fr) minmax(0,5fr)}
    .two.wide-right{grid-template-columns:minmax(0,5fr) minmax(0,7fr)}
    .gap-top{margin-top:clamp(40px,5vw,64px)}

    /* A station timetable: everything one figure becomes. */
    table{border-collapse:collapse;width:100%}
    .timetable{border:1px solid var(--rule);border-radius:14px;overflow:auto;background:var(--surface)}
    .timetable table{font-size:15px;min-width:600px}
    .timetable.compact table{min-width:0;font-size:14px}
    .timetable td.num{white-space:nowrap}
    .timetable th{font-size:13px;font-weight:700;color:var(--ink-2);text-align:left;padding:12px 16px;background:var(--tint);border-bottom:1px solid var(--rule);white-space:nowrap}
    .timetable td{padding:12px 16px;border-bottom:1px solid var(--rule);vertical-align:middle}
    .timetable tr:last-child td{border-bottom:0}
    .timetable td code{white-space:nowrap}
    .dot{display:inline-block;width:10px;height:10px;border-radius:50%;margin-right:10px;vertical-align:1px}
    .terminal{margin:0;background:#081830;color:#cfe0f5;border-radius:14px;padding:18px;font:12px/1.14 var(--mono);overflow:auto;border:1px solid var(--navy-rule)}

    /* A line of stops: capabilities, one line of code each. */
    .stops{position:relative;list-style:none;margin:0;padding:0}
    .stops::before{content:"";position:absolute;left:9px;top:14px;bottom:14px;width:4px;border-radius:2px;background:var(--stop-line,var(--green))}
    .stops li{position:relative;padding:0 0 30px 44px}
    .stops li:last-child{padding-bottom:0}
    .stops li::before{content:"";position:absolute;left:0;top:6px;width:14px;height:14px;border-radius:50%;background:var(--ground);border:4px solid var(--stop-line,var(--green))}
    .stops h3{font-size:1.18rem;letter-spacing:-.01em}
    .stops p{margin-top:6px;color:var(--ink-2);max-width:56ch}
    .stops .code{margin:12px 0 0}

    .critique{list-style:none;margin:0;padding:0;border:1px solid var(--rule);border-radius:14px;background:var(--surface)}
    .critique li{display:flex;gap:12px;padding:12px 16px;border-bottom:1px solid var(--rule);font-size:15px}
    .critique li:last-child{border-bottom:0}
    .sev{flex:none;font:700 11px/1 var(--sans);letter-spacing:.04em;text-transform:uppercase;border-radius:6px;padding:5px 7px;margin-top:2px}
    .sev.error{background:#fde4e2;color:#9e1c16}.sev.warning{background:#fdf1cc;color:#6f5200}.sev.info{background:#e1f2fb;color:#00557f}

    .thumbs{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:14px}
    .thumbs a,.recipe-grid a{display:block;text-decoration:none;border:1px solid var(--rule);border-radius:12px;overflow:hidden;background:#fff;transition:transform .25s var(--ease),box-shadow .25s var(--ease)}
    .thumbs a:hover,.recipe-grid a:hover{transform:translateY(-2px);box-shadow:0 10px 24px -14px rgba(14,34,64,.5)}
    .thumbs img,.recipe-grid img{display:block;width:100%;height:auto;aspect-ratio:3/2;object-fit:contain;background:#fff}
    .thumbs span,.recipe-grid span{display:block;padding:9px 11px;font-size:13.5px;font-weight:600;color:#142033;border-top:1px solid #e3e8ee;background:#fff}

    .close{background:var(--navy);color:var(--navy-ink);padding:clamp(56px,8vw,104px) 0}
    .close h2{font-size:clamp(2rem,4vw,3.2rem);letter-spacing:-.03em;max-width:20ch}
    .close .row{display:flex;flex-wrap:wrap;gap:18px 28px;align-items:center;margin-top:28px}
    .close .go{color:var(--navy-ink)}

    /* Documents: route rail, reading column, next and previous station. */
    .doc{display:grid;grid-template-columns:240px minmax(0,1fr);gap:clamp(24px,5vw,72px);padding-top:clamp(32px,5vw,56px);padding-bottom:clamp(56px,7vw,96px)}
    .rail{position:sticky;top:24px;align-self:start;max-height:calc(100vh - 48px);overflow:auto;font-size:15px;padding-right:4px}
    .rail h2{font-size:13px;color:var(--ink-2);font-weight:700;margin:24px 0 10px;letter-spacing:0}
    .rail h2:first-child{margin-top:0}
    .rail ol{position:relative;list-style:none;margin:0;padding:0}
    .rail ol::before{content:"";position:absolute;left:5px;top:12px;bottom:12px;width:3px;border-radius:2px;background:var(--line)}
    .rail li a{position:relative;display:block;padding:6px 0 6px 26px;text-decoration:none;color:var(--ink-2);line-height:1.35}
    .rail li a::before{content:"";position:absolute;left:0;top:10px;width:13px;height:13px;border-radius:50%;background:var(--ground);border:3px solid var(--line);box-sizing:border-box}
    .rail li a:hover{color:var(--ink)}
    .rail li a[aria-current="page"]{color:var(--ink);font-weight:700}
    .rail li a[aria-current="page"]::before{background:var(--line)}
    .prose{max-width:var(--measure);min-width:0}
    .prose h1{font-size:clamp(2.2rem,4vw,3.1rem);letter-spacing:-.03em;margin-bottom:.5em}
    .prose h2{font-size:1.6rem;margin:2.2em 0 .6em;letter-spacing:-.02em}
    .prose h3{font-size:1.2rem;margin:1.8em 0 .5em}
    .prose p,.prose ul,.prose ol{margin:0 0 1em}
    .prose li{margin:.3em 0}
    .prose blockquote{margin:1.4em 0;padding:14px 18px;border:1px solid var(--rule);border-radius:12px;background:var(--tint)}
    .prose .table{overflow:auto;border:1px solid var(--rule);border-radius:12px;margin:1.4em 0;background:var(--surface)}
    .prose table{font-size:15px}
    .prose th,.prose td{padding:10px 14px;border-bottom:1px solid var(--rule);text-align:left;vertical-align:top}
    .prose th{background:var(--tint);font-size:13.5px}
    .prose tr:last-child td{border-bottom:0}
    .prose .lede{font-size:1.15rem;color:var(--ink-2)}
    .prose .chart{margin:1.4em 0}
    .stations{display:grid;grid-template-columns:1fr 1fr;gap:14px;margin-top:clamp(40px,6vw,72px)}
    .stations a{display:block;padding:16px 18px;border:1px solid var(--rule);border-radius:12px;background:var(--surface);text-decoration:none;transition:border-color .2s var(--ease)}
    .stations a:hover{border-color:var(--line)}
    .stations small{display:block;font-size:13px;color:var(--ink-2);font-weight:700}
    .stations strong{display:block;margin-top:3px;font-size:1.05rem}
    .stations .next{text-align:right;grid-column:2}

    .ref-entry{margin:0 0 26px;padding:0 0 22px;border-bottom:1px solid var(--rule)}
    .ref-entry h3{font:800 1.2rem/1.2 var(--sans);margin:0 0 8px}
    .sig{font:500 14px/1.6 var(--mono);background:var(--tint);border:1px solid var(--rule);border-radius:10px;padding:10px 14px;overflow:auto}
    .ref-entry p{margin-top:10px}
    .ref-entry .meta{margin-top:8px;font-size:14px;color:var(--ink-2)}

    /* Cookbook. */
    .lines{display:grid;gap:clamp(44px,6vw,72px);padding-bottom:clamp(56px,7vw,96px)}
    .line-head{display:flex;align-items:baseline;flex-wrap:wrap;gap:6px 14px;margin-bottom:18px}
    .line-head h2{display:flex;align-items:center;gap:12px;font-size:1.55rem}
    .line-head h2::before{content:"";width:20px;height:20px;border-radius:50%;border:5px solid var(--c);box-sizing:border-box;flex:none}
    .line-head span{color:var(--ink-2);font-size:15px}
    .recipe-grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(200px,1fr));gap:14px}
    details.spec{margin-top:8px}
    details.spec summary{cursor:pointer;font-weight:700;padding:8px 0}

    /* Playground. */
    .pg{display:grid;grid-template-columns:minmax(0,5fr) minmax(0,6fr);gap:22px;padding-bottom:72px}
    .pg .bar{display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:10px}
    .pg select{font:600 15px var(--sans);padding:9px 12px;border-radius:10px;border:1px solid var(--rule);background:var(--surface);color:var(--ink);min-height:44px}
    .pg textarea{width:100%;min-height:460px;font:450 14px/1.6 var(--mono);padding:16px;border-radius:12px;border:1px solid var(--rule);background:var(--surface);color:var(--ink);resize:vertical}
    .pg .out{min-height:460px;border:1px solid var(--rule);border-radius:12px;background:var(--surface);display:grid;place-items:center;padding:12px;overflow:auto}
    .pg .out svg{width:100%;height:auto}
    .status{margin-top:10px;font-size:14px;color:var(--ink-2);white-space:pre-wrap;min-height:1.6em}
    .status.err{color:var(--red)}
    .page-head{padding:clamp(32px,5vw,56px) 0 clamp(20px,3vw,32px)}
    .page-head h1{font-size:clamp(2.2rem,4.4vw,3.4rem);letter-spacing:-.03em}
    .page-head p{margin-top:12px;color:var(--ink-2);max-width:62ch;font-size:1.08rem}

    footer{background:var(--navy);color:var(--navy-muted);padding:48px 0 56px;font-size:15px;border-top:1px solid var(--navy-rule)}
    footer .wrap{display:grid;grid-template-columns:2fr 1fr 1fr 1fr 1fr;gap:28px}
    footer h3{color:var(--navy-ink);font-size:14px;margin:0 0 12px}
    footer a{display:block;text-decoration:none;padding:4px 0;color:var(--navy-muted)}
    footer a:hover{color:var(--navy-ink)}
    footer .brand{color:var(--navy-ink)}

    @media (max-width:980px){
      .field .wrap,.drawn .wrap,.two,.two.wide-left,.two.wide-right,.pg{grid-template-columns:minmax(0,1fr)}
      .drawn .wrap>div:first-child,.two.wide-right>div:last-child{position:static}
      .thumbs{grid-template-columns:repeat(3,minmax(0,1fr))}
      .doc{grid-template-columns:minmax(0,1fr)}
      .rail{position:static;max-height:none;border:1px solid var(--rule);border-radius:12px;padding:16px;background:var(--surface);order:2}
      footer .wrap{grid-template-columns:1fr 1fr}
    }

    /* Design styles gallery */
    .style-stage{display:grid;grid-template-columns:minmax(0,1.5fr) minmax(0,1fr);gap:24px;align-items:start}
    .style-preview{position:sticky;top:16px;margin:0}
    .style-preview img{display:block;width:100%;height:auto;border:1px solid var(--rule);border-radius:14px;background:#fff}
    .style-preview figcaption{margin-top:10px;font:14px/1.5 var(--mono)}
    .style-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px}
    .style-card{display:block;text-align:left;padding:0;border:2px solid var(--rule);border-radius:12px;overflow:hidden;background:var(--surface);color:var(--ink);cursor:pointer;font:inherit;transition:border-color .2s var(--ease),transform .2s var(--ease)}
    .style-card:hover{transform:translateY(-2px)}
    .style-card[aria-pressed="true"]{border-color:var(--line)}
    .style-card:focus-visible{outline:3px solid var(--focus);outline-offset:2px}
    .style-card img{display:block;width:100%;height:auto;aspect-ratio:960/620;object-fit:cover;background:#fff}
    .style-card span{display:block;padding:9px 11px}
    .style-card strong{display:block;font-size:14px}
    .style-card small{display:block;color:var(--ink-2);font-size:12.5px;line-height:1.4;margin-top:2px}
    .style-strip{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:12px}
    .style-strip a{display:block;border:1px solid var(--rule);border-radius:12px;overflow:hidden;text-decoration:none;color:var(--ink);background:var(--surface)}
    .style-strip img{display:block;width:100%;height:auto;aspect-ratio:960/620;object-fit:cover}
    .style-strip span{display:block;padding:8px 10px;font-size:13.5px;font-weight:600}
    /* Recipe editor */
    .recipe-run{display:flex;align-items:center;gap:12px;margin:12px 0}
    .prose p,.prose li,.ref-entry p{overflow-wrap:anywhere}
    textarea.recipe-editor[hidden]{display:none}
    textarea.recipe-editor{display:block;width:100%;min-height:260px;font:14px/1.55 var(--mono);padding:14px;border:1px solid var(--rule);border-radius:12px;background:var(--surface);color:var(--ink);margin-bottom:12px}
    /* Live demos in frames */
    iframe.demo{display:block;width:100%;border:1px solid var(--rule);border-radius:14px;background:var(--surface)}
    .embed .mast,.embed .band,.embed footer,.embed .page-head,.embed .code{display:none}
    .embed .demo-page{padding:0!important}
    ul.plain,ol.plain{padding-left:1.2em}
    ul.plain.big li{font-size:18px;margin:6px 0}
    .sentence-demo{font-size:19px;line-height:1.9}
    /* Arena blind vote */
    .vote{border:1px solid var(--rule);border-radius:14px;padding:18px;background:var(--surface)}
    .vote-pair{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:14px}
    .vote-pick{position:relative;display:flex;align-items:center;justify-content:center;min-height:280px;padding:10px;border:2px solid var(--rule);border-radius:12px;background:#fff;cursor:pointer}
    .vote-pick img{max-width:100%;max-height:340px;height:auto}
    .vote-pick span{position:absolute;top:8px;left:10px;font-weight:700;color:#142033}
    .vote-pick[aria-pressed="true"]{border-color:var(--line)}
    .vote-pick:disabled{cursor:default}
    .vote-result{font-weight:600;min-height:1.4em}
    /* Search */
    .search-dialog{border:0;border-radius:14px;padding:0;width:min(640px,92vw);box-shadow:0 24px 60px -20px rgba(0,0,0,.5);background:var(--surface);color:var(--ink)}
    .search-dialog::backdrop{background:rgba(10,24,48,.45)}
    .search-dialog input{width:100%;font:inherit;font-size:18px;padding:16px 18px;border:0;border-bottom:1px solid var(--rule);background:transparent;color:var(--ink)}
    .search-dialog input:focus{outline:none}
    .search-dialog ol{list-style:none;margin:0;padding:6px;max-height:60vh;overflow:auto}
    .search-dialog li a{display:block;padding:10px 12px;border-radius:8px;text-decoration:none;color:var(--ink)}
    .search-dialog li a:hover,.search-dialog li a[aria-selected="true"]{background:var(--tint)}
    .search-dialog li small{display:block;color:var(--ink-2);font-size:13px}
    .search-dialog .kind{font:12px var(--mono);color:var(--ink-2);float:right}
    @media (max-width:900px){.style-stage{grid-template-columns:1fr}.style-preview{position:static}.style-strip{grid-template-columns:repeat(3,minmax(0,1fr))}.vote-pair{grid-template-columns:1fr}}
    @media (max-width:640px){
      body{font-size:16px}
      .mast .wrap{flex-wrap:wrap;gap:4px 12px;padding-top:10px;padding-bottom:6px}
      .route{order:3;flex-basis:100%;margin:0 -6px}
      .thumbs{grid-template-columns:repeat(2,minmax(0,1fr))}
      .stations{grid-template-columns:1fr}.stations .next{grid-column:1}
      .timetable td,.timetable th{padding:10px 12px}
      .install code{font-size:13.5px;padding:12px}
    }
  CSS

  JS = <<~'JS'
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
  JS

  module_function

  def page(title:, description:, body:, active: nil, path: "index.html", depth: 0, extra_head: "")
    up = "../" * depth
    line = (SECTIONS.find { |s| s[2] == active } || SECTIONS.first)[3]
    # The brand links home, so the route lists the other stations (and fits on one line).
    route = SECTIONS.reject { |s| s[2] == :home }.map do |label, href, key, _color|
      current = key == active ? %( aria-current="page") : ""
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
        <meta name="theme-color" content="#0e2240">
        <meta property="og:type" content="website">
        <meta property="og:title" content="#{h(title)}">
        <meta property="og:description" content="#{h(description)}">
        <meta property="og:url" content="#{canonical}">
        <meta property="og:image" content="#{SITE_URL}og-image.png">
        <meta name="twitter:card" content="summary_large_image">
        <link rel="icon" href="#{up}favicon.svg" type="image/svg+xml">
        <link rel="alternate" type="text/plain" href="#{up}llms.txt" title="llms.txt">
        <link rel="preload" href="#{up}assets/fonts/MPLUS1-latin.woff2" as="font" type="font/woff2" crossorigin>
        <link rel="stylesheet" href="#{up}assets/site.css">
        <script src="#{up}assets/site.js"></script>
        #{extra_head}
      </head>
      <body data-line="#{line}">
        <a class="skip" href="#main">Skip to content</a>
        <header class="mast">
          <div class="wrap">
            <a class="brand" href="#{up}index.html" aria-label="rbplot home">#{LOGO}<span>rbplot</span><span class="ver">#{Rbplot::VERSION}</span></a>
            <nav class="route" aria-label="Site">#{route}</nav>
            <div class="tools">
              <button class="icon-btn" type="button" data-search="#{up}" aria-label="Search the site (press /)">#{ICON_SEARCH}</button>
              <button class="icon-btn" type="button" data-theme-toggle aria-label="Switch between light and dark">#{ICON_THEME}</button>
              <a class="icon-btn" href="#{REPO}" aria-label="rbplot on GitHub">#{ICON_GITHUB}</a>
            </div>
          </div>
        </header>
        <div class="band" aria-hidden="true"></div>
        <dialog class="search-dialog" id="search" aria-label="Search"><input type="search" placeholder="Search recipes, guides, methods, styles" aria-label="Search"><ol></ol></dialog>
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
            <a class="brand" href="#{up}index.html">#{LOGO}<span>rbplot</span></a>
            <p style="max-width:36ch;margin-top:14px">Charts for Ruby, drawn by Ruby. MIT licensed. Built by <a href="https://pranavgarg.in/" style="display:inline">Pranav Garg</a>. Set in M PLUS 1 (SIL Open Font License).</p>
          </div>
          <div><h3>Guides</h3><a href="#{up}guides/rails-dashboards.html">Rails dashboards</a><a href="#{up}guides/rails-emails.html">Charts in emails</a><a href="#{up}guides/pdf-reports.html">PDF reports</a><a href="#{up}guides/maps-and-networks.html">Maps and networks</a><a href="#{up}guides/admin-panels.html">Admin panels</a><a href="#{up}guides/big-data.html">Big data</a></div>
          <div><h3>Explore</h3><a href="#{up}styles/index.html">Design styles</a><a href="#{up}features/outputs.html">Outputs</a><a href="#{up}features/chart-forms.html">New chart forms</a><a href="#{up}features/honest.html">Honest charts</a><a href="#{up}features/agents.html">For agents</a><a href="#{up}features/arena.html">Arena</a></div>
          <div><h3>Reference</h3><a href="#{up}reference.html">API reference</a><a href="#{up}cookbook/index.html">Cookbook</a><a href="#{up}schemas/spec.v1.json">Chart Spec schema</a><a href="#{up}llms.txt">llms.txt</a><a href="#{up}playground.html">Playground</a></div>
          <div><h3>Project</h3><a href="#{REPO}">GitHub</a><a href="#{REPO}/blob/main/CHANGELOG.md">Changelog</a><a href="#{REPO}/blob/main/ROADMAP.md">Roadmap</a><a href="#{REPO}/blob/main/SECURITY.md">Security</a></div>
        </div>
      </footer>
    HTML
  end

  # A document: the route rail (this line's stations), the reading column, and the
  # previous and next stations at the end.
  def document(rail:, body:, prev_link: nil, next_link: nil)
    stations = +""
    if prev_link || next_link
      stations << %(<nav class="stations" aria-label="Previous and next">)
      stations << %(<a href="#{prev_link[0]}"><small>Previous</small><strong>#{h(prev_link[1])}</strong></a>) if prev_link
      stations << %(<a class="next" href="#{next_link[0]}"><small>Next</small><strong>#{h(next_link[1])}</strong></a>) if next_link
      stations << "</nav>"
    end
    %(<div class="wrap doc"><aside class="rail" aria-label="Stations on this line">#{rail}</aside><article class="prose">#{body}#{stations}</article></div>)
  end

  def rail_group(title, links, current: nil)
    items = links.map do |href, label|
      cur = href == current ? %( aria-current="page") : ""
      %(<li><a href="#{href}"#{cur}>#{h(label)}</a></li>)
    end.join
    %(<h2>#{h(title)}</h2><ol>#{items}</ol>)
  end
end
