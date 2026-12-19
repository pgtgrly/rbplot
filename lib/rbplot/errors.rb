# frozen_string_literal: true

module Rbplot
  class Error < StandardError; end
  class InvalidColorError < Error; end
  class InvalidStyleError < Error; end
  class InvalidDataError < Error; end
  class BackendUnavailableError < Error; end
  class LayoutError < Error; end

  # Raised when a feature lives in an optional rbplot gem that is not installed
  # (maps are in rbplot-maps, admin-panel adapters in rbplot-admin).
  class MissingExtensionError < Error
    attr_reader :feature, :gem_name

    def initialize(feature, gem_name)
      @feature = feature.to_s
      @gem_name = gem_name
      super("#{@feature} needs the #{gem_name} gem. Add gem \"#{gem_name}\" to your Gemfile.")
    end
  end

  # Raised when a declarative Chart Spec fails validation.
  # Carries structured `diagnostics` (path, message, suggestion) so AI agents self-correct on retry 1.
  class SpecError < Error
    attr_reader :diagnostics

    def initialize(message, diagnostics: [])
      @diagnostics = diagnostics
      super(message)
    end
  end
end
