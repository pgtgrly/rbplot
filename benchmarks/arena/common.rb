# frozen_string_literal: true

require "json"
require "zlib"

# Helpers shared by run.rb, judge.rb and blind.rb: the task list, the library outputs
# found in an output folder, a plain-language brief of each task, and PNG handling.
module Arena
  ROOT = __dir__
  TASKS_PATH = File.join(ROOT, "tasks.json")

  KIND_NAMES = {
    "bar" => "Bar chart", "barh" => "Horizontal bar chart", "line" => "Line chart",
    "multi_line" => "Line chart with several series", "area" => "Area chart", "scatter" => "Scatter plot",
    "scatter_log" => "Scatter plot with logarithmic axes", "hist" => "Histogram", "stacked_bar" => "Stacked bar chart",
    "grouped_bar" => "Grouped bar chart", "pie" => "Pie chart", "heatmap" => "Heatmap", "boxplot" => "Box plot"
  }.freeze

  # PNG chunks that carry text or timestamps (software names, embedded specs). Dropped before
  # an image is shown blind, so nothing but the pixels can identify the library.
  PNG_TEXT_CHUNKS = %w[tEXt zTXt iTXt tIME eXIf].freeze
  PNG_SIGNATURE = "\x89PNG\r\n\x1a\n".b

  module_function

  def tasks(path = TASKS_PATH)
    JSON.parse(File.read(path, encoding: "UTF-8"))["tasks"]
  end

  # { "rbplot" => { "library" => ..., "version" => ..., "tasks" => {...} }, ... } for every
  # sub-folder of `out` that holds a meta.json.
  def libraries(out)
    return {} unless File.directory?(out)

    Dir.children(out).sort.filter_map do |d|
      meta = File.join(out, d, "meta.json")
      next unless File.file?(meta)

      [d, JSON.parse(File.read(meta))]
    rescue JSON::ParserError
      nil
    end.to_h
  end

  # A short description of what the chart should show, with the data or a summary of it.
  # Never names a library.
  def brief(task)
    lines = ["#{KIND_NAMES.fetch(task['kind'], 'Chart')} titled \"#{task['title']}\"."]
    axes = [("x axis: #{task['xlabel']}" unless task["xlabel"].to_s.empty?),
            ("y axis: #{task['ylabel']}" unless task["ylabel"].to_s.empty?)].compact
    lines << "Axis titles requested: #{axes.join('; ')}." unless axes.empty?
    lines << data_summary(task)
    lines.compact.join(" ")
  end

  def data_summary(task)
    case task["kind"]
    when "bar", "barh"
      "Data (category: value): #{pairs(task['x'], task['y'])}."
    when "line", "area", "scatter", "scatter_log"
      ys = task["y"]
      missing = ys.count(&:nil?)
      x = task["x"]
      xr = x.first.is_a?(String) ? "from #{x.first} to #{x.last}" : "x from #{num(x.compact.min)} to #{num(x.compact.max)}"
      text = "#{ys.length} points, #{xr}, y from #{num(ys.compact.min)} to #{num(ys.compact.max)}."
      text += " #{missing} values are missing (gaps in the record) and should not be drawn as if measured." if missing.positive?
      text += " Both variables span several orders of magnitude." if task["kind"] == "scatter_log"
      text
    when "multi_line"
      all = task["series"].values.flatten
      "#{task['series'].length} series (#{task['series'].keys.join(', ')}), #{task['x'].length} monthly points each " \
        "from #{task['x'].first} to #{task['x'].last}; values from #{num(all.min)} to #{num(all.max)}."
    when "hist"
      v = task["values"].sort
      "#{v.length} values from #{num(v.first)} to #{num(v.last)}, median #{num(v[v.length / 2])}; right-skewed."
    when "stacked_bar", "grouped_bar"
      series = task["series"].map { |name, vals| "#{name}: #{pairs(task['categories'], vals)}" }.join("; ")
      "Categories #{task['categories'].join(', ')}. Series #{series}."
    when "pie"
      "Shares (label: percent): #{pairs(task['labels'], task['values'])}."
    when "heatmap"
      z = task["z"].flatten
      "#{task['ylabels'].length} rows (#{task['ylabels'].join(', ')}) by #{task['xlabels'].length} columns " \
        "(#{task['xlabels'].first} to #{task['xlabels'].last}); values from #{z.min} to #{z.max}."
    when "boxplot"
      groups = task["labels"].zip(task["groups"]).map { |l, g| "#{l} (n=#{g.length}, median #{num(g.sort[g.length / 2])})" }
      "Distributions per group: #{groups.join(', ')}."
    end
  end

  def pairs(keys, values) = keys.zip(values).map { |k, v| "#{k}: #{num(v)}" }.join(", ")

  def num(v)
    return "missing" if v.nil?
    return v.to_s if v.is_a?(Integer)

    v.round(2).to_s
  end

  def png?(bytes) = bytes.b.start_with?(PNG_SIGNATURE)

  # [width, height] from the IHDR chunk.
  def png_size(bytes)
    raise ArgumentError, "not a PNG" unless png?(bytes)

    bytes.b.byteslice(16, 8).unpack("NN")
  end

  # The same image without text, time and EXIF chunks. Pixel data is untouched.
  def strip_png(bytes)
    data = bytes.b
    raise ArgumentError, "not a PNG" unless png?(data)

    out = PNG_SIGNATURE.dup
    pos = 8
    while pos + 8 <= data.bytesize
      len = data.byteslice(pos, 4).unpack1("N")
      type = data.byteslice(pos + 4, 4)
      chunk = data.byteslice(pos, len + 12)
      out << chunk unless PNG_TEXT_CHUNKS.include?(type)
      pos += len + 12
      break if type == "IEND"
    end
    out
  end
end
