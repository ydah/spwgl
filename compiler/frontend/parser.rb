# SPDX-License-Identifier: MIT

require "pathname"
require "prism"

module Spwgl
  module AST
    Program = Struct.new(:path, :source, :prism, :required_paths, keyword_init: true)
  end

  module Frontend
    class Parser
      class ParseError < StandardError; end
      class LoadError < StandardError; end

      def self.parse(path)
        new.parse(path)
      end

      def self.parse_graph(path)
        new.parse_graph(path)
      end

      def parse(path)
        full_path = Pathname(path).expand_path
        raise LoadError, "#{full_path}: file not found" unless full_path.file?

        source = full_path.read
        result = Prism.parse(source, filepath: full_path.to_s)
        raise ParseError, format_errors(full_path, result.errors) if result.failure?

        AST::Program.new(
          path: full_path.to_s,
          source: source,
          prism: result.value,
          required_paths: resolve_require_relative(full_path, result.value)
        )
      end

      def parse_graph(path)
        programs = []
        seen = {}
        visit_graph(Pathname(path).expand_path.to_s, seen, [], programs)
        programs
      end

      private

      def visit_graph(path, seen, stack, programs)
        if stack.include?(path)
          cycle = [*stack[stack.index(path)..], path].join(" -> ")
          raise LoadError, "require_relative cycle detected: #{cycle}"
        end
        return if seen[path]

        seen[path] = true
        program = parse(path)
        programs << program
        program.required_paths.sort.each do |required|
          visit_graph(required, seen, stack + [path], programs)
        end
      end

      def format_errors(path, errors)
        errors.map do |error|
          location = error.location
          "#{path}:#{location.start_line}:#{location.start_column}: #{error.message}"
        end.join("\n")
      end

      def resolve_require_relative(base_path, root)
        paths = []
        walk(root) do |node|
          next unless node.is_a?(Prism::CallNode)
          next unless node.name == :require_relative
          next unless node.arguments&.arguments&.length == 1

          argument = node.arguments.arguments.first
          next unless argument.is_a?(Prism::StringNode)

          required = base_path.dirname.join(argument.unescaped)
          required = required.sub_ext(".rb") if required.extname.empty?
          paths << required.expand_path.to_s
        end
        paths
      end

      def walk(node, &block)
        yield node
        return unless node.respond_to?(:child_nodes)

        node.child_nodes.compact.each { |child| walk(child, &block) }
      end
    end
  end
end
