# frozen_string_literal: true

# Scores Arena outputs on properties anyone can check in the files:
#   ruby benchmarks/arena/score.rb OUT_DIR [results_dir]
#
# Per chart: render time (median of 3, in-process, from each adapter), SVG size,
# deterministic bytes, title kept as real text (searchable, selectable, translatable),
# an accessible name and a description for screen readers, dark-mode support, and a
# responsive viewBox. Libraries that expose a spec (rbplot, Vega-Lite) are also linted
# with Rbplot::Critic. Aesthetics are judged separately (judge.rb, blind votes).
$LOAD_PATH.unshift File.expand_path("../../lib", __dir__)
Dir[File.expand_path("../../gems/*/lib", __dir__)].each { |d| $LOAD_PATH.unshift d }
require "rbplot"
require "json"
require "cgi"
require "fileutils"
require "time"

module Arena
  CHECKS = %i[deterministic title_as_text accessible_name description dark_mode responsive].freeze

  module_function

  def svg_checks(svg, title)
    root = svg[/<svg\b[^>]*>/m].to_s
    texts = svg.scan(%r{<(?:text|tspan)\b[^>]*>([^<]*)</(?:text|tspan)>}m).flatten.map { |t| CGI.unescapeHTML(t) }.join(" ")
    width = root[/\bwidth="([^"]+)"/, 1]
    {
      title_as_text: texts.gsub(/\s+/, " ").include?(title),
      accessible_name: root.match?(/aria-label(ledby)?="[^"]+"/) || svg.match?(%r{\A(?:<\?xml[^>]*>\s*)?(?:<!--.*?-->\s*)?<svg\b[^>]*>\s*<title>[^<]+</title>}m),
      description: svg.include?("<desc") || root.include?("aria-describedby"),
      dark_mode: svg.include?("prefers-color-scheme"),
      responsive: root.include?("viewBox") && (width.nil? || width.end_with?("%") || root.match?(/style="[^"]*width:\s*100%/))
    }
  end

  def lint(lib, dir, id)
    case lib
    when "rbplot"
      spec = File.join(dir, "#{id}.spec.json")
      File.exist?(spec) ? (Rbplot::Critic.analyze(File.read(spec), fix: false) rescue nil) : nil
    when "vega_lite"
      vl = File.join(dir, "#{id}.vl.json")
      File.exist?(vl) ? (Rbplot::Critic.analyze(JSON.parse(File.read(vl)), fix: false) rescue nil) : nil
    end
  end

  def run(out, results, tasks_path: File.expand_path("tasks.json", __dir__))
    tasks = JSON.parse(File.read(tasks_path, encoding: "UTF-8"))["tasks"]
    libs = Dir.children(out).select { |d| File.exist?(File.join(out, d, "meta.json")) }.sort
    rows = []
    libs.each do |lib|
      dir = File.join(out, lib)
      meta = JSON.parse(File.read(File.join(dir, "meta.json")))
      tasks.each do |t|
        path = File.join(dir, "#{t["id"]}.svg")
        next unless File.exist?(path)

        svg = File.read(path, encoding: "UTF-8")
        m = meta["tasks"][t["id"]] || {}
        report = lint(lib, dir, t["id"])
        rows << {
          library: lib, version: meta["version"], task: t["id"], render_ms: m["render_ms"], svg_bytes: svg.bytesize,
          deterministic: m["deterministic"], **svg_checks(svg, t["title"]),
          lint_errors: report&.errors&.length, lint_warnings: report&.warnings&.length
        }
      end
    end
    summary = rows.group_by { |r| r[:library] }.to_h do |lib, rs|
      ms = rs.map { |r| r[:render_ms].to_f }.sort
      bytes = rs.map { |r| r[:svg_bytes] }.sort
      [lib, {
        version: rs.first[:version], charts: rs.length,
        median_render_ms: ms[ms.length / 2], median_svg_kb: (bytes[bytes.length / 2] / 1024.0).round(1),
        max_svg_kb: (bytes.last / 1024.0).round(1),
        **CHECKS.to_h { |c| [c, "#{rs.count { |r| r[c] }}/#{rs.length}"] }
      }]
    end
    FileUtils.mkdir_p(results)
    File.write(File.join(results, "objective.json"), JSON.pretty_generate({ generated_at: Time.now.utc.iso8601, ruby: RUBY_VERSION,
                                                                            platform: RUBY_PLATFORM, summary: summary, charts: rows }))
    File.write(File.join(results, "objective.md"), markdown(summary, rows))
    summary
  end

  def markdown(summary, rows)
    cols = %w[median_render_ms median_svg_kb max_svg_kb] + CHECKS.map(&:to_s)
    out = ["# Arena: objective checks", "", "| Library | #{cols.join(" | ")} |", "|---#{"|---" * cols.length}|"]
    summary.each { |lib, s| out << "| #{lib} #{s[:version]} | #{cols.map { |c| s[c.to_sym] }.join(" | ")} |" }
    out << "" << "Render time is the median of three in-process renders to SVG on one machine; it excludes interpreter start-up."
    out << "Each library is used with its defaults, as a typical program would. Every chart's files are in the output folder."
    out << "" << "## Per chart" << "" << "| Task | Library | ms | KB | #{CHECKS.join(" | ")} | lint |"
    out << "|---|---|---|---|#{"---|" * CHECKS.length}---|"
    rows.sort_by { |r| [r[:task], r[:library]] }.each do |r|
      lint = r[:lint_errors].nil? ? "n/a" : "#{r[:lint_errors]}E #{r[:lint_warnings]}W"
      out << "| #{r[:task]} | #{r[:library]} | #{r[:render_ms]} | #{(r[:svg_bytes] / 1024.0).round(1)} | " \
             "#{CHECKS.map { |c| r[c] ? "yes" : "no" }.join(" | ")} | #{lint} |"
    end
    out.join("\n") + "\n"
  end
end

if $PROGRAM_NAME == __FILE__
  summary = Arena.run(ARGV[0] || File.expand_path("out", __dir__), ARGV[1] || File.expand_path("results", __dir__))
  summary.each { |lib, s| puts "#{lib.ljust(12)} #{s.map { |k, v| "#{k}=#{v}" }.join("  ")}" }
end
