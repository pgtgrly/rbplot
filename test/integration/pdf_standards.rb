# frozen_string_literal: true

# Validates rbplot's PDF/A-2b and PDF/UA-1 output with veraPDF, the reference validator.
#
#   mvn -q -f test/integration/verapdf/pom.xml dependency:copy-dependencies -DoutputDirectory=libs
#   VERAPDF_CLASSPATH="test/integration/verapdf/libs/*" ruby -Ilib test/integration/pdf_standards.rb
#
# Needs a TrueType font with Devanagari (fonts-freefont-ttf) and Latin (fonts-liberation).
require "rbplot"
require "tmpdir"
require "open3"

classpath = ENV.fetch("VERAPDF_CLASSPATH") { abort "set VERAPDF_CLASSPATH to the veraPDF jars" }

def chart(labels, title)
  fig = Rbplot.figure(width: 640, height: 380)
  ax = fig.add_subplot
  ax.bar(labels, [120, 95, 140, 80].first(labels.length))
  ax.title = title
  ax.ylabel = "Revenue"
  fig
end

def report(**opts)
  r = Rbplot.report(title: "Quarterly report", author: "Finance", **opts)
  r.heading("Summary")
  r.text("Revenue grew in every region. " * 60)
  r.figure(chart(%w[North South East West], "Revenue by region"), caption: "Figure 1. Revenue by region.")
  r.table([%w[Region Revenue], ["North", 1200], ["South", 950], ["उत्तर", 400]])
  r.text("Closing notes. " * 300)
  r.to_pdf
end

cases = {
  "chart-pdfa.pdf" => [%w[2b], -> { chart(%w[North South East West], "Revenue").to_pdf(pdfa: true) }],
  "chart-hindi-pdfa-ua.pdf" => [%w[2b ua1], lambda {
    chart(%w[उत्तर दक्षिण पूर्व पश्चिम], "क्षेत्रवार बिक्री (₹ करोड़)").to_pdf(pdfa: true, pdfua: true, lang: "hi")
  }],
  "chart-ua.pdf" => [%w[ua1], -> { chart(%w[A B C], "Units").to_pdf(pdfua: true) }],
  "report-pdfa-ua.pdf" => [%w[2b ua1], -> { report(pdfa: true, pdfua: true) }]
}

failures = 0
Dir.mktmpdir do |dir|
  cases.each do |name, (flavours, build)|
    path = File.join(dir, name)
    File.binwrite(path, build.call)
    flavours.each do |flavour|
      out, = Open3.capture2("java", "-cp", classpath, "org.verapdf.apps.GreenfieldCliWrapper",
                            "--flavour", flavour, "--format", "text", "-v", path)
      ok = out.lines.first.to_s.start_with?("PASS")
      failures += 1 unless ok
      puts "#{ok ? 'ok  ' : 'FAIL'} #{name} #{flavour}"
      puts out unless ok
    end
  end
end
exit(failures.zero? ? 0 : 1)
