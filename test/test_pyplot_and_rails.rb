# frozen_string_literal: true

require_relative "test_helper"

class TestPyplotAndRails < Minitest::Test
  class DummyRailsView
    include Rbplot::Rails::Helpers
  end

  def teardown
    Rbplot::Pyplot.close
    Rbplot::Pyplot.style(:impeccable)
  end

  def test_pyplot_state_machine_workflow
    plt = Rbplot::Pyplot
    plt.style(:rails)
    plt.figure(figsize: [8, 4.5])
    plt.plot([1, 2, 3, 4], [12, 19, 15, 28], "o-", label: "Weekly Users")
    plt.title("Growth")
    plt.xlabel("Week")
    plt.ylabel("Users")
    plt.xlim(0, 5)
    plt.ylim(0, 35)
    plt.legend(loc: :upper_left)

    svg = plt.to_svg
    assert_valid_svg(svg)
    assert_includes svg, "Growth"
    assert_includes svg, "Weekly Users"

    plt.cla
    assert_empty plt.gca.series
    plt.clf
    assert_empty plt.gcf.axes
  end

  def test_rails_helpers_one_liners_and_blocks
    view = DummyRailsView.new

    # Rails ActiveRecord / groupdate style Date hash
    signups = {
      Date.new(2026, 11, 1) => 120,
      Date.new(2026, 11, 2) => 145,
      Date.new(2026, 11, 3) => 132,
      Date.new(2026, 11, 4) => 190
    }
    html = view.rbplot_line_chart(signups, title: "Daily Signups", yformatter: :compact)
    assert_includes html, "<div class=\"rbplot-chart\">"
    assert_includes html, "Daily Signups"

    # Multi-series hash
    multi = {
      "Starter" => { "Jan" => 10, "Feb" => 14, "Mar" => 19 },
      "Pro" => { "Jan" => 22, "Feb" => 29, "Mar" => 41 }
    }
    multi_html = view.rbplot_line_chart(multi, title: "Plan Revenue", yformatter: :currency)
    assert_includes multi_html, "Starter"
    assert_includes multi_html, "Pro"

    # Area, bar, horizontal bar, scatter, pie, histogram, candlestick helpers
    assert_includes view.rbplot_area_chart(signups, title: "Area"), "<svg "
    assert_includes view.rbplot_bar_chart({ "Paid" => 80, "Refunded" => 5 }), "<svg "
    assert_includes view.rbplot_bar_chart({ "US" => 50, "IN" => 35, "DE" => 15 }, horizontal: true), "<svg "
    assert_includes view.rbplot_scatter_chart([1, 2, 3], [4, 5, 6]), "<svg "
    assert_includes view.rbplot_pie_chart({ "Mobile" => 60, "Desktop" => 40 }), "60%"
    assert_includes view.rbplot_histogram_chart([1, 2, 2, 3, 4, 4, 4, 5]), "<svg "
    assert_includes view.rbplot_candlestick_chart([10, 12], [15, 16], [8, 10], [14, 11]), "<svg "

    # Custom block helper (2-arg and 1-arg)
    custom = view.rbplot_chart(width: 600, height: 320) do |_fig, ax|
      ax.plot([1, 2, 3], [10, 20, 30], label: "MRR")
      ax.axhline(25, label: "Goal")
    end
    assert_includes custom, "Goal"

    custom1 = view.rbplot_chart { |fig| fig.bar([5, 10, 15]) }
    assert_includes custom1, "<svg "

    # ActionMailer-friendly <img> tag with base64 SVG data URI
    fig, ax = Rbplot.subplots
    ax.plot([1, 2], [3, 4])
    img = view.rbplot_image_tag(fig, alt: "Weekly Report")
    assert_includes img, %(src="data:image/svg+xml;base64,)
    assert_includes img, %(alt="Weekly Report")
  end
end
