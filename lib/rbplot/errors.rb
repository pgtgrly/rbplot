# frozen_string_literal: true

module Rbplot
  class Error < StandardError; end
  class InvalidColorError < Error; end
  class InvalidStyleError < Error; end
  class InvalidDataError < Error; end
  class BackendUnavailableError < Error; end
  class LayoutError < Error; end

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
