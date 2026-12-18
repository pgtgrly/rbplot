# frozen_string_literal: true

require_relative "test_helper"

# Report(parallel:) renders figures in forked workers; the PDF must match a sequential run.
class TestReportParallel < Minitest::Test
  def setup
    skip "fork is not available" unless Process.respond_to?(:fork) && RUBY_ENGINE == "ruby"
  end

  def figures(titles)
    titles.each_with_index.map do |title, i|
      fig = Rbplot.figure(width: 480, height: 280)
      ax = fig.add_subplot
      ax.plot((1..20).to_a, (1..20).map { |x| Math.sin(x * (i + 1)) })
      ax.title = title
      fig
    end
  end

  def build(figs, **opts)
    r = Rbplot.report(title: "Parallel", **opts)
    figs.each { |f| r.figure(f, caption: "A caption") }
    r.to_pdf
  end

  def test_parallel_output_is_identical_to_sequential
    figs = figures(%w[One Two Three Four Five])
    assert_equal build(figs), build(figs, parallel: 3)
  end

  def test_fonts_from_workers_get_the_parents_resource_names
    skip "no Devanagari font installed" unless Rbplot::Fonts.font_for("क")
    figs = figures(%w[बिक्री लाभ खर्च])
    seq = build(figs, tagged: true)
    par = build(figs, tagged: true, parallel: 2)
    assert_equal seq, par
    bases = par.scan(%r{/Subtype /Type0 /BaseFont /(\S+)}).flatten
    assert_equal bases.uniq, bases, "each font is embedded once, not once per worker"
  end

  def test_worker_errors_reach_the_caller
    bad = figures(%w[Ok Bad])
    bad[1].define_singleton_method(:render_to) { |_backend| raise ArgumentError, "boom in worker" }
    r = Rbplot.report(parallel: 2)
    bad.each { |f| r.figure(f) }
    err = assert_raises(Rbplot::Error) { r.to_pdf }
    assert_includes err.message, "boom in worker"
  end

  def test_parallel_true_uses_the_processor_count
    r = Rbplot.report(parallel: true)
    assert_equal Rbplot::Report.processor_count, r.instance_variable_get(:@parallel)
  end
end
