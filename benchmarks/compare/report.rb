# frozen_string_literal: true

# Runs benchmarks/million.rb (pure Ruby and, when built, rbplot-native) and the matplotlib
# and plotly counterparts on this machine, and writes benchmarks/results/million.json and
# million.md.
#
#   ruby script/build_native.rb                      # optional: include rbplot-native
#   python3 -m venv /tmp/venv && /tmp/venv/bin/pip install matplotlib plotly
#   PYTHON=/tmp/venv/bin/python ruby benchmarks/compare/report.rb [--sizes 1000000,10000000]
require "json"
require "open3"
require "rbconfig"
require "time"
require "tmpdir"

root = File.expand_path("../..", __dir__)
python = ENV.fetch("PYTHON", "python3")
sizes = (i = ARGV.index("--sizes")) ? ARGV[i + 1] : "1000000,10000000"
tmp = Dir.mktmpdir("rbplot-million")

def run!(env, *cmd)
  out, err, status = Open3.capture3(env, *cmd)
  abort("#{cmd.join(' ')} failed:\n#{err}") unless status.success?
  [out, err]
end

native_lib = File.join(root, "native/lib")
native = Dir[File.join(native_lib, "rbplot_native", "rbplot_native.{so,bundle}")].any?
rb_json = File.join(tmp, "million_rbplot.json")
env = native ? { "RUBYLIB" => native_lib } : {}
run!(env, RbConfig.ruby, "-I#{root}/lib", File.join(root, "benchmarks/million.rb"), "--sizes", sizes, "--json", rb_json)
rbplot = JSON.parse(File.read(rb_json), symbolize_names: true).map { |r| r.merge(library: "rbplot") }

mpl = JSON.parse(run!({}, python, File.join(root, "benchmarks/compare/million_matplotlib.py"))[0], symbolize_names: true)
ply = JSON.parse(run!({}, python, File.join(root, "benchmarks/compare/million_plotly.py"))[0], symbolize_names: true)

cpu = File.exist?("/proc/cpuinfo") ? File.read("/proc/cpuinfo")[/model name\s*:\s*(.+)/, 1] : RbConfig::CONFIG["host_cpu"]
$LOAD_PATH.unshift(File.join(root, "lib"))
require "rbplot"
machine = {
  cpu: cpu&.strip, cores: (File.read("/proc/cpuinfo").scan(/^processor/).size rescue nil),
  os: RbConfig::CONFIG["host_os"], ruby: RUBY_DESCRIPTION,
  python: run!({}, python, "-c", "import sys; print(sys.version.split()[0])")[0].strip,
  rbplot: Rbplot::VERSION, rbplot_native: native, matplotlib: mpl[:matplotlib], plotly: ply[:plotly],
  numpy: run!({}, python, "-c", "import numpy; print(numpy.__version__)")[0].strip,
  timestamp: Time.now.utc.iso8601
}
all = rbplot + mpl[:results] + ply[:results]
File.write(File.join(root, "benchmarks/results/million.json"),
           "#{JSON.pretty_generate({ machine: machine, results: all })}\n")

kb = ->(b) { b >= 1_048_576 ? format("%.1f MB", b / 1_048_576.0) : format("%.0f KB", b / 1024.0) }
md = []
md << "# A million points: rbplot vs matplotlib and plotly"
md << ""
md << "#{machine[:cpu]} (#{machine[:cores]} cores), #{machine[:ruby]}, Python #{machine[:python]}, " \
      "matplotlib #{machine[:matplotlib]}, plotly #{machine[:plotly]}, numpy #{machine[:numpy]}. #{machine[:timestamp]}."
md << ""
md << "Each time runs from creating the figure to the finished output string, with the data already in memory " \
      "(rbplot: Ruby Arrays of Floats; matplotlib and plotly: NumPy arrays). Data: x = 1..n, y = sin(x / 10,000). " \
      "Regenerate with `PYTHON=... ruby benchmarks/compare/report.rb`."
md << ""
md << "## rbplot"
md << ""
md << "| points | chart | output | pure Ruby | rbplot-native | size |"
md << "|---:|---|---|---:|---:|---:|"
rbplot.group_by { |r| r.values_at(:points, :chart, :format) }.each do |(n, chart, fmt), rows|
  ruby = rows.find { |r| r[:mode] == "ruby" }
  nat = rows.find { |r| r[:mode] == "native" }
  md << "| #{n.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} | #{chart} | #{fmt} | #{format('%.2f s', ruby[:seconds])} | " \
        "#{nat ? format('%.2f s', nat[:seconds]) : '-'} | #{kb.call(ruby[:bytes])} |"
end
md << ""
md << "## matplotlib and plotly, 1,000,000 points"
md << ""
md << "| library | chart | output | time | size |"
md << "|---|---|---|---:|---:|"
(mpl[:results] + ply[:results]).each do |r|
  md << "| #{r[:library]} | #{r[:chart]} | #{r[:format]} | #{format('%.2f s', r[:seconds])} | #{kb.call(r[:bytes])} |"
end
md << ""
md << "## Reading the numbers"
md << ""
md << "- rbplot draws a scatter of more than 50,000 points as a density image (points per pixel), not one marker " \
      "per point, and says so in the alt text and critique. Plain matplotlib `scatter` draws every marker, so its " \
      "SVG holds a million paths. The closer comparisons are matplotlib's `rasterized=True` (markers drawn into an " \
      "embedded image) and `hexbin` (binned density)."
md << "- rbplot thins lines above 100,000 points to a min/max envelope at two buckets per pixel column; matplotlib " \
      "simplifies paths too (`path.simplify`), in C, and is several times faster on lines."
md << "- plotly sends every point to the browser (base64 Float64 arrays); `to_html` here excludes the plotly.js bundle " \
      "in the `cdn` rows. rbplot's `to_html` and `to_interactive_html` send the density image or envelope; its " \
      "`to_webgl_html` sends every point as Float32 (about 10.7 MB at 1M points) for zooming to full resolution."
File.write(File.join(root, "benchmarks/results/million.md"), "#{md.join("\n")}\n")
puts md
