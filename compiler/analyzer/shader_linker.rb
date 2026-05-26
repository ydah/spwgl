# SPDX-License-Identifier: MIT

require_relative "../diagnostics/source_excerpt"

module Spwgl
  module Analyzer
    LinkError = Struct.new(:message, :line, :column, :source_path, keyword_init: true) do
      include Diagnostics::SourceExcerpt

      def to_s
        "#{source_path}:#{line}:#{column}: ERROR (SSL link): #{message}#{source_excerpt}"
      end
    end

    class ShaderLinker
      def self.validate(shaders)
        new(shaders).validate
      end

      def initialize(shaders)
        @vertex_shaders = shaders.select { |shader| shader.stage == :vertex }
        @fragment_shaders = shaders.select { |shader| shader.stage == :fragment }
      end

      def validate
        return [] if @vertex_shaders.empty? || @fragment_shaders.empty?

        @fragment_shaders.flat_map { |fragment| validate_fragment(fragment) }
      end

      private

      def validate_fragment(fragment)
        fragment.inputs.filter_map do |input|
          validate_fragment_input(fragment, input)
        end
      end

      def validate_fragment_input(fragment, input)
        index = location_index(fragment.inputs, input)
        return nil if @vertex_shaders.any? { |vertex| matching_output?(vertex, index, input) }

        mismatched_output = @vertex_shaders.filter_map { |vertex| vertex.outputs[index] }.first
        if mismatched_output
          return add_error(input, "fragment input #{input.name}:#{input.type} does not match vertex output #{mismatched_output.name}:#{mismatched_output.type} at location #{index}")
        end

        add_error(input, "fragment input #{input.name}:#{input.type} is not produced by any vertex shader output at location #{index}")
      end

      def matching_output?(vertex, index, input)
        output = vertex.outputs[index]
        output && output.name == input.name && output.type == input.type
      end

      def location_index(declarations, declaration)
        declarations.index(declaration) || 0
      end

      def add_error(declaration, message)
        location = declaration.location
        LinkError.new(
          message: message,
          line: location.start_line,
          column: location.start_column,
          source_path: declaration.source_path
        )
      end
    end
  end
end
