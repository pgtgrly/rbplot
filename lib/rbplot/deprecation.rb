# frozen_string_literal: true

module Rbplot
  # Deprecation warnings, each shown once per process (on stderr, regardless of
  # Ruby's warning settings). Silence them with
  # RBPLOT_DEPRECATIONS=0 or turn them into errors with RBPLOT_DEPRECATIONS=raise
  # (useful in CI before upgrading).
  module Deprecation
    class Error < StandardError; end

    @seen = {}

    class << self
      def warn(what, use: nil, removal: nil)
        mode = ENV.fetch("RBPLOT_DEPRECATIONS", "warn")
        return if mode == "0" || mode == "false"

        message = +"[rbplot] #{what} is deprecated"
        message << " and will be removed in #{removal}" if removal
        message << "; use #{use} instead" if use
        message << "."
        raise Error, message if mode == "raise"
        return if @seen[message]

        @seen[message] = true
        # Warning.warn directly: Kernel#warn is muted by -W0 and Ruby hides the
        # :deprecated category by default, and these should be seen unless silenced.
        location = caller_locations(2, 1)&.first
        Warning.warn("#{location ? "#{location.path}:#{location.lineno}: " : ''}#{message}\n")
      end

      def reset!
        @seen.clear
      end
    end
  end

  def self.deprecate(what, use: nil, removal: nil)
    Deprecation.warn(what, use: use, removal: removal)
  end
end
