# frozen_string_literal: true

namespace :rbplot do
  desc "Chart request timings from the Rails log (LOG=path, default log/<env>.log) into tmp/rbplot_perf.html"
  task perf: :environment do
    path = ENV["LOG"] || Rails.root.join("log", "#{Rails.env}.log").to_s
    samples = Rbplot::Rails::Perf.parse_log(path)
    abort "No completed requests found in #{path}" if samples.empty?

    out = Rails.root.join("tmp", "rbplot_perf.html")
    FileUtils.mkdir_p(File.dirname(out))
    File.write(out, Rbplot::Rails::Perf.figure(samples).to_interactive_html)
    puts "#{samples.length} requests from #{path} -> #{out}"
  end
end
