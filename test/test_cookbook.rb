# frozen_string_literal: true

require_relative "test_helper"
require "date"
require_relative "../examples/cookbook/recipes"

# Every cookbook recipe renders, passes the critique without errors, and survives the trip
# through Chart Spec JSON unchanged (the site shows both the Ruby and the JSON).
class TestCookbook < Minitest::Test
  NORM = ->(svg) { svg.gsub(/rp\h{8}/, "rp") }

  def test_one_hundred_unique_recipes_in_known_categories
    assert_equal 100, Cookbook::RECIPES.length
    assert_equal 100, Cookbook::RECIPES.map(&:slug).uniq.length
    assert(Cookbook::RECIPES.all? { |r| r.slug.match?(/\A[a-z0-9-]+\z/) })
    assert_equal Cookbook::CATEGORIES.sort, Cookbook::RECIPES.map(&:category).uniq.sort
  end

  Cookbook::RECIPES.each do |recipe|
    define_method("test_recipe_#{recipe.slug.tr('-', '_')}") do
      fig = nil
      capture_io { fig = recipe.figure }
      assert_kind_of Rbplot::Figure, fig
      svg = fig.to_svg
      assert_valid_svg svg
      spec = JSON.generate(fig.to_spec)
      assert_equal NORM.call(svg), NORM.call(Rbplot.from_spec(spec).to_svg), "#{recipe.slug}: spec round trip"
      assert_empty fig.critique.errors.map(&:code), "#{recipe.slug}: critique errors"
    end
  end
end
