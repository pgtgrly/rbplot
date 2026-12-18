# frozen_string_literal: true

# Builds the documentation site in docs/ (https://pranavgarg.in/rbplot/).
#   bundle exec rake docs
#
# Every chart on the site is rendered by rbplot at build time from the code shown next
# to it, so the code and the picture cannot drift apart.
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "rbplot"
require "date"
require "json"
require "benchmark"
require "fileutils"
require_relative "site/layout"
require_relative "site/gallery"

DOCS = File.expand_path("../docs", __dir__)
ROOT = File.expand_path("..", __dir__)
TODAY = Date.today.iso8601
Rbplot::Style.use(:adaptive)

def run_snippet(code)
  eval(code, TOPLEVEL_BINDING.dup, "(site)") # rubocop:disable Security/Eval -- build-time, repository code only
end

def svg_of(obj)
  obj.is_a?(String) ? obj : obj.to_svg
end

include Site # rubocop:disable Style/MixinUsage

# ---------------------------------------------------------------------------
# Home page
# ---------------------------------------------------------------------------

hero_code = <<~RUBY
  r = Random.new(11)
  days = (0...365).map { |d| Date.new(2025, 1, 1) + d }
  active = days.each_with_index.map do |day, i|
    base = 4_200 + i * 9.5 + 600 * Math.sin(i / 58.0)
    (day.saturday? || day.sunday? ? base * 0.78 : base) + r.rand(-160..160)
  end
  weekly = active.each_cons(7).map { |w| w.sum / 7.0 }

  fig, ax = Rbplot.subplots(figsize: [11.6, 4.4])
  ax.title = "Daily active users, 2025"
  ax.subtitle = "Dots are days; the line is the seven-day average"
  ax.scatter(days, active, s: 1.6, alpha: 0.4, label: "Daily", tooltips: false)
  ax.plot(days.drop(6), weekly, label: "7-day average", linewidth: 2.4,
          tooltip: "%{x}: %{y} users on average")
  ax.yformatter = :grouped
  fig
RUBY
hero_fig = run_snippet(hero_code)
hero_html = hero_fig.to_interactive_html

quick_code = <<~RUBY
  fig, ax = Rbplot.subplots(figsize: [6, 3.8])
  ax.title = "Weekly signups"
  ax.bar(%w[Mon Tue Wed Thu Fri], [120, 165, 218, 190, 284], show_values: true)
  fig.save("signups.svg")   # or .pdf, .png, .html, .txt
RUBY
quick_fig, = run_snippet(quick_code.sub(/^fig\.save.*$/, "fig"))
terminal = quick_fig.to_terminal(color: false, cols: 64)

gallery_html = GALLERY.map do |g|
  out = run_snippet(g[:code])
  chart = svg_of(out)
  replay = g[:replay] ? %(<button type="button" class="btn ghost" data-replay="#fig-#{g[:id]}" style="padding:7px 12px;font-size:13px">Replay</button>) : ""
  <<~HTML
    <figure class="figure#{g[:wide] ? ' wide' : ''}" id="fig-#{g[:id]}">
      <div class="chart">#{chart}</div>
      <figcaption><strong>#{h(g[:title])}</strong>#{h(g[:caption])} #{replay}</figcaption>
      <details class="src"><summary>The code for this chart</summary>#{code_block(g[:code])}</details>
    </figure>
  HTML
end.join

# Honest by default: a misleading chart, what critique says, and the polished fix.
honest_code = <<~RUBY
  fig, ax = Rbplot.subplots(figsize: [5.6, 3.6])
  ax.title = "Uptime by region (%)"
  ax.bar(%w[EU US APAC], [99.2, 99.6, 98.9])
  ax.set_ylim(98.5, 99.8)          # makes APAC look three times worse than US
  fig.critique.issues               # => what rbplot reports
RUBY
bad_fig, bad_ax = Rbplot.subplots(figsize: [5.6, 3.6])
bad_ax.title = "Uptime by region (%)"
bad_ax.bar(%w[EU US APAC], [99.2, 99.6, 98.9])
bad_ax.set_ylim(98.5, 99.8)
issues = bad_fig.critique.issues
bad_svg = bad_fig.to_svg
fixed_fig = Rbplot.from_spec(bad_fig.to_spec)
changes = fixed_fig.polish!
fixed_svg = fixed_fig.to_svg
issues_html = issues.first(5).map do |i|
  %(<li><span class="sev #{i.severity}">#{i.severity}</span><span>#{h(i.message)}</span></li>)
end.join

# Agents: spec beside the chart, plus a JSON Patch.
agent_fig, agent_ax = Rbplot.subplots(figsize: [5.6, 3.6])
agent_ax.title = "Orders by channel"
agent_ax.bar(%w[Web App Partner], [420, 310, 140], show_values: true)
spec_json = JSON.pretty_generate(JSON.parse(agent_fig.to_spec.to_json))
               .gsub(/\[\s*((?:"[^"\n]*"|-?[\d.]+)(?:,\s*(?:"[^"\n]*"|-?[\d.]+))*)\s*\]/m) { "[#{Regexp.last_match(1).gsub(/\s*\n\s*/, ' ')}]" }
