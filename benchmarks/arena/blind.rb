# frozen_string_literal: true

# Data for blind voting: every library's chart for a task, under an anonymous id, so a page
# can show two charts side by side without names and reveal them after a vote.
#
#   ruby benchmarks/arena/blind.rb [OUT_DIR] [RESULTS_DIR] [--seed N]
#
# Writes, in RESULTS_DIR:
#   pairs.json          tasks, anonymous entries (id, png, width, height) and every pair to vote on
#   pairs-reveal.json   which library and version each id is; fetch it only after a vote
#   blind/<id>.png      the PNGs, renamed, with text/time/EXIF chunks removed
#
# Ids are random for each run (a fresh salt), so they can't be guessed from the library
# name; the order of entries and pairs is seeded, so it is the same for a given seed.
# See README.md ("Blind voting data") for the format.
require_relative "common"
require "digest"
require "fileutils"
require "securerandom"
require "time"

module Arena
  module Blind
    FORMAT = "rbplot-arena-pairs/1"
    DEFAULT_SEED = 20_261_218

    module_function

    def run(out, results, seed: DEFAULT_SEED, salt: SecureRandom.hex(16), tasks_path: TASKS_PATH)
      libs = Arena.libraries(out)
      images = File.join(results, "blind")
      FileUtils.rm_rf(images)
      FileUtils.mkdir_p(images)
      reveal = {}
      tasks = Arena.tasks(tasks_path).filter_map do |task|
        rng = Random.new(seed + Zlib.crc32(task["id"]))
        entries = libs.keys.filter_map do |lib|
          png = File.join(out, lib, "#{task['id']}.png")
          next unless File.file?(png)

          bytes = Arena.strip_png(File.binread(png))
          id = Digest::SHA256.hexdigest("#{salt}:#{lib}:#{task['id']}")[0, 12]
          File.binwrite(File.join(images, "#{id}.png"), bytes)
          w, h = Arena.png_size(bytes)
          reveal[id] = { library: libs[lib]["library"] || lib, version: libs[lib]["version"].to_s, task: task["id"] }
          { id: id, png: "blind/#{id}.png", width: w, height: h }
        end
        next if entries.length < 2

        entries = entries.shuffle(random: rng)
        pairs = entries.map { |e| e[:id] }.combination(2).map { |pair| pair.shuffle(random: rng) }.shuffle(random: rng)
        { task: task["id"], title: task["title"], kind: task["kind"], brief: Arena.brief(task), entries: entries, pairs: pairs }
      end
      doc = { format: FORMAT, generated_at: Time.now.utc.iso8601, seed: seed, reveal: "pairs-reveal.json",
              libraries: libs.length, tasks: tasks }
      File.write(File.join(results, "pairs.json"), JSON.pretty_generate(doc))
      File.write(File.join(results, "pairs-reveal.json"), JSON.pretty_generate({ format: FORMAT, ids: reveal.sort.to_h }))
      doc
    end
  end
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  seed = Arena::Blind::DEFAULT_SEED
  if (i = args.index("--seed"))
    seed = Integer(args[i + 1])
    args.slice!(i, 2)
  end
  out = args[0] || File.join(Arena::ROOT, "out")
  results = args[1] || File.join(Arena::ROOT, "results")
  doc = Arena::Blind.run(out, results, seed: seed)
  puts "pairs.json: #{doc[:tasks].length} tasks, #{doc[:tasks].sum { |t| t[:pairs].length }} pairs, #{doc[:libraries]} libraries"
end
