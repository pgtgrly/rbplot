# frozen_string_literal: true

# Pages beyond the home page: design styles, outputs and interaction, new chart forms,
# honest charts, agents, the Arena and speed. Every chart is drawn by rbplot when the site
# is built, from the code shown beside it. Data is from around the world.
module Showcase
  extend Site

  STYLE_NOTES = File.read(File.expand_path("../../lib/rbplot/theme_styles.rb", __dir__))
                    .scan(/^\s+# (.+)\n\s+(\w+): \{/).to_h { |note, name| [name.to_sym, note] }

  FEATURES = [
    ["outputs.html", "Outputs and interaction"],
    ["chart-forms.html", "New chart forms"],
    ["honest.html", "Honest charts"],
    ["agents.html", "Charts for agents"],
    ["arena.html", "The Arena"],
    ["speed.html", "Speed"]
  ].freeze

  module_function

  def snippet_svg(code) = run_snippet(code).to_svg

  def feature_page(pages, file, title, description, body)
    rail = rail_group("Features", FEATURES.map { |f, t| [f, t] }, current: file) +
           rail_group("More", [["../styles/index.html", "Design styles"], ["../cookbook/index.html", "Cookbook"],
                               ["../guides/rails-dashboards.html", "Guides"], ["../playground.html", "Playground"]])
    pages["features/#{file}"] = page(title: "#{title} · rbplot", description: description, path: "features/#{file}",
                                     active: :features, depth: 1, body: document(rail: rail, body: body))
  end

  def build(pages, docs)
    FileUtils.mkdir_p(File.join(docs, "styles"))
    FileUtils.mkdir_p(File.join(docs, "features"))
    FileUtils.mkdir_p(File.join(docs, "demos"))
    styles(pages, docs)
    outputs(pages, docs)
    chart_forms(pages)
    honest(pages)
    agents(pages)
    arena(pages, docs)
    speed(pages)
    features_index(pages)
  end

  # --- Design styles --------------------------------------------------------------------

  SPECIMEN = <<~RUBY
    fig, axes = Rbplot.subplots(2, 2, width: 960, height: 620, theme: STYLE, title: "Coffee, 2025")
    exports, price, share, farms = axes.flatten
    exports.grouped_bar({ "2024" => [3.9, 1.8, 0.8, 0.9], "2025" => [4.1, 1.7, 0.9, 1.1] },
                        categories: %w[Brazil Vietnam Colombia Ethiopia])
    exports.title = "Exports (million tonnes)"
    months = (0...12).map { |i| Date.new(2025, 1, 1) >> i }
    price.plot(months, months.each_index.map { |i| 210 + 18 * Math.sin(i / 1.9) + i * 3 }, label: "Arabica")
    price.plot(months, months.each_index.map { |i| 150 + 12 * Math.cos(i / 2.3) + i * 4 }, label: "Robusta")
    price.title = "Price (US cents per lb)"
    share.pie([38, 17, 9, 8, 28], labels: %w[Brazil Vietnam Colombia Indonesia Other])
    share.title = "Share of world exports (%)"
    r = Random.new(3)
    alt = Array.new(60) { 800 + r.rand * 1400 }
    farms.scatter(alt, alt.map { |a| 78 + a / 400.0 + r.rand * 3 })
    farms.title = "Farm altitude (m) and cup score"
    fig
  RUBY

  def styles(pages, docs)
    names = Rbplot::Theme.design_styles
    names.each do |name|
      fig = run_snippet(SPECIMEN.sub("STYLE", name.inspect))
      File.write(File.join(docs, "styles/#{name}.svg"), fig.to_svg)
    end
    cards = names.map do |name|
      label = name.to_s.split("_").map(&:capitalize).join(" ").sub("Neo Brutalist", "Neo-brutalist").sub("Y2k", "Y2K").sub("Retro70s", "Retro 70s")
      %(<button type="button" class="style-card" data-style="#{name}" aria-pressed="false"><img src="#{name}.svg" alt="" loading="lazy" width="320" height="207"><span><strong>#{h(label)}</strong><small>#{h(STYLE_NOTES[name].to_s)}</small></span></button>)
    end.join
    body = <<~HTML
      <div class="wrap">
        <header class="page-head"><h1>Design styles</h1><p>#{names.length} design languages, not palettes. A style sets the surface, type, grid and spines, and can add ink outlines, hard shadows, hatching, glow, a hand-drawn wobble, paper texture or a frame. Every style keeps text at WCAG AA contrast, orders its colours so the first four stay apart with colour blindness, and lifts chart marks to 3:1 unless they carry an outline. Styles work in SVG, PNG, PDF, the interactive widget and WebGL.</p></header>
        <div class="style-stage">
          <figure class="style-preview"><img id="style-preview" src="#{names.first}.svg" alt="The same coffee dashboard in the #{names.first} style" width="960" height="620"><figcaption><code id="style-code">Rbplot.figure(theme: #{names.first.inspect})</code></figcaption></figure>
          <div class="style-grid" role="group" aria-label="Pick a style">#{cards}</div>
        </div>
        <h2 class="gap-top">The code behind every card</h2>
        #{code_block(SPECIMEN.sub("STYLE", ":risograph"))}
        <p class="muted">Use a style anywhere a theme is accepted: <code>Rbplot.figure(theme: :punk)</code>, <code>Rbplot.style.use(:swiss)</code>, <code>rbplot_chart(theme: :nordic)</code>, or <code>"theme": "synthwave"</code> in a Chart Spec. Make your own with <code>Rbplot::Theme.register(:name, effects: { outline: { width: 2 }, shadow: { dx: 4, dy: 4 } }, ...)</code>.</p>
      </div>
      <script>
      (function(){
        var img = document.getElementById("style-preview"), code = document.getElementById("style-code");
        document.querySelectorAll(".style-card").forEach(function(b, i){
          if (i === 0) b.setAttribute("aria-pressed", "true");
          b.addEventListener("click", function(){
            document.querySelectorAll(".style-card[aria-pressed=true]").forEach(function(o){ o.setAttribute("aria-pressed", "false"); });
            b.setAttribute("aria-pressed", "true");
            img.src = b.dataset.style + ".svg";
            img.alt = "The same coffee dashboard in the " + b.dataset.style + " style";
            code.textContent = "Rbplot.figure(theme: :" + b.dataset.style + ")";
          });
        });
      })();
      </script>
    HTML
    pages["styles/index.html"] = page(title: "Design styles · rbplot", path: "styles/index.html", active: :styles, depth: 1,
                                      description: "#{names.length} chart design languages for rbplot, from brutalist and punk to boho, Swiss, risograph and wabi-sabi.",
                                      body: body)
  end

  # --- Outputs and interaction ----------------------------------------------------------------

  def outputs(pages, docs)
    cities = { "Lagos" => 27.5, "Mumbai" => 28.0, "São Paulo" => 20.5, "Berlin" => 10.5, "Toronto" => 8.0 }
    weather_code = <<~RUBY
      days = (0...365).map { |d| Date.new(2025, 1, 1) + d }
      fig, ax = Rbplot.subplots(figsize: [9, 4.4])
      ax.title = "Daily mean temperature, 2025 (illustrative)"
      #{cities.map { |c, m| "ax.plot(days, days.each_index.map { |i| #{m} + #{c == "Berlin" || c == "Toronto" ? 10 : 2.5} * -Math.cos((i - 15) * 2 * Math::PI / 365) + 1.5 * Math.sin(i * 0.7) }, label: #{c.inspect})" }.join("\n")}
      ax.ylabel = "°C"
      fig
    RUBY
    interactive = run_snippet(weather_code).to_interactive_html
    write_demo(pages, "demos/interactive.html", "Interactive chart", interactive, weather_code,
               "Drag to zoom (the axis re-ticks), click a legend entry to hide a city, press T for the data table and S to hear the series.")

    dash_rows = %w[Jan Feb Mar Apr May Jun].each_with_index.flat_map do |m, i|
      { "Americas" => [30, 3], "Europe" => [26, 2], "Asia-Pacific" => [22, 5], "Africa" => [9, 4] }.flat_map do |region, (base, growth)|
        %w[Starter Pro].map { |plan| { month: m, region: region, plan: plan, mrr: (base + i * growth) * (plan == "Pro" ? 1300 : 420) } }
      end
    end
    dashboard = Rbplot.dashboard(dash_rows, title: "Revenue", subtitle: "Click a bar or a chip to filter everything",
                                            theme: :adaptive) do |d|
      d.filter(:plan, label: "Plan")
      d.kpi("MRR", :mrr, agg: :sum, format: :currency)
      d.bar(x: :region, y: :mrr, title: "MRR by region", format: :currency)
      d.line(x: :month, y: :mrr, title: "MRR by month", format: :currency)
    end.to_html
    write_demo(pages, "demos/dashboard.html", "Cross-filtering dashboard", dashboard,
               "Rbplot.dashboard(rows, title: \"Revenue\") do |d|\n  d.filter(:plan, label: \"Plan\")\n  d.kpi(\"MRR\", :mrr, agg: :sum, format: :currency)\n  d.bar(x: :region, y: :mrr, format: :currency)\n  d.line(x: :month, y: :mrr, format: :currency)\nend.to_html",
               "Filtering happens in the page, with no server round trip.")

    quick = Rbplot.figure(width: 600, height: 360, title: "Weekly signups")
    quick.gca.bar(%w[Mon Tue Wed Thu Fri], [120, 165, 218, 190, 284], show_values: true)
    File.binwrite(File.join(docs, "assets/signups.pdf"), quick.to_pdf(pdfa: true, title: "Weekly signups"))
    File.binwrite(File.join(docs, "assets/signups.png"), quick.to_png(scale: 2))
    File.write(File.join(docs, "assets/signups.svg"), quick.to_svg)
    vl = JSON.pretty_generate(Rbplot::Agent::VegaLite.from_figure(quick))
    rows = [
      ["SVG", "fig.to_svg", "assets/signups.svg", "Inline in HTML, emails, docs. Text stays text; dark mode with theme: :adaptive."],
      ["PNG", "fig.to_png(scale: 2)", "assets/signups.png", "Retina images for email and chat; complex scripts shaped with HarfBuzz."],
      ["PDF/A-2b", "fig.to_pdf(pdfa: true)", "assets/signups.pdf", "Tagged, archival, fonts embedded; PDF/UA-1 with pdfua: true. Checked with veraPDF."],
      ["Interactive HTML", "fig.to_interactive_html", "../demos/interactive.html", "Zoom, legend toggles, data table, sonification, CSV and SVG download."],
      ["WebGL", "fig.to_webgl_html", "../demos/webgl.html", "Hundreds of thousands of points on the GPU, with live SVG axes."],
      ["Dashboard", "Rbplot.dashboard(rows) { ... }", "../demos/dashboard.html", "Cross-filtering KPIs and charts from one block of Ruby."],
      ["Terminal", "fig.to_terminal", nil, "Braille dots in any terminal, for CLIs and logs."],
      ["Chart Spec", "fig.to_spec", "../schemas/spec.v1.json", "The figure as JSON, with a published schema; from_spec rebuilds it exactly."],
      ["Vega-Lite", "fig.to_vega_lite", nil, "Export to (and import from) Vega-Lite v5."]
    ].map do |name, call, href, what|
      link = href ? %(<a href="#{href}">#{h(name)}</a>) : h(name)
      %(<tr><td>#{link}</td><td><code>#{h(call)}</code></td><td>#{h(what)}</td></tr>)
    end.join
    body = <<~HTML
      <h1>Outputs and interaction</h1>
      <p class="lede">One figure, every format. Static outputs for documents and email, interactive widgets for the browser, and JSON for programs. Nothing needs a JavaScript build or a CDN.</p>
      <div class="table"><table><thead><tr><th>Output</th><th>Call</th><th>Use it for</th></tr></thead><tbody>#{rows}</tbody></table></div>
      <h2>Interactive widget</h2>
      <p>Hover for values, drag to zoom with re-ticking axes, toggle series from the legend, read the data as a table, or listen to it. Keyboard accessible.</p>
      <iframe class="demo" src="../demos/interactive.html#embed" title="Interactive temperature chart for five cities" loading="lazy" height="520"></iframe>
      <h2>Cross-filtering dashboard</h2>
      <iframe class="demo" src="../demos/dashboard.html#embed" title="Cross-filtering revenue dashboard" loading="lazy" height="640"></iframe>
      <h2>WebGL for large data</h2>
      <p>#{go("../demos/webgl.html", "Pan and zoom through 400,000 points")}</p>
      <h2>Terminal</h2>
      <pre class="terminal" aria-label="The signups chart drawn with Braille dots">#{h(quick.to_terminal(color: false, cols: 60))}</pre>
      <h2>Vega-Lite</h2>
      #{code_block(vl.lines.first(18).join + "  …\n", "json", label: "fig.to_vega_lite")}
    HTML
    feature_page(pages, "outputs.html", "Outputs and interaction",
                 "rbplot writes SVG, PNG, PDF/A, interactive HTML, WebGL, dashboards, terminal art, Chart Spec JSON and Vega-Lite from one figure.", body)
  end

  def write_demo(pages, path, title, widget, code, note)
    body = <<~HTML
      <div class="wrap demo-page" style="padding-bottom:56px">
        <header class="page-head"><h1>#{h(title)}</h1><p>#{h(note)}</p></header>
        <figure><div class="chart">#{widget}</div></figure>
        #{code_block(code)}
      </div>
    HTML
    pages[path] = page(title: "#{title} · rbplot", description: note, path: path, depth: 1, body: body)
  end

  # --- New chart forms -------------------------------------------------------------------

  FORMS = [
    ["Revision chart", "How a published number changed between releases: first estimate dashed, older releases faded, the latest solid, the total revision shaded and stated.", <<~RUBY],
      q = (1..8).map { |i| Date.new(2023 + (i - 1) / 4, ((i - 1) % 4) * 3 + 1, 1) }
      first = [100, 103, 101, 106, 108, 111, 109, 114]
      fig, ax = Rbplot.subplots(figsize: [7, 3.8])
      ax.title = "Euro-area output, as published"
      ax.vintage(q, { "2024-04-30" => first,
                      "2024-10-31" => first.map { |v| v * 1.012 },
                      "2025-01-31" => first.each_with_index.map { |v, i| v * (1.02 + i * 0.003) } })
      fig
    RUBY
    ["Before and after", "Old values as ghost outlines, new ones solid, the largest changes labelled. Rbplot.diff_chart builds it from two figures, or from a chart's own history.", <<~RUBY],
      fig, ax = Rbplot.subplots(figsize: [7, 3.8])
      ax.title = "Visitors by country, this month and last (thousands)"
      ax.delta(%w[Japan Germany Brazil Kenya Canada], [420, 310, 180, 95, 260], [460, 240, 210, 150, 255])
      fig
    RUBY
    ["Rank probabilities", "The chance each item finishes at each rank, simulated from estimates and their uncertainty. Shows when a league table's order is mostly noise.", <<~RUBY],
      fig, ax = Rbplot.subplots(figsize: [7, 3.8])
      ax.title = "University rankings: how sure is the order?"
      ax.rank_probabilities({ "Tokyo" => [86, 3], "Melbourne" => [84, 4], "Toronto" => [83.5, 2],
                              "Zurich" => [79, 5], "Cape Town" => [72, 3] })
      fig
    RUBY
    ["Evidence bars", "Solid up to the lower bound of the 95% interval, fading to the upper bound. A bar resting on little data looks tentative.", <<~RUBY],
      fig, ax = Rbplot.subplots(figsize: [7, 3.8])
      ax.title = "Conversion by plan"
      ax.evidence_bar(%w[Free Starter Pro Enterprise], [2.1, 4.8, 6.2, 9.5],
                      n: [12_000, 3_400, 800, 45], sd: [14, 21, 24, 29])
      ax.ylabel = "Conversion (%)"
      fig
    RUBY
    ["Driver bridge", "A change in revenue split into volume, mix and price, computed for you and drawn as a waterfall whose steps add up exactly.", <<~RUBY],
      fig, ax = Rbplot.subplots(figsize: [7, 3.8])
      ax.title = "Why revenue grew"
      ax.driver_bridge(before: { "Basic" => { units: 1000, price: 10 }, "Pro" => { units: 300, price: 40 } },
                       after:  { "Basic" => { units: 1050, price: 10.5 }, "Pro" => { units: 380, price: 42 } })
      fig
    RUBY
    ["Lens bars", "When a few bars dwarf the rest, an inset redraws the small ones on their own scale, without breaking the main axis.", <<~RUBY],
      fig, ax = Rbplot.subplots(figsize: [7, 3.8])
      ax.title = "Cloud regions by spend ($ thousand)"
      ax.lens_bar(%w[us-east eu-west ap-south sa-east af-south me-central], [9200, 7100, 380, 240, 120, 60])
      fig
    RUBY
    ["Agent trace", "What an AI agent did: one lane per kind of step, a bar per call, failures in red, token use as marker area.", <<~RUBY],
      fig, ax = Rbplot.subplots(figsize: [7, 3.4])
      ax.title = "One research task"
      ax.agent_trace([{ name: "plan", kind: "model", start: 0, end: 2.1, tokens: 1800 },
                      { name: "search", kind: "tool", start: 2.2, end: 3.0 },
                      { name: "fetch", kind: "tool", start: 3.1, end: 5.6, status: "error" },
                      { name: "fetch", kind: "tool", start: 5.7, end: 6.9 },
                      { name: "read", kind: "model", start: 7.0, end: 9.8, tokens: 5200 },
                      { name: "answer", kind: "model", start: 10.0, end: 12.0, tokens: 900 }])
      fig
    RUBY
  ].freeze

  def chart_forms(pages)
    sections = FORMS.map do |title, why, code|
      anchor = title.downcase.gsub(/[^a-z0-9]+/, "-")
      %(<h2 id="#{anchor}">#{h(title)}</h2><p>#{h(why)}</p><figure class="chart">#{snippet_svg(code)}</figure>#{code_block(code)})
    end.join
    sentence = Rbplot.sentence("Revenue rose {spark:12,14,13,18,21} to €4.2 million, {bar:42/50} of target, {delta:+12%} on last month; {dots:7/10} regions grew.")
    body = <<~HTML
      <h1>New chart forms</h1>
      <p class="lede">Charts for questions the usual set answers badly: revisions, uncertainty in rankings, how sure an estimate is, why a number moved, and what an agent did. Each is built from ordinary marks, exports to Chart Spec, and renders in every format.</p>
      #{sections}
      <h2 id="word-scale">Charts inside sentences</h2>
      <p>Graphics at the height of the text, for emails, reports and summaries. Each has an accessible label with its numbers.</p>
      <p class="sentence-demo">#{sentence}</p>
      #{code_block('Rbplot.sentence("Revenue rose {spark:12,14,13,18,21} to €4.2 million, {bar:42/50} of target, {delta:+12%} on last month; {dots:7/10} regions grew.")')}
    HTML
    feature_page(pages, "chart-forms.html", "New chart forms",
                 "Revision charts, rank probabilities, evidence bars, driver bridges, lens bars, agent traces and word-scale charts in rbplot.", body)
  end

  # --- Honest charts -------------------------------------------------------------------------

  def honest(pages)
    bad_code = <<~RUBY
      fig, ax = Rbplot.subplots(figsize: [6, 3.6])
      ax.title = "Average delivery time (contact: ops@example.com)"
      ax.bar(%w[Nairobi Lima Hanoi Oslo], [31.2, 33.8, 32.5, nil])
      ax.set_ylim(30, 35)
      fig
    RUBY
    bad = run_snippet(bad_code)
    report = bad.lint
    diag_rows = report.diagnostics.map do |d|
      %(<li><span class="sev #{d.severity}">#{d.layer.to_s.tr("_", " ")}</span><span>#{h(d.message)}</span></li>)
    end.join
    manifest = JSON.pretty_generate(report.corrected_figure.verify.to_h[:properties].transform_values { |p| p.slice(:status, :method) })
    fixed = report.corrected_figure
    fixed.receipt!(source: "Logistics data, illustrative")
    hist_code = <<~RUBY
      fig.commit("First draft")
      fig.gca.title = "Average delivery time, days"
      fig.commit("Clearer title")
      fig.log          # revisions with what changed
      fig.undo         # back to the first draft
      fig.save("delivery.rbplot")                     # spec, history, fingerprint, checks
      fig.save("shareable.rbplot", embed_data: false) # the same without the numbers
    RUBY
    rec_rows = Array.new(8) { |i| %w[Kenya Peru Vietnam Norway].map { |c| { "country" => c, "year" => 2018 + i, "exports" => 50 + i * (c == "Vietnam" ? 9 : 4) + c.length } } }.flatten
    rec = Rbplot.recommend(rec_rows, intent: :compare_growth, measure: :exports, dimension: :country, time: :year)
    rec_md = rec.candidates.first(3).each_with_index.map { |c, i| "<li><strong>#{i + 1}. #{h(c.name)}</strong> (#{c.score}): #{h(c.reasons.join("; "))}</li>" }.join
    rej = rec.rejected.map { |r| "<li>#{h(Rbplot::Recommend::CHART_NAMES.fetch(r[:chart], r[:chart].to_s))}: #{h(r[:reason])}</li>" }.join
    body = <<~HTML
      <h1>Honest charts</h1>
      <p class="lede">A chart can be well drawn and still mislead. rbplot reads what it drew and says so: a linter across nine layers, a verification manifest that separates checked facts from judgement calls, a receipt on the chart itself, and version history you can undo.</p>
      <h2>The linter</h2>
      <p><code>Rbplot::Critic.analyze</code> takes an rbplot figure, a Chart Spec, or a Vega-Lite spec from another tool, and checks perceptual, accessibility, layout, data-integrity, time-axis, statistical, units and privacy problems. It returns suggested fixes and a repaired copy.</p>
      <div class="two"><figure><div class="chart">#{bad.to_svg}</div>#{code_block(bad_code)}</figure>
      <div><ul class="critique">#{diag_rows}</ul>#{code_block("report = Rbplot::Critic.analyze(fig)   # or fig.lint\nreport.diagnostics\nreport.suggested_fixes\nreport.corrected_spec      # or corrected_vega_lite")}</div></div>
      <h2>Repaired, with a receipt</h2>
      <p>The corrected copy restores the zero baseline, masks the email address, and its footer says how many values are drawn and missing, which data it shows, and how many checks passed.</p>
      <figure class="chart">#{fixed.to_svg}</figure>
      <h2>Verification manifest</h2>
      <p><code>fig.verify</code> checks properties exhaustively at render time: every value is drawn or accounted for, scales keep order, bar lengths are proportional from zero, stacks add up, downsampling keeps the extremes, nothing leaves the canvas. Judgements such as readability are labelled heuristic. Nothing here claims to be a proof. <code>fig.to_svg(manifest: true)</code> embeds it.</p>
      #{code_block(manifest, "json", label: "fig.verify.to_h[:properties]")}
      <h2>History</h2>
      <p>Charts are versioned like code. Revisions are Chart Specs, stored as JSON Patches, so a <code>.rbplot</code> file diffs cleanly in git.</p>
      #{code_block(hist_code)}
      <h2>Recommendations, with reasons</h2>
      <p><code>Rbplot.recommend(rows, intent: :compare_growth, ...)</code> profiles the data and ranks charts without a model call, explaining each pick and each rejection. <code>Rbplot.explore</code> draws the top candidates side by side.</p>
      <ol class="plain">#{rec_md}</ol><p class="muted">Not recommended:</p><ul class="plain">#{rej}</ul>
    HTML
    feature_page(pages, "honest.html", "Honest charts",
                 "rbplot's chart linter, verification manifest, receipts, chart history and recommendations.", body)
  end

  # --- Agents --------------------------------------------------------------------------------------

  def agents(pages)
    tools = Rbplot::Agent::Tools::DEFINITIONS.map do |d|
      %(<tr><td><code>#{h(d[:name])}</code></td><td>#{h(d[:description].split(/(?<=\.)\s/).first)}</td></tr>)
    end.join
    fig = Rbplot.figure(width: 560, height: 340)
    fig.gca.bar(%w[Web App Partner], [420, 310, 140], show_values: true)
    fig.gca.title = "Orders by channel"
    spec = JSON.pretty_generate(JSON.parse(fig.to_spec.to_json))
    board = File.join(File.expand_path("../..", __dir__), "benchmarks/nl2chart/results/leaderboard.md")
    board_html = File.exist?(board) ? markdown(File.read(board)) : "<p>No model results are published yet; the reference answers score 100% and keep the scorer honest.</p>"
    py = File.exist?(File.expand_path("../../packages/python/README.md", __dir__))
    body = <<~HTML
      <h1>Charts for agents</h1>
      <p class="lede">A model should never redraw a whole chart because a legend overlaps a title. rbplot gives agents a schema to write, a linter to check against, exact geometry to inspect instead of screenshots, patches to edit with, and history to roll back.</p>
      <h2>#{Rbplot::Agent::Tools::DEFINITIONS.length} tools over MCP</h2>
      <p>Run <code>rbplot mcp</code> and connect any MCP client. Files a tool writes stay inside the working directory (or <code>RBPLOT_MCP_OUTPUT_DIR</code>); specs from a model never read local files.</p>
      <div class="table"><table><thead><tr><th>Tool</th><th>What it does</th></tr></thead><tbody>#{tools}</tbody></table></div>
      <h2>The Chart Spec</h2>
      <div class="two">#{code_block(spec.lines.first(20).join + "  …\n", "json", label: "fig.to_spec")}<figure class="chart">#{fig.to_svg}</figure></div>
      <h2>Benchmark</h2>
      <p>Plain-language chart requests with machine-checkable answers. Any model, writing rbplot specs or Vega-Lite, is scored the same way.</p>
      #{board_html}
      #{py ? "<h2>From Python</h2><p>A thin client drives the same engine through its spec and protocol.</p>" + code_block(%(import rbplot\nsvg = rbplot.render({"series": [{"type": "bar", "x": ["a", "b"], "y": [3, 5]}]})\nreport = rbplot.lint(vega_lite_spec)), "python") : ""}
    HTML
    feature_page(pages, "agents.html", "Charts for agents",
                 "rbplot's MCP tools, Chart Spec, benchmark and clients for AI agents.", body)
  end

  # --- Arena ---------------------------------------------------------------------------------------------

  def arena(pages, docs)
    root = File.expand_path("../..", __dir__)
    obj = File.join(root, "benchmarks/arena/results/objective.json")
    body = +"<h1>The Arena</h1><p class=\"lede\">The same charts drawn by rbplot, matplotlib and Vega-Lite with each library's defaults, scored on things anyone can check in the files. Adapters are small scripts, so other libraries can join.</p>"
    if File.exist?(obj)
      data = JSON.parse(File.read(obj))
      cols = %w[median_render_ms median_svg_kb deterministic title_as_text accessible_name description dark_mode responsive]
      head = %w[Library ms KB Deterministic Title\ as\ text Accessible\ name Description Dark\ mode Responsive]
      rows = data["summary"].map { |lib, s| "<tr><td>#{h(lib)} #{h(s["version"])}</td>#{cols.map { |c| "<td class=\"num\">#{h(s[c])}</td>" }.join}</tr>" }.join
      body << "<div class=\"table\"><table><thead><tr>#{head.map { |x| "<th>#{x}</th>" }.join}</tr></thead><tbody>#{rows}</tbody></table></div>"
      body << "<p class=\"muted\">Median of three in-process renders to SVG on one machine (#{h(data["platform"])}), excluding start-up. rbplot fails the dark-mode check by default: only <code>theme: :adaptive</code> follows the reader's setting.</p>"
    end
    results = File.join(root, "benchmarks/arena/results")
    if File.exist?(File.join(results, "pairs.json"))
      FileUtils.rm_rf(File.join(docs, "arena"))
      FileUtils.mkdir_p(File.join(docs, "arena"))
      FileUtils.cp_r(File.join(results, "blind"), File.join(docs, "arena/blind"))
      %w[pairs.json pairs-reveal.json].each { |f| FileUtils.cp(File.join(results, f), File.join(docs, "arena", f)) }
      body << <<~HTML
        <h2>Vote blind</h2>
        <p>Two charts of the same task, unlabelled. Pick the one you would rather publish; the libraries are revealed after you vote. Votes stay in your browser. Copy them into a GitHub issue to share them.</p>
        <div class="vote" id="vote" aria-live="polite">
          <p class="vote-brief" id="vote-brief">Loading…</p>
          <div class="vote-pair"><button type="button" class="vote-pick" data-side="0"><img alt="Chart A" id="vote-a"><span>A</span></button><button type="button" class="vote-pick" data-side="1"><img alt="Chart B" id="vote-b"><span>B</span></button></div>
          <p class="vote-result" id="vote-result"></p>
          <p><button type="button" class="btn" id="vote-next">Next pair</button> <button type="button" class="btn" id="vote-copy">Copy my votes</button> <span class="muted" id="vote-count"></span></p>
        </div>
        <script>
        (function(){
          var data, reveal, pairs = [], at = 0, votes = [];
          try { votes = JSON.parse(localStorage.getItem("rbplot-arena-votes") || "[]"); } catch (e) {}
          var $ = function(id){ return document.getElementById(id); };
          function save(){ try { localStorage.setItem("rbplot-arena-votes", JSON.stringify(votes)); } catch (e) {} $("vote-count").textContent = votes.length + " votes"; }
          function show(){
            var p = pairs[at % pairs.length], t = p.task, byId = {};
            t.entries.forEach(function(e){ byId[e.id] = e; });
            $("vote-brief").textContent = t.title + ". " + t.brief;
            $("vote-a").src = "../arena/" + byId[p.ids[0]].png; $("vote-b").src = "../arena/" + byId[p.ids[1]].png;
            $("vote-result").textContent = "";
            document.querySelectorAll(".vote-pick").forEach(function(b){ b.disabled = false; b.removeAttribute("aria-pressed"); });
          }
          function name(id){ var r = (reveal.ids || reveal)[id]; return r ? (r.library + " " + (r.version || "")) : id; }
          fetch("../arena/pairs.json").then(function(r){ return r.json(); }).then(function(d){
            data = d;
            d.tasks.forEach(function(t){ t.pairs.forEach(function(ids){ pairs.push({ task: t, ids: ids }); }); });
            for (var i = pairs.length - 1; i > 0; i--) { var j = Math.floor(Math.random() * (i + 1)); var x = pairs[i]; pairs[i] = pairs[j]; pairs[j] = x; }
            save(); show();
          });
          document.querySelectorAll(".vote-pick").forEach(function(b){
            b.addEventListener("click", function(){
              var p = pairs[at % pairs.length], side = +b.dataset.side;
              document.querySelectorAll(".vote-pick").forEach(function(o){ o.disabled = true; });
              b.setAttribute("aria-pressed", "true");
              (reveal ? Promise.resolve(reveal) : fetch("../arena/pairs-reveal.json").then(function(r){ return r.json(); })).then(function(rv){
                reveal = rv;
                votes.push({ task: p.task.task, winner: name(p.ids[side]).trim(), loser: name(p.ids[1 - side]).trim() });
                save();
                $("vote-result").textContent = "A: " + name(p.ids[0]) + " · B: " + name(p.ids[1]);
              });
            });
          });
          $("vote-next").addEventListener("click", function(){ at++; show(); });
          $("vote-copy").addEventListener("click", function(){ navigator.clipboard.writeText(JSON.stringify(votes, null, 1)); $("vote-copy").textContent = "Copied"; });
        })();
        </script>
      HTML
    end
    body << "<p>#{go("#{Site::REPO}/tree/main/benchmarks/arena", "Run it yourself")}</p>"
    feature_page(pages, "arena.html", "The Arena", "rbplot, matplotlib and Vega-Lite drawing the same charts with their defaults, scored on checkable properties.", body)
  end

  def unused_copy_arena_images(root, docs, pairs_path)
    pairs = JSON.parse(File.read(pairs_path))
    FileUtils.mkdir_p(File.join(docs, "arena"))
    out = File.join(root, "benchmarks/arena/out")
    Array(pairs["tasks"] || pairs).each do |t|
      Array(t["entries"] || t["charts"]).each do |e|
        src = File.join(out, e["path"].to_s.sub(%r{\A(?:out/)?}, ""))
        dst = File.join(docs, "arena", e["path"].to_s.sub(%r{\A(?:out/)?}, ""))
        next unless File.exist?(src)

        FileUtils.mkdir_p(File.dirname(dst))
        FileUtils.cp(src, dst)
      end
    end
    File.write(File.join(docs, "arena/pairs.json"), File.read(pairs_path))
  end

  # --- Speed -----------------------------------------------------------------------------------------------

  def speed(pages)
    root = File.expand_path("../..", __dir__)
    md = File.join(root, "benchmarks/results/million.md")
    body = +"<h1>Speed</h1><p class=\"lede\">Rendering cost should depend on the pixels you draw, not on how many rows you have. Big scatters become density images, long lines keep their extremes at pixel resolution, and databases do the aggregation where they can.</p>"
    body << (File.exist?(md) ? markdown(File.read(md)) : "<p>Benchmarks are in <code>benchmarks/</code>.</p>")
    body << "<p>#{go("../demos/webgl.html", "400,000 points in the browser")} #{go("../guides/big-data.html", "The big data guide")}</p>"
    feature_page(pages, "speed.html", "Speed", "How fast rbplot renders a million points, measured against matplotlib and Plotly.", body)
  end

  def features_index(pages)
    cards = FEATURES.map { |f, t| %(<li><a href="#{f}"><strong>#{h(t)}</strong></a></li>) }.join
    body = "<h1>Features</h1><p class=\"lede\">What rbplot does beyond drawing a chart.</p><ul class=\"plain big\">#{cards}<li><a href=\"../styles/index.html\"><strong>Design styles</strong></a></li></ul>"
    rail = rail_group("Features", FEATURES.map { |f, t| [f, t] })
    pages["features/index.html"] = page(title: "Features · rbplot", path: "features/index.html", active: :features, depth: 1,
                                        description: "rbplot features: outputs, new chart forms, honest charts, agents, the Arena and speed.",
                                        body: document(rail: rail, body: body))
  end
end
