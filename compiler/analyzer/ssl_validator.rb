# SPDX-License-Identifier: MIT

require_relative "../diagnostics/source_excerpt"

module Spwgl
  module SSL
    Error = Struct.new(:message, :line, :column, :source_path, keyword_init: true) do
      include Diagnostics::SourceExcerpt

      def to_s
        "#{source_path}:#{line}:#{column}: ERROR (SSL): #{message}#{source_excerpt}"
      end
    end
  end

  module Analyzer
    class SSLValidator
      IO_METHODS = %i[puts print p].freeze
      DYNAMIC_METHODS = %i[eval instance_eval send define_method method_missing].freeze

      def self.validate(shader)
        new.validate(shader)
      end

      def validate(shader)
        @shader = shader
        @errors = []

        shader.methods.each { |method| validate_method(method) }
        @errors
      end

      private

      def validate_method(method)
        walk(method.body) do |node|
          node_class = node.class.name
          add_error(node, "string values are not representable in SSL") if node_class == "Prism::StringNode" || node_class == "Prism::InterpolatedStringNode"
          add_error(node, "nested class definitions are not allowed in shader code") if node_class == "Prism::ClassNode"
          validate_call(node, method.name) if node.is_a?(Prism::CallNode)
        end
      end

      def validate_call(node, method_name)
        add_error(node, "exceptions are not allowed in shader code") if node.name == :raise
        add_error(node, "I/O is not allowed in shader code") if IO_METHODS.include?(node.name)
        add_error(node, "dynamic dispatch is not allowed in shader code") if DYNAMIC_METHODS.include?(node.name)
        add_error(node, "dynamic array mutation is not allowed in SSL") if node.name == :<<
        add_error(node, "recursive shader methods are not allowed") if node.receiver.nil? && node.name == method_name
      end

      def add_error(node, message)
        location = node.location
        @errors << SSL::Error.new(
          message: message,
          line: location.start_line,
          column: location.start_column,
          source_path: @shader.source_path
        )
      end

      def walk(node, &block)
        return unless node

        yield node
        return unless node.respond_to?(:child_nodes)

        node.child_nodes.compact.each { |child| walk(child, &block) }
      end
    end
  end
end
