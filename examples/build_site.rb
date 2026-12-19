# frozen_string_literal: true

# Builds the documentation site in docs/ (https://pranavgarg.in/rbplot/).
#   bundle exec rake docs
#
# Every chart on the site is drawn by rbplot at build time from the code shown next to it,
# so the code and the picture cannot drift apart. Design notes: examples/site/DESIGN.md.
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
Dir[File.expand_path("../gems/*/lib", __dir__)].each { |dir| $LOAD_PATH.unshift(dir) } # rbplot-maps, rbplot-admin
require "rbplot"
require "date"
require "json"
require "benchmark"
require "fileutils"
require_relative "site/layout"
require_relative "site/showcase"
require_relative "cookbook/recipes"

DOCS = File.expand_path("../docs", __dir__)
ROOT = File.expand_path("..", __dir__)
TODAY = Date.today.iso8601
include Site # rubocop:disable Style/MixinUsage

def run_snippet(code)
  eval(code, TOPLEVEL_BINDING.dup, "(site)") # rubocop:disable Security/Eval -- build-time, repository code only
end

def go(href, label)
  %(<a class="go" href="#{href}">#{label} #{ICON_ARROW}</a>)
end

def install_box
  cmd = "bundle add rbplot --github pgtgrly/rbplot"
  %(<div class="install"><code>#{h(cmd)}</code><button class="btn" type="button" data-copy="#{h(cmd)}">Copy</button></div>)
end

# Long data arrays shortened for display (the cookbook shows specs, not datasets).
def shorten_arrays(obj)
  case obj
  when Hash then obj.transform_values { |v| shorten_arrays(v) }
  when Array
    if obj.length > 40 && obj.none? { |v| v.is_a?(Hash) }
      obj.first(6).map { |v| shorten_arrays(v) } + ["… #{obj.length - 6} more values"]
    else
      obj.map { |v| shorten_arrays(v) }
    end
  else obj
  end
end

def human_bytes(n)
  n < 1024 ? "#{n} B" : n < 1_048_576 ? "#{(n / 1024.0).round(1)} KB" : "#{(n / 1_048_576.0).round(2)} MB"
end

def ms(t)
  return "<1 ms" if t < 0.0005

  t < 0.1 ? "#{(t * 1000).round} ms" : format("%.2f s", t)
end

# Themes made from the site's own design tokens (examples/site/DESIGN.md).
SIGNAGE = { "background" => "#0e2240", "foreground" => "#eaf0f7", "muted" => "#a8b8cf", "border" => "#2a4470",
            "primary" => "#ef6c24" }.freeze
LIGHT = { "background" => "#ffffff", "foreground" => "#142033", "muted" => "#46556b", "border" => "#e3e8ee",
          "primary" => "#0078b0", "chart-1" => "#0078b0", "chart-2" => "#d4561c", "chart-3" => "#3a8a25",
          "chart-4" => "#cf2f29", "chart-5" => "#7a5fc8", "chart-6" => "#9c5e31", "chart-7" => "#a88200",
          "chart-8" => "#5a6b80" }.freeze
Rbplot::Theme.from_tokens(SIGNAGE, name: :signage, dark: true)
Rbplot::Theme.from_tokens(LIGHT, name: :site_light)
Rbplot::Style.use(:adaptive)

# ---------------------------------------------------------------------------
# Home: the opening field
# ---------------------------------------------------------------------------

hero_code = <<~RUBY
  Rbplot::Theme.from_tokens({ "background" => "#0e2240", "foreground" => "#eaf0f7",
                              "muted" => "#a8b8cf", "border" => "#2a4470" }, name: :signage, dark: true)
  km = { "Tokyo" => 0, "Ochanomizu" => 2.6, "Yotsuya" => 6.6, "Shinjuku" => 10.3,
         "Nakano" => 14.7, "Ogikubo" => 18.7, "Kichijōji" => 22.6, "Mitaka" => 24.2,
         "Kokubunji" => 31.4, "Tachikawa" => 37.5, "Hachiōji" => 47.4, "Takao" => 53.1 }
  services = { # colour, km per minute, minutes between trains, stops
    "Rapid" => ["#ef6c24", 0.9, 6, km.keys],
    "Special Rapid" => ["#00a0d8", 1.25, 20, km.keys - %w[Ogikubo Kichijōji]],
    "Limited Express" => ["#e23b35", 1.6, 30, %w[Tokyo Shinjuku Tachikawa Hachiōji Takao]]
  }

  fig, ax = Rbplot.subplots(figsize: [6.2, 4.6], theme: :signage)
  services.each do |name, (color, speed, every, stops)|
    (0...180).step(every).each_with_index do |start, n|
      route = n.even? ? stops : stops.reverse              # alternate directions
      t = Time.utc(2025, 4, 1, 6) + (start + (name == "Rapid" ? 0 : 3)) * 60
      times, dist = [], []
      route.each_cons(2) do |a, b|
        times << t << (t += (km[a] - km[b]).abs / speed * 60)
        dist << km[a] << km[b]
        t += 40                                             # dwell at the platform
      end
      ax.plot(times, dist, color: color, linewidth: 1.4)
    end
  end
  ax.set_yticks(km.values, km.keys)
  ax.invert_yaxis
  ax.set_xlim(Time.utc(2025, 4, 1, 6), Time.utc(2025, 4, 1, 9))
  fig
RUBY
hero_svg = run_snippet(hero_code).to_svg

# ---------------------------------------------------------------------------
# Home: one figure, every format (measured on the machine that built this page)
# ---------------------------------------------------------------------------

quick_code = <<~RUBY
  fig, ax = Rbplot.subplots(figsize: [6, 3.8])
  ax.title = "Weekly signups"
  ax.bar(%w[Mon Tue Wed Thu Fri], [120, 165, 218, 190, 284], show_values: true)
  fig.save("signups.svg")   # or .png, .pdf, .html, .txt
RUBY
quick_fig = run_snippet(quick_code.sub(/^fig\.save.*$/, "fig"))
formats = [
  ["SVG", "fig.to_svg", -> { quick_fig.to_svg }, "#00a0d8"],
  ["PNG at 2x", "fig.to_png(scale: 2)", -> { quick_fig.to_png(scale: 2) }, "#ef6c24"],
  ["PDF", "fig.to_pdf", -> { quick_fig.to_pdf }, "#e23b35"],
  ["PDF/A-2b, tagged", "fig.to_pdf(pdfa: true)", -> { quick_fig.to_pdf(pdfa: true) }, "#e23b35"],
  ["Interactive HTML", "fig.to_interactive_html", -> { quick_fig.to_interactive_html }, "#5fae3c"],
  ["WebGL", "fig.to_webgl_html", -> { quick_fig.to_webgl_html }, "#5fae3c"],
  ["Terminal", "fig.to_terminal", -> { quick_fig.to_terminal(color: false) }, "#f2c200"],
  ["Chart Spec JSON", "fig.to_spec", -> { JSON.generate(quick_fig.to_spec) }, "#a8b8cf"]
]
format_rows = formats.map do |label, call, make, color|
  out = nil
  t = Benchmark.realtime { out = make.call }
  %(<tr><td><span class="dot" style="background:#{color}"></span>#{h(label)}</td><td><code>#{h(call)}</code></td>) +
    %(<td class="num">#{human_bytes(out.bytesize)}</td><td class="num">#{ms(t)}</td></tr>)
end.join
terminal = quick_fig.to_terminal(color: false, cols: 60)
ruby_desc = "Ruby #{RUBY_VERSION}#{defined?(RubyVM::YJIT) && RubyVM::YJIT.enabled? ? ' with YJIT' : ''}"

# ---------------------------------------------------------------------------
# Home: Rails
# ---------------------------------------------------------------------------

dau_code = <<~RUBY
  r = Random.new(11)
  days = (0...365).map { |d| Date.new(2025, 1, 1) + d }
  active = days.each_with_index.map do |day, i|
    base = 4_200 + i * 9.5 + 600 * Math.sin(i / 58.0)
    (day.saturday? || day.sunday? ? base * 0.78 : base) + r.rand(-160..160)
  end
  fig, ax = Rbplot.subplots(figsize: [7.2, 4.2])
  ax.title = "Daily active users"
  ax.scatter(days, active, s: 1.6, alpha: 0.35, label: "Day", tooltips: false)
  ax.plot(days.drop(6), active.each_cons(7).map { |w| w.sum / 7.0 }, label: "7-day average", linewidth: 2.2)
  ax.yformatter = :grouped
  fig
RUBY
dau_fig = run_snippet(dau_code)
dau_alt = dau_fig.describe.alt_text


# ---------------------------------------------------------------------------
# Home: scripts and number formats
# ---------------------------------------------------------------------------

scripts_code = <<~RUBY
  fig, axes = Rbplot.subplots(2, 2, width: 960, height: 620)
  tokyo, cairo, delhi, bangkok = axes.flatten
  tokyo.bar(%w[東京 大阪 名古屋 福岡], [1400, 880, 230, 160]);   tokyo.title = "都市別の売上（百万円）"
  cairo.bar(["القاهرة", "الرياض", "دبي", "الدار البيضاء"], [120, 95, 140, 80]); cairo.title = "المبيعات حسب المدينة"
  delhi.bar(%w[उत्तर दक्षिण पूर्व पश्चिम], [120, 95, 140, 80]);    delhi.title = "क्षेत्रवार बिक्री"
  bangkok.bar(%w[กรุงเทพ เชียงใหม่ ภูเก็ต ขอนแก่น], [310, 140, 120, 60]); bangkok.title = "ยอดขายตามเมือง"
  fig.to_png(scale: 2)   # shaped with HarfBuzz; fig.to_pdf(pdfa: true) embeds the fonts
RUBY
Rbplot::Style.use(:site_light)
scripts_png = run_snippet(scripts_code.sub(/^  fig\.to_png.*$|^fig\.to_png.*$/, "fig")).to_png(scale: 2)
Rbplot::Style.use(:adaptive)
locale_rows = [["en", "US dollar", :usd], ["de", "Euro", :eur], ["fr", "Euro", :eur], ["ja", "Yen", :jpy],
               ["pt", "Real", :brl], ["in", "Rupee (lakh, crore)", :inr]].map do |loc, cur, style|
  plain = Rbplot::NumberFormat.plain(1_234_567.89, group: true, locale: loc, max_decimals: 2)
  money = Rbplot::Ticker.format_number(12_345_678, style: style) rescue "–"
  %(<tr><td><code>#{loc}</code></td><td class="num">#{h(plain)}</td><td>#{h(cur)}</td><td class="num">#{h(money)}</td></tr>)
end.join

# ---------------------------------------------------------------------------
# Home: agents and honesty
# ---------------------------------------------------------------------------

agent_fig, agent_ax = Rbplot.subplots(figsize: [5.6, 3.6])
agent_ax.title = "Orders by channel"
agent_ax.bar(%w[Web App Partner], [420, 310, 140], show_values: true)
spec_json = JSON.pretty_generate(JSON.parse(agent_fig.to_spec.to_json))
                .gsub(/\[\s*((?:"[^"\n]*"|-?[\d.]+)(?:,\s*(?:"[^"\n]*"|-?[\d.]+))*)\s*\]/m) { "[#{Regexp.last_match(1).gsub(/\s*\n\s*/, ' ')}]" }
patched = Rbplot.patch(agent_fig, [{ "op" => "replace", "path" => "/title", "value" => "Orders by channel, Q4" },
                                   { "op" => "add", "path" => "/series/0/color", "value" => "#d4561c" }])

honest_code = <<~RUBY
  fig, ax = Rbplot.subplots(figsize: [5.6, 3.6])
  ax.title = "Uptime by region (%)"
  ax.bar(%w[EU US APAC], [99.2, 99.6, 98.9])
  ax.set_ylim(98.5, 99.8)    # crops the axis
  fig.critique.issues        # what rbplot reports
RUBY
bad_fig = run_snippet(honest_code.sub(/^fig\.critique.*$/, "fig"))
issues = bad_fig.critique.issues
bad_svg = bad_fig.to_svg
fixed_fig = Rbplot.from_spec(bad_fig.to_spec)
changes = fixed_fig.polish!
issues_html = issues.first(5).map { |i| %(<li><span class="sev #{i.severity}">#{i.severity}</span><span>#{h(i.message)}</span></li>) }.join

# ---------------------------------------------------------------------------
# Home: every point on the GPU
# ---------------------------------------------------------------------------

latency_fig = lambda do |n, figsize|
  r = Random.new(11)
  t0 = Time.utc(2026, 3, 2)
  ts = Array.new(n) { t0 + r.rand * 86_400 }.sort
  vals = ts.map do |t|
    hr = (t - t0) / 3600.0
    base = 38 + 22 * Math.exp(-((hr - 13)**2) / 8.0) + 30 * Math.exp(-((hr - 20)**2) / 3.0)
    v = base * Math.exp(0.35 * Math.sqrt(-2 * Math.log(1 - r.rand)) * Math.cos(2 * Math::PI * r.rand))
    v *= 6 + r.rand * 20 if r.rand < 0.004
    v
  end
  fig, ax = Rbplot.subplots(figsize: figsize)
  ax.title = "#{n.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} requests in a day"
  ax.subtitle = "Response time (ms), log scale"
  ax.scatter(ts, vals, alpha: n > 100_000 ? 0.12 : 0.22, size: 1.6, label: "request")
  ax.set_yscale(:log)
  ax.legend(false)
  fig
end
webgl_preview = latency_fig.call(50_000, [11.6, 4.4])
webgl_demo = latency_fig.call(400_000, [12, 6.2]).to_webgl_html

# ---------------------------------------------------------------------------
# Cookbook: thumbnails (static, site palette) and a page per recipe (adaptive)
# ---------------------------------------------------------------------------

LINE_COLORS = %w[#e23b35 #ef6c24 #f2c200 #5fae3c #00a0d8 #7a5fc8 #9c5e31 #0e2240].freeze
slug_of = ->(cat) { cat.downcase.gsub(/[^a-z0-9]+/, "-").delete_suffix("-") }
cat_color = Cookbook::CATEGORIES.each_with_index.to_h { |c, i| [c, LINE_COLORS[i % LINE_COLORS.length]] }
FileUtils.rm_rf(File.join(DOCS, "cookbook"))
FileUtils.mkdir_p(File.join(DOCS, "cookbook/thumbs"))
recipe_svgs = {}
thumb_ext = Hash.new("svg")
Cookbook::RECIPES.each do |r|
  Rbplot::Style.use(:site_light)
  thumb_fig = r.figure
  thumb_svg = thumb_fig.to_svg
  if thumb_svg.bytesize > 120_000 # dense images and fields are smaller as pictures
    File.binwrite(File.join(DOCS, "cookbook/thumbs/#{r.slug}.png"), thumb_fig.to_png(scale: 1))
    thumb_ext[r.slug] = "png"
  else
    File.write(File.join(DOCS, "cookbook/thumbs/#{r.slug}.svg"), thumb_svg)
  end
  Rbplot::Style.use(:adaptive)
  fig = r.figure
  recipe_svgs[r.slug] = [fig.to_svg, JSON.pretty_generate(shorten_arrays(fig.to_spec))]
end
Rbplot::Style.use(:adaptive)

pages = {}
by_cat = Cookbook::RECIPES.group_by(&:category)
cook_rail = lambda do |current_slug, depth_prefix|
  Cookbook::CATEGORIES.map do |cat|
    rail_group(cat, by_cat[cat].map { |r| ["#{depth_prefix}#{r.slug}.html", r.title] }, current: current_slug && "#{depth_prefix}#{current_slug}.html")
  end.join
end
Cookbook::RECIPES.each_with_index do |r, i|
  prev_r = i.positive? ? Cookbook::RECIPES[i - 1] : nil
  next_r = Cookbook::RECIPES[i + 1]
  svg, spec = recipe_svgs[r.slug]
  lines = r.code.rstrip.lines
  rails = if lines.last.strip == "fig"
            helper = "module ChartsHelper\n  def #{r.slug.tr('-', '_')}_chart\n" +
                     lines[0...-1].map { |l| "    #{l}" }.join + "    fig.to_html.html_safe\n  end\nend"
            %(<details class="spec"><summary>Copy as a Rails view</summary>#{code_block(helper, 'ruby', label: 'app/helpers/charts_helper.rb')}#{code_block("<%= #{r.slug.tr('-', '_')}_chart %>", 'erb', label: 'In any view')}</details>)
          else
            ""
          end
  body = <<~HTML
    <h1>#{h(r.title)}</h1>
    <p class="lede">#{h(r.summary)}</p>
    <figure class="chart" data-recipe-out>#{svg}</figure>
    <div class="recipe-run"><button class="btn" type="button" data-recipe-edit>Edit and run in your browser</button> <span class="status" data-recipe-status role="status"></span></div>
    <textarea class="recipe-editor" data-recipe-code spellcheck="false" aria-label="Ruby code for this chart" hidden>#{h(r.code)}</textarea>
    #{code_block(r.code)}
    #{rails}
    <details class="spec"><summary>The same chart as Chart Spec JSON (long data lists shortened)</summary>#{code_block(spec, 'json')}</details>
  HTML
  pages["cookbook/#{r.slug}.html"] = page(
    title: "#{r.title} · rbplot cookbook", description: "#{r.summary} The Ruby code and the Chart Spec JSON for it.",
    path: "cookbook/#{r.slug}.html", active: :cookbook, depth: 1,
    body: document(rail: cook_rail.call(r.slug, ""), body: body,
                   prev_link: prev_r && ["#{prev_r.slug}.html", prev_r.title], next_link: next_r && ["#{next_r.slug}.html", next_r.title]),
    extra_head: %(<script src="../assets/runner.js" defer></script>)
  )
end
cook_index = Cookbook::CATEGORIES.map do |cat|
  cards = by_cat[cat].map do |r|
    %(<a href="#{r.slug}.html"><img src="thumbs/#{r.slug}.#{thumb_ext[r.slug]}" alt="#{h(r.title)}: #{h(r.summary)}" loading="lazy" width="300" height="200"><span>#{h(r.title)}</span></a>)
  end.join
  %(<section id="#{slug_of.call(cat)}" style="--c:#{cat_color[cat]}"><div class="line-head"><h2>#{h(cat)}</h2><span>#{by_cat[cat].length} recipes</span></div><div class="recipe-grid">#{cards}</div></section>)
end.join
pages["cookbook/index.html"] = page(
  title: "Cookbook: #{Cookbook::RECIPES.length} recipes · rbplot",
  description: "#{Cookbook::RECIPES.length} short rbplot recipes, each with the Ruby that draws it and the same chart as Chart Spec JSON.",
  path: "cookbook/index.html", active: :cookbook, depth: 1,
  body: <<~HTML
    <div class="wrap">
      <header class="page-head"><h1>Cookbook</h1><p>#{Cookbook::RECIPES.length} recipes on #{Cookbook::CATEGORIES.length} lines. Each page shows the chart, the Ruby that drew it, and the same chart as Chart Spec JSON. Every recipe is rendered and round-tripped through JSON in the test suite.</p></header>
      <div class="lines">#{cook_index}</div>
    </div>
  HTML
)
thumb_picks = %w[direct-labels survival cartogram sankey waterfall forecast ridgeline dot-density heatmap fan-chart treemap surface]
thumbs_html = thumb_picks.map do |slug|
  r = Cookbook::RECIPES.find { |x| x.slug == slug }
  %(<a href="cookbook/#{slug}.html"><img src="cookbook/thumbs/#{slug}.#{thumb_ext[slug]}" alt="#{h(r.title)}" loading="lazy" width="300" height="200"><span>#{h(r.title)}</span></a>)
end.join

# ---------------------------------------------------------------------------
# Home page
# ---------------------------------------------------------------------------

key = [["#ef6c24", "Rapid"], ["#00a0d8", "Special Rapid"], ["#e23b35", "Limited Express"]]
      .map { |c, l| %(<span><span class="dot" style="background:#{c}"></span>#{l}</span>) }.join(" ")

home = <<~HTML
  <section class="field">
    <div class="wrap">
      <div>
        <h1>Charts in Ruby,<span>drawn by Ruby.</span></h1>
        <p class="lede">A plotting library with no runtime dependencies. One figure becomes SVG, PNG, PDF/A, a terminal sketch or a WebGL chart of a million points, in Rails views, emails, reports and notebooks.</p>
        <div class="actions">
          #{install_box}
          #{go('playground.html', 'Try it in your browser')}
        </div>
      </div>
      <figure class="diagram">
        #{hero_svg}
        <figcaption><span>#{key}</span><span>An illustrative weekday morning on the Ch&#363;&#333; Line, Tokyo to Takao. Time runs across, distance down.</span></figcaption>
      </figure>
    </div>
  </section>

  <section class="drawn" aria-labelledby="drawn-h">
    <div class="wrap">
      <div>
        <h2 id="drawn-h">These lines drew the diagram.</h2>
        <p>A train diagram is a line chart: time across, distance down, one line per train. The colours come from a design-token theme, the way your app's would.</p>
        <p style="margin-top:18px">#{go('cookbook/index.html', 'A hundred more recipes')}</p>
      </div>
      #{code_block(hero_code)}
    </div>
  </section>

  <section class="stop" id="formats">
    <div class="wrap">
      <div class="head"><h2>One figure, every format.</h2><p class="say">The same chart, written every way rbplot writes. Sizes and times were measured when this page was built (#{h(ruby_desc)}, one core, pure Ruby).</p></div>
      <div class="two wide-left">
        <div class="timetable"><table><thead><tr><th>Format</th><th>Call</th><th class="num">Size</th><th class="num">Time</th></tr></thead><tbody>#{format_rows}</tbody></table></div>
        <div>
          <figure class="chart">#{quick_fig.to_svg}</figure>
          <pre class="terminal gap-top" style="margin-top:16px" aria-label="The same chart drawn in a terminal with Braille dots">#{h(terminal)}</pre>
        </div>
      </div>
      #{code_block(quick_code)}
    </div>
  </section>

  <section class="stop" id="rails" style="--stop-line:var(--green)">
    <div class="wrap">
      <div class="head"><h2>Made for Rails.</h2><p class="say">Server-rendered charts with no JavaScript build: in the view, in the inbox, in the PDF, and live.</p></div>
      <div class="two wide-right">
        <ol class="stops">
          <li><h3>Swap Chartkick, keep your views</h3><p><code>line_chart</code>, <code>column_chart</code>, <code>pie_chart</code> and the rest take Chartkick's data and options and draw on the server, with no JavaScript. #{go('guides/from-chartkick.html', 'Migration guide')}</p>#{code_block(%(<%= line_chart User.group_by_day(:created_at).count,
               prefix: "$", thousands: "," %>), 'erb')}</li>
          <li><h3>A helper in the view</h3><p>Hashes from ActiveRecord or groupdate go straight in; grammar charts on a relation run their GROUP BY in the database.</p>#{code_block(%(<%= rbplot_line_chart(\n      Order.group_by_day(:created_at).sum(:total),\n      title: "Revenue per day", yformatter: :currency) %>), 'erb')}</li>
          <li><h3>Live over Turbo Streams</h3><p>New points append to the WebGL buffers in place; no page reload.</p>#{code_block(%(<%= rbplot_live_chart(stream: :queue_depth) do |fig, ax|\n      ax.plot(@times, @depths)\n    end %>\n<%# and from a job: %>\n<% Rbplot::Live.broadcast(:queue_depth,\n                         x: Time.now, y: queue.size) %>), 'erb')}</li>
          <li><h3>Emails that respect dark mode</h3><p>Inline retina PNGs with a dark variant for the clients that support it.</p>#{code_block(%(attach_rbplot(fig, name: "signups", dark: true)))}</li>
          <li><h3>Reports, archived</h3><p>Multi-page PDFs with headings, tables and vector charts, as PDF/A-2b and PDF/UA-1 when they have to last.</p>#{code_block(%(Rbplot.report(title: "Q4 review", pdfa: true) do |r|\n  r.text("Revenue grew 18% quarter on quarter.")\n  r.figure(fig)\nend.save("q4.pdf")))}</li>
          <li><h3>Inside the admin you already run</h3><p>A component for ActiveAdmin, a field for Avo and Administrate, charts for Blazer's saved queries, and a dashboard generator.</p></li>
        </ol>
        <div>
          <figure><img src="assets/dau.png" width="720" height="420" loading="lazy" alt="#{h(dau_alt)}" style="display:block;width:100%;height:auto;border:1px solid var(--rule);border-radius:14px;background:#fff"></figure>
          <figcaption>The same chart as an interactive widget: drag to zoom and the axis re-ticks, press <kbd>T</kbd> for the data table, <kbd>S</kbd> to hear it. #{go('demos/interactive.html', 'Try it')} #{go('demos/dashboard.html', 'A cross-filtering dashboard')}</figcaption>
        </div>
      </div>
    </div>
  </section>

  <section class="stop" id="styles">
    <div class="wrap">
      <div class="head"><h2>Two dozen design languages.</h2><p class="say">Brutalist, punk, boho, Swiss, risograph, synthwave, wabi-sabi and more: styles that set type, surface, outlines, shadows, hatching and texture, not just colours. Each keeps text accessible and colours distinguishable.</p></div>
      <div class="style-strip">#{%i[brutalist punk boho swiss risograph synthwave].map { |n| %(<a href="styles/index.html"><img src="styles/#{n}.svg" alt="The coffee dashboard in the #{n.to_s.tr('_', ' ')} style" loading="lazy" width="320" height="207"><span>#{n.to_s.tr('_', ' ').capitalize}</span></a>) }.join}</div>
      <p style="margin-top:20px">#{go('styles/index.html', 'See all the styles')}</p>
    </div>
  </section>

  <section class="stop" id="scripts">
    <div class="wrap">
      <div class="head"><h2>Every script. Every notation.</h2><p class="say">Japanese, Arabic (right to left), Devanagari and Thai, shaped with HarfBuzz in PNG and PDF, with the fonts embedded. Complex scripts need the system HarfBuzz library; Latin, Greek, Cyrillic and CJK text works without it. Numbers follow the reader's locale.</p></div>
      <div class="two wide-left">
        <figure><img src="assets/scripts.png" width="960" height="620" loading="lazy" alt="Four bar charts: Japanese city sales, Arabic city sales, Hindi regional sales and Thai city sales, each titled in its own script." style="display:block;width:100%;height:auto;border:1px solid var(--rule);border-radius:14px;background:#fff">#{code_block(scripts_code)}</figure>
        <div class="timetable compact"><table><thead><tr><th>Locale</th><th class="num">1234567.89</th><th>Currency</th><th class="num">12345678</th></tr></thead><tbody>#{locale_rows}</tbody></table></div>
      </div>
    </div>
  </section>

  <section class="stop" id="agents">
    <div class="wrap">
      <div class="head"><h2>Made for agents, too.</h2><p class="say">Every figure is also a small JSON document with a published schema. Models write it, check it without looking at pixels, and change it with a patch instead of starting over. A built-in MCP server renders, critiques and refines.</p></div>
      <div class="two">
        <div>#{code_block(spec_json.lines.first(22).join + (spec_json.lines.length > 22 ? "  …\n" : ''), 'json', label: 'Chart Spec')}</div>
        <div>
          <figure class="chart">#{agent_fig.to_svg}</figure>
          #{code_block(%(Rbplot.patch(fig, [\n  { "op" => "replace", "path" => "/title", "value" => "Orders by channel, Q4" },\n  { "op" => "add", "path" => "/series/0/color", "value" => "#d4561c" }\n])))}
          <figure class="chart">#{patched.to_svg}</figure>
        </div>
      </div>
    </div>
  </section>

  <section class="stop" id="honest">
    <div class="wrap">
      <div class="head"><h2>Honest by default.</h2><p class="say"><code>fig.lint</code> reads the chart, or a Vega-Lite spec from another tool, and flags what misleads: cropped baselines, hidden missing values, mixed units, personal data in labels, poor contrast. <code>fig.verify</code> checks that every value was drawn and every bar is to scale. #{go('features/honest.html', 'How it works')}</p></div>
      <div class="two">
        <figure><div class="chart">#{bad_svg}</div><figcaption>Before: a cropped axis makes a 0.7-point gap look like a chasm.</figcaption>#{code_block(honest_code)}</figure>
        <div>
          <ul class="critique">#{issues_html}</ul>
          <figure class="gap-top" style="margin-top:24px"><div class="chart">#{fixed_fig.to_svg}</div><figcaption>After <code>fig.polish!</code>: #{h(changes.map { |c| c.sub(/\AAxes #\d+: /, '') }.join('; '))}.</figcaption></figure>
        </div>
      </div>
    </div>
  </section>

  <section class="stop" id="fast">
    <div class="wrap">
      <div class="head"><h2>A million points in under a second.</h2><p class="say">In pure Ruby. Large scatters become density images and long lines keep their extremes at pixel resolution, so output stays small; the optional <code>rbplot-native</code> gem is about five times faster again. In the browser, <code>fig.to_webgl_html</code> keeps every point on the GPU.</p></div>
      <figure><img src="assets/webgl-preview.png" width="1160" height="440" loading="lazy" alt="50,000 request latencies over a day on a log scale, drawn as a density of points." style="display:block;width:100%;height:auto;border:1px solid var(--rule);border-radius:14px;background:#fff"><figcaption>#{go('demos/webgl.html', 'Pan and zoom 400,000 points')} #{go('features/speed.html', 'Benchmarks')}</figcaption></figure>
    </div>
  </section>

  <section class="stop" id="forms">
    <div class="wrap">
      <div class="head"><h2>Charts that didn't exist.</h2><p class="say">Revision charts for numbers that get restated, rank probabilities for league tables, evidence bars that show how sure an estimate is, driver bridges that explain why revenue moved, agent traces, and charts that sit inside a sentence.</p></div>
      <p class="sentence-demo">#{Rbplot.sentence("Revenue rose {spark:12,14,13,18,21} to €4.2 million, {bar:42/50} of target, {delta:+12%} on last month.")}</p>
      <p>#{go('features/chart-forms.html', 'See the new chart forms')}</p>
    </div>
  </section>

  <section class="stop" id="cookbook">
    <div class="wrap">
      <div class="head"><h2>A hundred recipes.</h2><p class="say">Lines, bars, distributions, models, maps, flows and 3D, each with its Ruby and its JSON, and each rendered and round-tripped in the test suite.</p></div>
      <div class="thumbs">#{thumbs_html}</div>
      <p style="margin-top:24px">#{go('cookbook/index.html', 'Open the cookbook')}</p>
    </div>
  </section>

  <section class="close">
    <div class="wrap">
      <h2>Draw your first chart in four lines.</h2>
      <div class="row">#{install_box} #{go('guides/rails-dashboards.html', 'Read the guides')} #{go('reference.html', 'API reference')} #{go(REPO, 'Source on GitHub')}</div>
    </div>
  </section>
HTML

pages["index.html"] = page(
  title: "rbplot: charts in Ruby, drawn by Ruby",
  description: "A plotting library for Ruby and Rails with no runtime dependencies: SVG, PNG, PDF/A, interactive HTML, WebGL and terminal charts, two dozen design styles, a chart linter, and a JSON chart format for AI agents.",
  body: home, active: :home
)

# ---------------------------------------------------------------------------
# Reference (generated from the code)
# ---------------------------------------------------------------------------

dsl_files = %w[lib/rbplot/artist/axes/plotting_dsl.rb lib/rbplot/artist/axes/model_plots.rb
               gems/rbplot-maps/lib/rbplot/artist/axes/map_plots.rb].map { |f| File.read(File.join(ROOT, f)) }.join("\n")
doc_for = lambda do |name|
  lines = dsl_files.lines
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

REF_CATEGORIES = {
  "Lines and areas" => %i[plot step fill fill_between area stem],
  "Bars" => %i[bar barh grouped_bar stacked_bar stacked_bar_z broken_barh waterfall funnel bullet],
  "Points and relationships" => %i[scatter regplot smooth residplot hexbin datashade],
  "Distributions" => %i[hist kde rug ecdf boxplot violinplot ridgeline qqplot],
  "Matrices and fields" => %i[heatmap imshow contour contourf quiver streamplot confusion_matrix cohort_heatmap calendar_heatmap],
  "Parts of a whole and flows" => %i[pie treemap sankey],
  "Maps and networks" => %i[choropleth geo_scatter geo_hexbin dot_density cartogram tiles network],
  "Models and forecasts" => %i[coefplot forestplot kaplan_meier bland_altman forecast anomalies fan_chart roc_curve pr_curve],
  "Finance" => %i[candlestick errorbar],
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

ref_rail = +""
ref_body = +"<h1>API reference</h1><p class=\"lede\">Generated from rbplot #{Rbplot::VERSION}'s source. Each plotting method with its parameters and its Chart Spec <code>type</code>; spec series use the same parameter names. Typed signatures are in <a href=\"#{REPO}/blob/main/sig/rbplot.rbs\"><code>sig/rbplot.rbs</code></a>.</p>"
REF_CATEGORIES.each do |cat, names|
  anchor = cat.downcase.gsub(/[^a-z0-9]+/, "-")
  links = []
  ref_body << %(<h2 id="#{anchor}">#{h(cat)}</h2>)
  names.each do |name|
    sig = signature.call(name) or next
    type = Rbplot::Agent::Calls::TYPES[name]
    desc = doc_for.call(name)
    links << ["#ax-#{name}", name.to_s]
    ref_body << %(<div class="ref-entry" id="ax-#{name}"><h3>#{name}</h3><div class="sig">#{sig}</div>) +
                (desc.empty? ? "" : "<p>#{inline(desc)}</p>") +
                (type ? %(<div class="meta">Chart Spec type: <code>#{type}</code></div>) : "") + "</div>"
  end
  ref_rail << rail_group(cat, links)
end
module_funcs = Rbplot.singleton_methods(false).sort.map do |m|
  params = Rbplot.method(m).parameters.filter_map do |k, n|
    { req: n.to_s, opt: "#{n} = …", key: "#{n}:", keyreq: "#{n}:", rest: "*#{n}", keyrest: "**opts" }[k]
  end
  %(<tr><td><code>Rbplot.#{m}</code></td><td style="font:13px/1.5 var(--mono)">(#{h(params.join(', '))})</td></tr>)
end.join
ref_rail << rail_group("Module", [["#module", "Rbplot.*"], ["#figure", "Figure"]])
ref_body << %(<h2 id="module">Module functions</h2><div class="table"><table><tbody>#{module_funcs}</tbody></table></div>)
fig_methods = (Rbplot::Figure.public_instance_methods(false) + Rbplot::Notebook::FigureDisplay.public_instance_methods(false))
              .uniq.sort.reject { |m| m.to_s.end_with?("=") }
ref_body << %(<h2 id="figure">Figure</h2><p>#{fig_methods.map { |m| "<code>#{m}</code>" }.join(' ')}</p>)
pages["reference.html"] = page(
  title: "API reference · rbplot", description: "Every rbplot plotting method with its parameters and Chart Spec type, generated from the source.",
  path: "reference.html", active: :reference, body: document(rail: ref_rail, body: ref_body)
)

# ---------------------------------------------------------------------------
# Guides (Markdown in docs/guides)
# ---------------------------------------------------------------------------

GUIDE_ORDER = %w[rails-dashboards from-chartkick rails-emails pdf-reports admin-panels maps-and-networks big-data big-data-sources].freeze
guides = Dir[File.join(DOCS, "guides/*.md")].map do |path|
  md = File.read(path, encoding: "UTF-8")
  [File.basename(path, ".md"), md[/^#\s+(.+)$/, 1], md]
end.sort_by { |slug, _, _| GUIDE_ORDER.index(slug) || 99 }
guides.each_with_index do |(slug, title, md), i|
  rail = rail_group("Guides", guides.map { |s, t, _| ["#{s}.html", t] }, current: "#{slug}.html") +
         rail_group("More", [["../cookbook/index.html", "Cookbook"], ["../reference.html", "API reference"],
                             ["../playground.html", "Playground"], ["#{REPO}/blob/main/STABILITY.md", "Stability policy"]])
  prev_g = i.positive? ? guides[i - 1] : nil
  next_g = guides[i + 1]
  pages["guides/#{slug}.html"] = page(
    title: "#{title} · rbplot", description: md.lines.find { |l| l.strip.length > 40 && !l.start_with?("#") }.to_s.strip[0, 155],
    path: "guides/#{slug}.html", active: :guides, depth: 1,
    body: document(rail: rail, body: markdown(md), prev_link: prev_g && ["#{prev_g[0]}.html", prev_g[1]],
                   next_link: next_g && ["#{next_g[0]}.html", next_g[1]])
  )
end

# ---------------------------------------------------------------------------
# Playground (rbplot in ruby.wasm, in the browser)
# ---------------------------------------------------------------------------

presets = { "Bar chart" => quick_code.sub(/^fig\.save.*$/, "fig") }
%w[direct-labels india-states network survival ridgeline waterfall].each do |slug|
  r = Cookbook::RECIPES.find { |x| x.slug == slug }
  presets[r.title] = r.code
end
preset_options = presets.keys.map { |k| %(<option>#{h(k)}</option>) }.join
playground = <<~HTML
  <div class="wrap">
    <header class="page-head"><h1>Playground</h1><p>Real rbplot, running in your browser on <a href="https://github.com/ruby/ruby.wasm">ruby.wasm</a>. Edit the code and press Run. The first run downloads Ruby (about 8&nbsp;MB, cached afterwards); nothing is sent to a server.</p></header>
    <div class="pg">
      <div>
        <div class="bar">
          <label for="preset" class="muted">Example</label>
          <select id="preset">#{preset_options}</select>
          <button class="btn" id="run" type="button">Run</button>
          <span class="muted" style="font-size:14px">or <kbd>Ctrl</kbd> + <kbd>Enter</kbd></span>
        </div>
        <textarea id="code" spellcheck="false" aria-label="Ruby code"></textarea>
        <p class="status" id="status" role="status">Ruby is not loaded yet.</p>
      </div>
      <div class="out chart" id="out" aria-live="polite"><span class="muted">The chart appears here.</span></div>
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
      loading.catch(function(e){ loading = null; say("Could not start Ruby: " + e.message + ". Check your connection and press Run again.", true); });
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
  <div class="wrap" style="padding-bottom:72px">
    <header class="page-head"><h1>400,000 points, all of them.</h1><p>Drawn by <code>fig.to_webgl_html</code>. Scroll to zoom (Shift for time only, Alt for latency only), drag to pan, Shift-drag to zoom to a box, double-click to reset. Hover a point to read it.</p></header>
    <figure><div class="chart">#{webgl_demo}</div><figcaption>The page carries the data as Float32, about 8 bytes a point. Axes, labels and gridlines are SVG and re-tick at every zoom level; browsers without WebGL2 draw the same picture with Canvas 2D. More in the <a href="../guides/big-data.html">big data guide</a>.</figcaption></figure>
    #{code_block(%(fig, ax = Rbplot.subplots(figsize: [12, 6.2])\nax.scatter(timestamps, latency_ms, alpha: 0.12, size: 1.6)\nax.set_yscale(:log)\nFile.write("latency.html", fig.to_webgl_html)))}
  </div>
HTML
pages["demos/webgl.html"] = page(
  title: "400,000 points with WebGL · rbplot", description: "rbplot's WebGL widget: pan and zoom through 400,000 points with live axes.",
  path: "demos/webgl.html", depth: 1, body: demo_body
)

# ---------------------------------------------------------------------------
# Write everything
# ---------------------------------------------------------------------------

%w[assets assets/fonts guides demos schemas].each { |d| FileUtils.mkdir_p(File.join(DOCS, d)) }
Showcase.build(pages, DOCS)

# Search index: pages, recipes, guides, plotting methods and styles.
search = []
search << { t: "Home", u: "index.html", k: "page", s: "Charts in Ruby, drawn by Ruby" }
Cookbook::RECIPES.each { |r| search << { t: r.title, u: "cookbook/#{r.slug}.html", k: "recipe", s: "#{r.category}: #{r.summary}" } }
guides.each { |slug, title, md| search << { t: title, u: "guides/#{slug}.html", k: "guide", s: md.lines.find { |l| l.strip.length > 40 && !l.start_with?("#") }.to_s.strip[0, 140] } }
REF_CATEGORIES.each { |cat, names| names.each { |n| search << { t: "ax.#{n}", u: "reference.html#ax-#{n}", k: "method", s: "#{cat}. #{doc_for.call(n)[0, 120]}" } } }
Rbplot::Theme.design_styles.each { |n| search << { t: "theme: :#{n}", u: "styles/index.html", k: "style", s: Showcase::STYLE_NOTES[n].to_s } }
Showcase::FEATURES.each { |f, t| search << { t: t, u: "features/#{f}", k: "page", s: "Features" } }
search << { t: "Playground", u: "playground.html", k: "page", s: "Run rbplot in your browser" }
search << { t: "API reference", u: "reference.html", k: "page", s: "Every plotting method" }
File.write(File.join(DOCS, "search.json"), JSON.generate(search))
File.write(File.join(DOCS, "assets/runner.js"), File.read(File.join(__dir__, "site/runner.js")).sub("__VERSION__", Rbplot::VERSION))
File.write(File.join(DOCS, "assets/site.css"), Site::CSS)
File.write(File.join(DOCS, "assets/site.js"), Site::JS)
Dir[File.join(__dir__, "site/fonts/*")].each { |f| FileUtils.cp(f, File.join(DOCS, "assets/fonts", File.basename(f))) }
File.binwrite(File.join(DOCS, "assets/scripts.png"), scripts_png)
Rbplot::Style.use(:site_light)
File.binwrite(File.join(DOCS, "assets/dau.png"), run_snippet(dau_code).to_png(scale: 2))
Rbplot::Style.use(:adaptive)
File.binwrite(File.join(DOCS, "assets/webgl-preview.png"), webgl_preview.to_png)
FileUtils.rm_f(File.join(DOCS, "assets/hindi.png"))
pages.each do |path, html|
  FileUtils.mkdir_p(File.dirname(File.join(DOCS, path)))
  File.write(File.join(DOCS, path), html)
end
system(RbConfig.ruby, File.join(ROOT, "script/build_wasm_bundle.rb"), File.join(DOCS, "playground/rbplot.rb"), out: File::NULL) or abort("wasm bundle failed")

# Social card: the hero diagram, rendered by rbplot.
og = run_snippet(hero_code)
og.suptitle("rbplot: charts in Ruby, drawn by Ruby")
File.binwrite(File.join(DOCS, "og-image.png"), og.to_png(scale: 1))

File.write(File.join(DOCS, "favicon.svg"), <<~SVG)
  <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32" rx="8" fill="#0e2240"/><path d="M5 22.5h6.5l5-9H27" fill="none" stroke="#e23b35" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/><circle cx="16.5" cy="13.5" r="4.4" fill="#fff" stroke="#0e2240" stroke-width="2"/></svg>
SVG

urls = ["", "reference.html", "playground.html", "demos/webgl.html", "demos/interactive.html", "demos/dashboard.html",
        "cookbook/index.html", "styles/index.html", "features/index.html"] + Showcase::FEATURES.map { |f, _| "features/#{f}" } +
       guides.map { |slug, _, _| "guides/#{slug}.html" } + Cookbook::RECIPES.map { |r| "cookbook/#{r.slug}.html" } +
       %w[llms.txt llms-full.txt schemas/spec.v1.json]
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

total = pages.sum { |_, html| html.bytesize }
puts "Built #{pages.size} pages (#{(total / 1024.0).round} KB HTML), #{Cookbook::RECIPES.length} recipe thumbnails, assets and SEO files in docs/"
