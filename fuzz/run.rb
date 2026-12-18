# frozen_string_literal: true

# A small mutation fuzzer that needs nothing but Ruby (CI runs it on every push):
#   ruby fuzz/run.rb TARGET [SECONDS] [SEED] [MAX_INPUTS]
# With a seed and an input count the run is reproducible (CI uses both).
# It mutates the seed corpus in fuzz/corpus/TARGET (bit flips, byte edits, splices, and
# JSON-aware changes such as huge numbers, deep nesting and wrong types) and stops at the
# first unexpected exception, saving the input under fuzz/crashes/.
require "digest"
require "fileutils"
require "timeout"
require_relative "targets"

name = ARGV[0] or abort "usage: ruby fuzz/run.rb #{FuzzTargets::TARGETS.keys.join('|')} [seconds] [seed]"
target = FuzzTargets::TARGETS.fetch(name) { abort "unknown target #{name}" }
budget = (ARGV[1] || 30).to_f
max_runs = ARGV[3]&.to_i
rng = Random.new((ARGV[2] || Random.new_seed).to_i)
corpus_dir = File.expand_path("corpus/#{name}", __dir__)
corpus = Dir[File.join(corpus_dir, "*")].sort.map { |f| File.binread(f) }
corpus << FuzzTargets.const_get(:SEEDS)[name] if corpus.empty? && FuzzTargets.const_defined?(:SEEDS)
abort "no seeds in #{corpus_dir}: run ruby fuzz/seeds.rb" if corpus.empty?

INTERESTING = ["0", "-1", "1e308", "-1e308", "NaN", "Infinity", "1e-320", "4294967296", "\"\"", "null", "true",
               "[]", "{}", "[[[[[[[[[[]]]]]]]]]]", "\"#{'x' * 300}\"", "\"\\u0000\"", "\"\\ud800\"", "-0"].freeze

mutate = lambda do |input|
  s = input.b.dup
  case rng.rand(9)
  when 0 # flip bits
    rng.rand(1..4).times { i = rng.rand([s.bytesize, 1].max); s.setbyte(i, s.getbyte(i) ^ (1 << rng.rand(8))) if s.bytesize.positive? }
  when 1 # delete a span
    if s.bytesize > 1
      i = rng.rand(s.bytesize)
      s[i, rng.rand(1..[16, s.bytesize - i].min)] = ""
    end
  when 2 # insert random bytes
    s.insert(rng.rand(s.bytesize + 1), Array.new(rng.rand(1..8)) { rng.rand(256) }.pack("C*"))
  when 3 # duplicate a span
    if s.bytesize.positive?
      i = rng.rand(s.bytesize)
      s.insert(rng.rand(s.bytesize + 1), s.byteslice(i, rng.rand(1..64)) || "")
    end
  when 4 # splice with another corpus entry
    other = corpus.sample(random: rng).b
    s = s.byteslice(0, rng.rand(s.bytesize + 1)) + (other.byteslice(rng.rand(other.bytesize + 1), other.bytesize) || "")
  when 5 # replace a number with an interesting value
    nums = s.to_enum(:scan, /-?\d+(?:\.\d+)?(?:e-?\d+)?/).map { Regexp.last_match }
    if (m = nums.sample(random: rng))
      s[m.begin(0)...m.end(0)] = INTERESTING.sample(random: rng)
    end
  when 6 # replace a JSON value after a colon
    cols = s.to_enum(:scan, /:\s*/).map { Regexp.last_match.end(0) }
    if (at = cols.sample(random: rng))
      stop = s.index(/[,}\]]/, at) || s.bytesize
      s[at...stop] = INTERESTING.sample(random: rng)
    end
  when 7 # overwrite 4 bytes with an extreme integer (binary formats)
    if s.bytesize >= 4
      s[rng.rand(s.bytesize - 3), 4] = [[0, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, 1, 0xFFFF].sample(random: rng)].pack(%w[N V].sample(random: rng))
    end
  else # truncate
    s = s.byteslice(0, rng.rand(s.bytesize + 1))
  end
  s
end

started = Time.now
deadline = started + budget
runs = 0
until Time.now > deadline || (max_runs && runs >= max_runs)
  input = mutate.call(corpus.sample(random: rng))
  input = mutate.call(input) if rng.rand < 0.4
  error = begin
    Timeout.timeout(5) { FuzzTargets.check(target, input) }
  rescue Timeout::Error => e
    e
  end
  runs += 1
  next unless error

  FileUtils.mkdir_p(File.expand_path("crashes", __dir__))
  path = File.expand_path("crashes/#{name}-#{Digest::SHA256.hexdigest(input)[0, 12]}.bin", __dir__)
  File.binwrite(path, input)
  warn "#{name}: #{error.class}: #{error.message.to_s[0, 300]}\n  #{Array(error.backtrace).first(6).join("\n  ")}\n  input saved to #{path}"
  exit 1
end
puts "#{name}: #{runs} inputs in #{(Time.now - started).round}s, no unexpected errors"
