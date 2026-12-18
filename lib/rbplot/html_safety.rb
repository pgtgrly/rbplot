# frozen_string_literal: true

require "json"

module Rbplot
  # Serializes data for embedding inside an inline <script>: <, >, & and the JS line
  # separators are \u-escaped, so no data value can end the script or open a comment.
  def self.script_json(obj)
    JSON.generate(obj).gsub("<", "\\u003c").gsub(">", "\\u003e").gsub("&", "\\u0026")
        .gsub("\u2028", "\\u2028").gsub("\u2029", "\\u2029")
  end
end
