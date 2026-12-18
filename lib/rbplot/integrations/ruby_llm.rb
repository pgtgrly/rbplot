# frozen_string_literal: true

require_relative "../agent/tools"

module Rbplot
  module Integrations
    # Zero-coupling adapter for Ruby's `ruby_llm` v2.0 ecosystem (`chat.with_tools(*Rbplot.ruby_llm_tools)`).
    # Automatically subclasses `::RubyLLM::Tool` when the `ruby_llm` gem is loaded, or returns
    # duck-typed pure-Ruby tool adapters with identical `.name`, `.description`, `.params_schema`,
    # and `#execute(**args)` semantics when running with zero external gems.
    module RubyLLM
      # Pure-Ruby fallback base class matching RubyLLM::Tool interface when `ruby_llm` is not loaded.
      class ToolAdapter
        class << self
          attr_accessor :tool_name, :tool_description, :params_schema

          def name_for_llm
            @tool_name
          end

          def description(text = nil)
            text ? (@tool_description = text) : @tool_description
          end
        end

        def initialize(session: nil)
          @session = session
        end

        def name
          self.class.tool_name
        end

        def description
          self.class.tool_description
        end

        def params_schema
          self.class.params_schema
        end

        def execute(**args)
          Rbplot::Agent::Tools.execute(name, args, session: @session)
        end
      end

      module_function

      # Returns an array of tool instances (or classes if `instantiate: false`) ready for `chat.with_tools(...)`.
      # Pass `only: %w[rbplot_render rbplot_refine]` to expose a curated subset.
      def tools(session: nil, only: nil, instantiate: true)
        shared_session = session || Rbplot::Agent::Tools::SessionStore.new
        defs = if only
                 by_name = Rbplot::Agent::Tools::DEFINITIONS.each_with_object({}) { |d, h| h[d[:name]] = d }
                 Array(only).filter_map { |n| by_name[n.to_s] }
               else
                 Rbplot::Agent::Tools::DEFINITIONS
               end

        defs.map do |d|
          klass = build_tool_class(d, shared_session)
          instantiate ? (defined?(::RubyLLM::Tool) ? klass.new : klass.new(session: shared_session)) : klass
        end
      end

      def build_tool_class(defn, shared_session)
        tool_name = defn[:name]
        tool_desc = defn[:description]
        schema = defn[:input_schema]

        if defined?(::RubyLLM::Tool)
          Class.new(::RubyLLM::Tool) do
            description tool_desc
            if respond_to?(:params)
              params schema
            elsif respond_to?(:param) && schema["properties"].is_a?(Hash)
              req = Array(schema["required"])
              schema["properties"].each do |pname, pcfg|
                param pname.to_sym, desc: pcfg["description"], required: req.include?(pname)
              end
            end

            define_method(:name) { tool_name }
            define_method(:execute) do |**args|
              Rbplot::Agent::Tools.execute(tool_name, args, session: shared_session)
            end
          end
        else
          Class.new(ToolAdapter) do
            self.tool_name = tool_name
            self.tool_description = tool_desc
            self.params_schema = schema
          end
        end
      end
    end
  end
end