patched = Rbplot.patch(agent_fig, [{ "op" => "replace", "path" => "/title", "value" => "Orders by channel, Q4" },
                                   { "op" => "add", "path" => "/series/0/color", "value" => "#c2410c" }])

# Dashboard demo.
dash_rows = %w[Jan Feb Mar Apr May Jun].each_with_index.flat_map do |m, i|
  %w[Americas Europe India].flat_map do |region|
    %w[Starter Pro].map do |plan|
      { month: m, region: region, plan: plan,
        mrr: ((region == "India" ? 18 : 30) + i * (region == "India" ? 6 : 3)) * (plan == "Pro" ? 1300 : 420) }
    end
  end
end
dashboard_html = Rbplot.dashboard(dash_rows, title: "Revenue", subtitle: "Click a bar or a chip to filter everything", theme: :adaptive) do |d|
  d.filter(:plan, label: "Plan")
  d.kpi("MRR", :mrr, agg: :sum, format: :currency)
  d.bar(x: :region, y: :mrr, title: "MRR by region", format: :currency)
  d.line(x: :month, y: :mrr, title: "MRR by month", format: :currency)
end.to_html

# Measured performance (on the machine that built this page).
perf = []
n = 100_000
lx = Array.new(n) { |i| i.to_f }
ly = lx.map { |x| Math.sin(x / 900.0) * 50 + Math.cos(x / 37.0) * 6 }
perf << ["Line, 100,000 points, to SVG", Benchmark.realtime { f, a = Rbplot.subplots; a.plot(lx, ly); f.to_svg }]
rs = Random.new(3)
sx = Array.new(n) { rs.rand }
sy = sx.map { |x| x + rs.rand * 0.3 }
perf << ["Scatter, 100,000 points, to SVG", Benchmark.realtime { f, a = Rbplot.subplots; a.scatter(sx, sy, s: 1.5); f.to_svg }]
perf << ["Bar chart to PNG at 2x", Benchmark.realtime { quick_fig.to_png(scale: 2) }]
perf << ["Bar chart to PDF", Benchmark.realtime { quick_fig.to_pdf }]
fmt_time = ->(t) { t < 0.1 ? "#{(t * 1000).round} ms" : format("%.2f s", t) }
# WebGL: a day of request latencies (log axis, time axis), every point kept.
latency_fig = lambda do |n, figsize|
  r = Random.new(11)
  t0 = Time.utc(2026, 3, 2)
  ts = Array.new(n) { t0 + r.rand * 86_400 }.sort
  ms = ts.map do |t|
    h = (t - t0) / 3600.0
    base = 38 + 22 * Math.exp(-((h - 13)**2) / 8.0) + 30 * Math.exp(-((h - 20)**2) / 3.0)
    v = base * Math.exp(0.35 * Math.sqrt(-2 * Math.log(1 - r.rand)) * Math.cos(2 * Math::PI * r.rand))
    v *= 6 + r.rand * 20 if r.rand < 0.004
    v
  end
  fig, ax = Rbplot.subplots(figsize: figsize)
  ax.title = "#{n.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} requests in a day"
  ax.subtitle = "Response time (ms), log scale"
  ax.scatter(ts, ms, alpha: n > 100_000 ? 0.12 : 0.22, size: 1.6, label: "request")
  ax.set_yscale(:log)
  ax.legend(false) if ax.respond_to?(:legend)
  fig
end
webgl_home = latency_fig.call(50_000, [11.6, 4.4]).to_webgl_html
webgl_demo = latency_fig.call(400_000, [12, 6.2]).to_webgl_html

perf_rows = perf.map { |label, t| %(<tr><td>#{h(label)}</td><td class="num">#{fmt_time.call(t)}</td></tr>) }.join
ruby_desc = "Ruby #{RUBY_VERSION}#{defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled? ? ' with YJIT' : ''}"

home = <<~HTML
  <div class="wrap">
    <section class="hero">
      <h1>Charts for Ruby,<br><em>in pure Ruby.</em></h1>
      <p class="lede">One gem with no runtime dependencies draws SVG, PDF, PNG, interactive HTML and terminal charts, in Rails views, emails, reports and notebooks, or for an AI agent.</p>
      <div class="install">
        <span class="cmd"><span class="dollar">$</span> bundle add rbplot --github pgtgrly/rbplot <button type="button" data-copy="bundle add rbplot --github pgtgrly/rbplot">Copy</button></span>
        <a class="link-arrow" href="playground.html">Try it in your browser &rarr;</a>
        <a class="link-arrow" href="guides/rails-dashboards.html">Read the guides &rarr;</a>
      </div>
      <figure class="figure hero-figure">
        <div class="chart">#{hero_html}</div>
        <figcaption>
          <span>Drag across the chart to zoom: the axis is re-ticked, not stretched. Double-click to reset.</span>
          <span><kbd>&larr;</kbd> <kbd>&rarr;</kbd> step through points &middot; <kbd>T</kbd> data table &middot; <kbd>S</kbd> listen</span>
        </figcaption>
        <details class="src"><summary>The code for this chart</summary>#{code_block(hero_code)}</details>
      </figure>
    </section>
  </div>

  <section class="band">
    <div class="wrap split">
      <div>
        <h2>Four lines to a <em>finished</em> chart.</h2>
        <p class="muted prose">Sensible ticks, readable labels, accessible colours and no chart junk come by default. The same figure saves as SVG, PDF, PNG, interactive HTML or text, picked by file extension.</p>
        #{code_block(quick_code)}
      </div>
      <figure class="figure">
        <div class="chart">#{quick_fig.to_svg}</div>
        <figcaption>And the same figure in a terminal, as Braille dots:</figcaption>
        <pre class="code" style="margin:0"><code style="display:block;overflow:auto;background:var(--paper-2);border:1px solid var(--rule);border-radius:10px;padding:14px 16px;font:12px/1.15 var(--mono);color:var(--ink-2)">#{h(terminal)}</code></pre>
      </figure>
    </div>
  </section>

  <section class="band" id="gallery">
    <div class="wrap">
      <div class="intro">
        <h2>Every chart here was drawn by <em>the code beneath it.</em></h2>
        <p>The site is built by running these snippets, so what you read is exactly what rbplot draws. Switch the theme (top right) and the charts follow.</p>
      </div>
      <div class="gallery">#{gallery_html}</div>
    </div>
  </section>

  <section class="band" id="rails">
    <div class="wrap">
      <div class="intro">
        <h2>Made for <em>Rails.</em></h2>
        <p>Server-rendered charts with no JavaScript build, from the view to the inbox to the PDF.</p>
      </div>
      <div class="points">
        <div class="point"><h3>Charts from your models</h3><p>Helpers take hashes from ActiveRecord or groupdate. Grammar charts on a relation run their <code>GROUP BY</code> in the database.</p>#{code_block(%(<%= rbplot_line_chart(Order.group_by_day(:created_at).sum(:total),\n                      title: "Revenue per day", yformatter: :currency) %>), 'erb')}</div>
        <div class="point"><h3>Zoom that drives Turbo</h3><p>Drag-to-zoom emits the selected range; the generated Stimulus controller reloads a Turbo Frame with it.</p>#{code_block(%(<div data-controller="rbplot-brush" data-rbplot-brush-frame-value="orders">\n  <%= rbplot_interactive_chart { |fig, ax| ax.plot(@days, @totals) } %>\n</div>), 'erb')}</div>
        <div class="point"><h3>Emails that respect dark mode</h3><p>Inline-attached retina PNGs, with a dark variant for clients that support it.</p>#{code_block(%(attach_rbplot(fig, name: "signups", dark: true)\n# in the view:\nrbplot_mail_picture("signups", alt: "Signups by weekday")))}</div>
        <div class="point"><h3>Inside the admin you already run</h3><p>A component for ActiveAdmin, a field for Avo and Administrate, and charts for Blazer's saved queries.</p>#{code_block(%(# ActiveAdmin
panel("Orders") { rbplot Order.group_by_day(:created_at).count }
# Avo
field :sales, as: :rbplot_chart do record.sales_by_month end))}</div>
        <div class="point"><h3>Big data, still one gem</h3><p>Large results switch to a WebGL widget that pans and zooms through every point, with live axes.</p>#{code_block(%(<%= rbplot_chart(interactive: :webgl) { |fig, ax|
      ax.scatter(@times, @latency_ms, alpha: 0.2) } %>), 'erb')}</div>
        <div class="point"><h3>PDF reports in pure Ruby</h3><p>Headings, paragraphs, vector charts and tables, with page numbers. No headless browser.</p>#{code_block(%(Rbplot.report(title: "Q4 review") do |r|\n  r.text("Revenue grew 18% quarter over quarter.")\n  r.figure(fig)\n  r.table(rows)\nend.save("q4.pdf")))}</div>
      </div>
      <figure class="figure" style="margin-top:clamp(48px,6vw,80px)">
        <div class="chart">#{dashboard_html}</div>
        <figcaption><strong>A cross-filtering dashboard from one block of Ruby.</strong>Built with <code>Rbplot.dashboard</code>; the filtering runs in the page with no server round trip and no CDN.</figcaption>
      </figure>
    </div>
  </section>

  <section class="band" id="agents">
    <div class="wrap">
      <div class="intro">
        <h2>Made for <em>agents,</em> too.</h2>
        <p>Every figure is also a small JSON document. Models can write it, check it without looking at pixels, and edit it with a patch instead of starting over.</p>
      </div>
      <div class="split">
        <div>#{code_block(spec_json.lines.first(24).join + (spec_json.lines.length > 24 ? "  …\n" : ''), 'json', label: 'Chart Spec')}</div>
        <figure class="figure">
          <div class="chart">#{agent_fig.to_svg}</div>
          <figcaption><code>fig.to_spec</code> on the left; <code>Rbplot.from_spec</code> rebuilds this chart pixel for pixel, however it was made.</figcaption>
        </figure>
      </div>
      <div class="points" style="margin-top:clamp(48px,6vw,80px)">
        <div class="point"><h3>Edit with JSON Patch</h3><p>Two operations retitle and recolour the chart above, without resending its data.</p>#{code_block(%(Rbplot.patch(fig, [\n  { "op" => "replace", "path" => "/title", "value" => "Orders by channel, Q4" },\n  { "op" => "add", "path" => "/series/0/color", "value" => "#c2410c" }\n])))}<div class="chart" style="margin-top:14px">#{patched.to_svg}</div></div>
        <div class="point"><h3>Speak Vega-Lite</h3><p>Models already write Vega-Lite well. rbplot reads it, and exports to it; CI checks the exports with the official compiler.</p>#{code_block(%(fig = Rbplot.from_vega_lite(spec)\nfig.to_vega_lite))}<h3 style="margin-top:28px">Plug into any assistant</h3><p>A built-in MCP server renders, critiques and refines charts.</p>#{code_block(%({ "mcpServers": { "rbplot": { "command": "rbplot", "args": ["mcp"] } } }), 'json')}</div>
      </div>
    </div>
  </section>

  <section class="band" id="honest">
    <div class="wrap">
      <div class="intro">
        <h2>Honest <em>by default.</em></h2>
        <p><code>fig.critique</code> reads the rendered chart and flags what misleads: truncated baselines, colliding labels, poor contrast, bars on log scales. <code>fig.polish!</code> fixes what it safely can.</p>
      </div>
      <div class="split">
        <figure class="figure">
          <div class="chart">#{bad_svg}</div>
          <figcaption><strong>Before.</strong>A cropped axis makes a 0.7-point gap look like a chasm.</figcaption>
          #{code_block(honest_code)}
        </figure>
        <div>
          <ul class="critique">#{issues_html}</ul>
          <figure class="figure" style="margin-top:28px">
            <div class="chart">#{fixed_svg}</div>
            <figcaption><strong>After <code>fig.polish!</code></strong>#{h(changes.map { |c| c.sub(/\AAxes #\d+: /, '') }.join('; ').capitalize)}.</figcaption>
          </figure>
        </div>
      </div>
    </div>
  </section>

  <section class="band" id="fast">
    <div class="wrap split">
      <div>
        <h2>Quick enough to <em>render per request.</em></h2>
        <p class="muted prose">Long lines are downsampled without losing peaks, dense scatters become one embedded image, and a million points can be datashaded in about a second. Add the optional <code>rbplot-native</code> gem and the heavy paths run 2 to 20 times faster with identical output. Timings below were measured when this page was built (#{h(ruby_desc)}, one CPU core, pure Ruby).</p>
      </div>
      <div class="table"><table><thead><tr><th>Task</th><th class="num">Time</th></tr></thead><tbody>#{perf_rows}</tbody></table></div>
    </div>
    <div class="wrap">
      <figure class="figure" style="margin-top:clamp(48px,6vw,80px)">
        <div class="chart">#{webgl_home}</div>
        <figcaption><strong>Every point, on the GPU.</strong><code>fig.to_webgl_html</code> keeps all 50,000 points: scroll to zoom, drag to pan, Shift-drag to zoom to a box, and the axes re-tick as you go. <a href="demos/webgl.html">Try 400,000 points &rarr;</a></figcaption>
      </figure>
    </div>
  </section>

  <section class="band">
    <div class="wrap">
      <h2>Start <em>now.</em></h2>
      <div class="install" style="margin-top:20px">
        <span class="cmd"><span class="dollar">$</span> bundle add rbplot --github pgtgrly/rbplot <button type="button" data-copy="bundle add rbplot --github pgtgrly/rbplot">Copy</button></span>
        <a class="link-arrow" href="reference.html">API reference &rarr;</a>
        <a class="link-arrow" href="#{REPO}">Source on GitHub &rarr;</a>
      </div>
    </div>
  </section>
HTML

pages = {}
pages["index.html"] = page(
  title: "rbplot: charts for Ruby, in pure Ruby",
  description: "A zero-dependency plotting library for Ruby and Rails: SVG, PDF, PNG, interactive HTML and terminal charts, maps, PDF reports, and a JSON chart format for AI agents.",
  body: home, active: :home
)

# ---------------------------------------------------------------------------
# Reference (generated from the code)
# ---------------------------------------------------------------------------

dsl_src = File.read(File.join(ROOT, "lib/rbplot/artist/axes/plotting_dsl.rb"))
doc_for = lambda do |name|
  lines = dsl_src.lines
  idx = lines.index { |l| l =~ /^\s*def #{Regexp.escape(name.to_s)}\(/ }
  return "" unless idx

  comments = []
  j = idx - 1
  while j >= 0 && lines[j].strip.start_with?("#")
    comments.unshift(lines[j].strip.sub(/^#\s?/, ""))
    j -= 1
  end
  comments.take_while { |c| !c.start_with?("ax.", "Rbplot", "fig") && !c.strip.empty? }.join(" ")
end

CATEGORIES = {
  "Lines and areas" => %i[plot step fill fill_between area stem],
  "Bars" => %i[bar barh grouped_bar stacked_bar stacked_bar_z broken_barh waterfall funnel bullet],
  "Points and relationships" => %i[scatter regplot smooth residplot predict_curve hexbin datashade],
  "Distributions" => %i[hist kde rug ecdf boxplot violinplot ridgeline],
  "Matrices and fields" => %i[heatmap imshow contour contourf quiver streamplot confusion_matrix cohort_heatmap calendar_heatmap],
  "Parts of a whole and flows" => %i[pie treemap sankey],
  "Maps and networks" => %i[choropleth geo_scatter network],
  "Finance and forecasting" => %i[candlestick errorbar fan_chart roc_curve pr_curve],
  "3D" => %i[plot3d scatter3d plot_surface plot_wireframe],
  "Annotations" => %i[axhline axvline axhspan axvspan text annotate]
}.freeze

signature = lambda do |name|
  meth = Rbplot::Agent::Calls.dsl_method(name)
  parts = meth.parameters.filter_map do |kind, pname|
    case kind
    when :req then "<b>#{h(Rbplot::Agent::Calls::RENAME.fetch(pname, pname))}</b>"
    when :opt then "#{h(Rbplot::Agent::Calls::RENAME.fetch(pname, pname))} = nil"
    when :key then "#{pname}:"
    when :keyreq then "<b>#{pname}:</b>"
    when :keyrest then "**opts"
    end
  end
  "ax.#{name}(#{parts.join(', ')})"
rescue NameError
  nil
end

ref_nav = +""
ref_body = +"<h1>API reference</h1><p class=\"muted\">Generated from rbplot #{Rbplot::VERSION}'s source. Each Axes plotting method is listed with its parameters and its Chart Spec <code>type</code>; spec series use the same parameter names. Typed signatures are in <a href=\"#{REPO}/blob/main/sig/rbplot.rbs\"><code>sig/rbplot.rbs</code></a>.</p>"
CATEGORIES.each do |cat, names|
  anchor = cat.downcase.gsub(/[^a-z0-9]+/, "-")
  ref_nav << %(<div class="group">#{h(cat)}</div>)
  ref_body << %(<h2 id="#{anchor}">#{h(cat)}</h2>)
  names.each do |name|
    sig = signature.call(name) or next
    type = Rbplot::Agent::Calls::TYPES[name]
    desc = doc_for.call(name)
    ref_nav << %(<a href="#ax-#{name}">#{name}</a>)
    ref_body << %(<div class="ref-entry" id="ax-#{name}"><h3>#{name}</h3><div class="sig">#{sig}</div>) +
                (desc.empty? ? "" : "<p>#{inline(desc)}</p>") +
                (type ? %(<div class="meta">Chart Spec type: <code>#{type}</code></div>) : "") + "</div>"
  end
end
module_funcs = Rbplot.singleton_methods(false).sort.map do |m|
  params = Rbplot.method(m).parameters.filter_map do |k, n|
    { req: n.to_s, opt: "#{n} = …", key: "#{n}:", keyreq: "#{n}:", rest: "*#{n}", keyrest: "**opts" }[k]
  end
  %(<tr><td><code>Rbplot.#{m}</code></td><td class="muted" style="font:13px/1.5 var(--mono)">(#{h(params.join(', '))})</td></tr>)
end.join
ref_nav << %(<div class="group">Module</div><a href="#module">Rbplot.*</a><a href="#figure">Figure</a>)
ref_body << %(<h2 id="module">Module functions</h2><div class="table"><table><tbody>#{module_funcs}</tbody></table></div>)
fig_methods = (Rbplot::Figure.public_instance_methods(false) + Rbplot::Notebook::FigureDisplay.public_instance_methods(false))
              .uniq.sort.reject { |m| m.to_s.end_with?("=") }
ref_body << %(<h2 id="figure">Figure</h2><p>#{fig_methods.map { |m| "<code>#{m}</code>" }.join(' ')}</p>)
pages["reference.html"] = page(
  title: "API reference · rbplot", description: "Every rbplot plotting method with its parameters and Chart Spec type, generated from the source.",
  path: "reference.html", active: :reference,
  body: %(<div class="wrap doc"><aside aria-label="Reference sections">#{ref_nav}</aside><article>#{ref_body}</article></div>)
)

# ---------------------------------------------------------------------------
# Guides (Markdown in docs/guides)
# ---------------------------------------------------------------------------

guides = Dir[File.join(DOCS, "guides/*.md")].sort.map do |path|
  md = File.read(path, encoding: "UTF-8")
  title = md[/^#\s+(.+)$/, 1]
  [File.basename(path, ".md"), title, md]
end
guide_nav = %(<div class="group">Guides</div>) +
            guides.map { |slug, title, _| %(<a href="#{slug}.html" data-slug="#{slug}">#{h(title)}</a>) }.join +
            %(<div class="group">More</div><a href="../reference.html">API reference</a><a href="../playground.html">Playground</a><a href="#{REPO}/blob/main/STABILITY.md">Stability policy</a>)
guides.each do |slug, title, md|
  nav = guide_nav.sub(%(data-slug="#{slug}"), %(aria-current="page"))
  pages["guides/#{slug}.html"] = page(
    title: "#{title} · rbplot", description: md.lines.find { |l| l.strip.length > 40 && !l.start_with?("#") }.to_s.strip[0, 155],
    path: "guides/#{slug}.html", active: :guides, depth: 1,
    body: %(<div class="wrap doc"><aside aria-label="Guides">#{nav}</aside><article>#{markdown(md)}</article></div>)
  )
end

# ---------------------------------------------------------------------------
# Playground (rbplot running in ruby.wasm in the browser)
# ---------------------------------------------------------------------------

presets = {
  "Bar chart" => quick_code.sub(/^fig\.save.*$/, "fig"),
  "Dates and a trend line" => <<~RUBY,
    days = (0...90).map { |d| Date.new(2025, 1, 1) + d }
    visits = days.each_with_index.map { |_, i| 300 + i * 4 + 40 * Math.sin(i / 6.0) }
    fig, ax = Rbplot.subplots
    ax.title = "Visits"
    ax.plot(days, visits, label: "Visits")
    ax.smooth((0...90).to_a.map(&:to_f), visits, ci: false, scatter: false) rescue nil
    fig
  RUBY
  "Map of India" => GALLERY.find { |g| g[:id] == "india" }[:code],
  "Network" => GALLERY.find { |g| g[:id] == "network" }[:code],
  "Rupees and locales" => GALLERY.find { |g| g[:id] == "rupees" }[:code],
  "Small multiples" => GALLERY.find { |g| g[:id] == "facets" }[:code]
}
preset_options = presets.keys.map { |k| %(<option>#{h(k)}</option>) }.join
playground = <<~HTML
  <div class="wrap">
    <section class="hero" style="padding-bottom:12px">
      <h1 style="font-size:clamp(2.3rem,4.6vw,3.6rem)">Playground</h1>
      <p class="lede">Real rbplot, running in your browser on <a href="https://github.com/ruby/ruby.wasm">ruby.wasm</a>. Edit the code and press Run. The first run downloads Ruby (about 8&nbsp;MB, cached afterwards); nothing is sent to a server.</p>
    </section>
    <div class="pg">
      <div>
        <div class="bar">
          <label class="muted" for="preset" style="font-size:14px">Example</label>
          <select id="preset">#{preset_options}</select>
          <button class="btn" id="run" type="button">Run</button>
          <span class="muted" style="font-size:13px">or <kbd>Ctrl</kbd> + <kbd>Enter</kbd></span>
        </div>
        <textarea id="code" spellcheck="false" aria-label="Ruby code"></textarea>
        <p class="status" id="status" role="status">Ruby is not loaded yet.</p>
      </div>
      <div class="out" id="out" aria-live="polite"><span class="muted">The chart appears here.</span></div>
    </div>
  </div>
  <script>
  (function(){
    var presets = #{Rbplot.script_json(presets)};
    var code = document.getElementById("code"), out = document.getElementById("out"), status = document.getElementById("status");
    var run = document.getElementById("run"), preset = document.getElementById("preset");
    var vm = null, loading = null;
    function setPreset(){ code.value = presets[preset.value]; }
    preset.addEventListener("change", setPreset); setPreset();
    function say(msg, err){ status.textContent = msg; status.className = "status" + (err ? " err" : ""); }
    function loadScript(src){ return new Promise(function(ok, fail){ var s = document.createElement("script"); s.src = src; s.onload = ok; s.onerror = fail; document.head.appendChild(s); }); }
    function boot(){
      if (loading) return loading;
      loading = (async function(){
        say("Downloading Ruby…");
        await loadScript("https://cdn.jsdelivr.net/npm/@ruby/wasm-wasi@2.10.1/dist/browser.umd.js");
        var res = await fetch("https://cdn.jsdelivr.net/npm/@ruby/3.3-wasm-wasi@2.10.1/dist/ruby+stdlib.wasm");
        var mod = await WebAssembly.compileStreaming(res);
        say("Starting Ruby…");
        var result = await window["ruby-wasm-wasi"].DefaultRubyVM(mod, { consolePrint: false });
        vm = result.vm;
        say("Loading rbplot…");
        var src = await (await fetch("playground/rbplot.rb")).text();
        vm.eval(src);
        vm.eval('require "js"; require "date"; Rbplot::Style.use(:adaptive)');
        return vm;
      })();
      loading.catch(function(e){ loading = null; say("Could not start Ruby: " + e.message, true); });
      return loading;
    }
    async function execute(){
      run.disabled = true;
      try {
        await boot();
        say("Running…");
        var t0 = performance.now();
        window.__rbplotCode = code.value;
        var svg = vm.eval('__src = JS.global[:__rbplotCode].to_s\\n__obj = eval(__src, TOPLEVEL_BINDING.dup, "playground")\\n' +
          '__obj = __obj.first if __obj.is_a?(Array) && __obj.first.respond_to?(:to_svg)\\n' +
          '__obj.respond_to?(:to_svg) ? __obj.to_svg : (__obj.is_a?(String) && __obj.start_with?("<svg") ? __obj : raise("The last line should return a figure (fig)"))').toString();
        out.innerHTML = svg;
        say("Rendered in " + Math.round(performance.now() - t0) + " ms by rbplot #{Rbplot::VERSION}.");
      } catch (e) {
        say(String(e.message || e).split("\\n").slice(0, 6).join("\\n"), true);
      } finally {
        run.disabled = false;
      }
    }
    run.addEventListener("click", execute);
    code.addEventListener("keydown", function(e){ if ((e.ctrlKey || e.metaKey) && e.key === "Enter") { e.preventDefault(); execute(); } });
  })();
  </script>
HTML
pages["playground.html"] = page(
  title: "Playground · rbplot", description: "Run rbplot in your browser with ruby.wasm: edit Ruby, see the chart.",
  path: "playground.html", active: :playground, body: playground
)

demo_body = <<~HTML
  <div class="wrap">
    <section class="hero" style="padding-bottom:12px">
      <h1 style="font-size:clamp(2.3rem,4.6vw,3.6rem)">400,000 points, <em>all of them.</em></h1>
      <p class="lede">Rendered by <code>fig.to_webgl_html</code>. Scroll to zoom (Shift for time only, Alt for latency only), drag to pan, Shift-drag to zoom to a box, double-click to reset. Hover a point to read it.</p>
    </section>
    <figure class="figure"><div class="chart">#{webgl_demo}</div></figure>
    <div style="margin-top:28px">#{code_block(%(fig, ax = Rbplot.subplots(figsize: [12, 6.2])\nax.scatter(timestamps, latency_ms, alpha: 0.12, size: 1.6)\nax.set_yscale(:log)\nFile.write("latency.html", fig.to_webgl_html)))}</div>
    <p class="muted prose" style="margin:24px 0 64px">The page carries the data as Float32, about 8 bytes a point. Axes, labels and gridlines are SVG and re-tick at every zoom level. Browsers without WebGL2 draw the same picture with Canvas 2D. More in the <a href="../guides/big-data.html">big data guide</a>.</p>
  </div>
HTML
pages["demos/webgl.html"] = page(
  title: "400,000 points with WebGL · rbplot", description: "rbplot's WebGL widget: pan and zoom through 400,000 points with live axes.",
  path: "demos/webgl.html", depth: 1, body: demo_body
)

# ---------------------------------------------------------------------------
# Write everything
# ---------------------------------------------------------------------------

FileUtils.mkdir_p(File.join(DOCS, "assets"))
FileUtils.mkdir_p(File.join(DOCS, "guides"))
FileUtils.mkdir_p(File.join(DOCS, "demos"))
FileUtils.mkdir_p(File.join(DOCS, "schemas"))
File.write(File.join(DOCS, "assets/site.css"), Site::CSS)
File.write(File.join(DOCS, "assets/site.js"), Site::JS)
pages.each { |path, html| File.write(File.join(DOCS, path), html) }
system(RbConfig.ruby, File.join(ROOT, "script/build_wasm_bundle.rb"), File.join(DOCS, "playground/rbplot.rb"), out: File::NULL) or abort("wasm bundle failed")

# Social card: rendered by rbplot itself.
Rbplot::Style.use(:impeccable)
og, og_ax = Rbplot.subplots(width: 600, height: 315)
og.suptitle("rbplot: charts for Ruby, in pure Ruby")
og_ax.subtitle = "SVG · PDF · PNG · interactive HTML · maps · reports · zero dependencies"
months = (1..12).map { |m| Date.new(2025, m, 1) }
og_ax.plot(months, [38, 41, 45, 47, 52, 55, 61, 63, 70, 74, 81, 88], label: "Americas")
og_ax.plot(months, [12, 14, 17, 21, 24, 29, 33, 38, 44, 50, 57, 66], label: "India")
og_ax.direct_labels = true
og.caption = "pranavgarg.in/rbplot"
File.binwrite(File.join(DOCS, "og-image.png"), og.to_png(scale: 2))

File.write(File.join(DOCS, "favicon.svg"), <<~SVG)
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><rect x="1" y="1" width="22" height="22" rx="6" fill="#18181b"/><path d="M5.5 16.5 9.5 12l3.2 2.4L18.5 7" fill="none" stroke="#faf9f6" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/><circle cx="18.5" cy="7" r="1.9" fill="#2dd4bf"/></svg>
SVG

urls = ["", "reference.html", "playground.html", "demos/webgl.html"] + guides.map { |slug, _, _| "guides/#{slug}.html" } + %w[llms.txt llms-full.txt schemas/spec.v1.json]
File.write(File.join(DOCS, "sitemap.xml"), <<~XML)
  <?xml version="1.0" encoding="UTF-8"?>
  <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
  #{urls.map { |u| "  <url><loc>#{SITE_URL}#{u}</loc><lastmod>#{TODAY}</lastmod></url>" }.join("\n")}
  </urlset>
XML
File.write(File.join(DOCS, "robots.txt"), "User-agent: *\nAllow: /\n\nSitemap: #{SITE_URL}sitemap.xml\n")
File.write(File.join(DOCS, "schemas/spec.v1.json"), JSON.pretty_generate(Rbplot.spec_schema))
llms = File.read(File.join(ROOT, "llms.txt"))
File.write(File.join(DOCS, "llms.txt"), llms)
full = [llms, File.read(File.join(ROOT, "README.md")), *guides.map(&:last), File.read(File.join(ROOT, "STABILITY.md"))].join("\n\n---\n\n")
File.write(File.join(DOCS, "llms-full.txt"), full)
File.write(File.join(DOCS, ".nojekyll"), "")

stale = %w[index.html].map { |f| File.join(DOCS, f) } # rewritten above
_ = stale
total = pages.sum { |_, html| html.bytesize }
puts "Built #{pages.size} pages (#{(total / 1024.0).round} KB HTML) + assets, playground bundle, SEO files in docs/"
