# SPDX-License-Identifier: MIT

require_relative "../diagnostics/source_excerpt"
require_relative "builtin_types"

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
      SUPPORTED_NODE_CLASSES = %w[
        Prism::AndNode
        Prism::ArgumentsNode
        Prism::ArrayNode
        Prism::CallNode
        Prism::ClassNode
        Prism::ConstantPathNode
        Prism::ConstantReadNode
        Prism::ElseNode
        Prism::FalseNode
        Prism::FloatNode
        Prism::HashNode
        Prism::IfNode
        Prism::IntegerNode
        Prism::InterpolatedStringNode
        Prism::LocalVariableReadNode
        Prism::LocalVariableWriteNode
        Prism::NilNode
        Prism::OrNode
        Prism::ParenthesesNode
        Prism::RangeNode
        Prism::ReturnNode
        Prism::StatementsNode
        Prism::StringNode
        Prism::SymbolNode
        Prism::TrueNode
      ].freeze
      DECLARATIONS_BY_STAGE = {
        vertex: %i[vs_in vs_out uniform],
        fragment: %i[fs_in fs_out uniform]
      }.freeze

      def self.validate(shader)
        new.validate(shader)
      end

      def validate(shader)
        @shader = shader
        @errors = []

        validate_declarations
        validate_entrypoint
        validate_method_graph
        shader.methods.each { |method| validate_method(method) }
        @errors
      end

      private

      def validate_declarations
        seen = {}
        declarations.each do |decl|
          validate_declaration_shape(decl)

          if decl.name
            add_location_error(decl.location, "duplicate declaration #{decl.name}") if seen[decl.name]
            seen[decl.name] = true
          end

          if decl.type && !Builtins::TYPE_TABLE.key?(decl.type)
            add_location_error(decl.location, "unknown shader type #{decl.type}")
          end

          allowed = DECLARATIONS_BY_STAGE.fetch(@shader.stage)
          next if allowed.include?(decl.method_name)

          add_location_error(decl.location, "#{decl.method_name} is not valid in #{@shader.stage} shader")
        end
      end

      def validate_declaration_shape(decl)
        add_location_error(decl.location, "#{decl.method_name} declaration expects name symbol and type constant") unless decl.arg_count == 2
        add_location_error(decl.location, "shader declaration name must be a symbol literal") unless decl.name_valid
        add_location_error(decl.location, "shader declaration type must be a type constant") unless decl.type_valid
      end

      def validate_entrypoint
        main = @shader.methods.find { |method| method.name == :main }
        unless main
          add_location_error(@shader.source_loc, "shader must define main")
          return
        end

        add_error(main, "shader main must not take arguments") unless required_params(main).empty? && unsupported_params(main).empty?
      end

      def validate_method_graph
        graph = shader_method_calls
        graph.each_key do |method|
          next unless recursive?(method, method, graph, [])

          add_error(method_node(method), "recursive shader methods are not allowed")
        end
      end

      def validate_method(method)
        validate_method_parameters(method)
        assigned_outputs = []

        walk(method.body) do |node, parent, ancestors|
          node_class = node.class.name
          if (node_class == "Prism::StringNode" || node_class == "Prism::InterpolatedStringNode") && !color_hex_literal?(node, ancestors)
            add_error(node, "string values are not representable in SSL")
          end
          validate_supported_node(node, node_class)
          validate_forbidden_literal(node, node_class)
          add_error(node, "nested class definitions are not allowed in shader code") if node_class == "Prism::ClassNode"
          validate_call(node, method.name) if node.is_a?(Prism::CallNode)
          validate_return(node, method.name) if node.is_a?(Prism::ReturnNode)
          assigned_outputs << @shader.outputs.first.name.to_sym if method.name == :main && direct_fragment_return?(node) && @shader.outputs.first.name
          validate_local_write(node, assigned_outputs) if node.is_a?(Prism::LocalVariableWriteNode)
        end

        return unless method.name == :main

        @shader.outputs.each do |decl|
          next unless decl.name
          next if assigned_outputs.include?(decl.name.to_sym)

          add_location_error(decl.location, "shader output #{decl.name} is never assigned")
        end
        add_error(method, "vertex shader must assign gl_position") if @shader.stage == :vertex && !assigned_outputs.include?(:gl_position)
      end

      def validate_call(node, method_name)
        add_error(node, "exceptions are not allowed in shader code") if node.name == :raise
        add_error(node, "I/O is not allowed in shader code") if IO_METHODS.include?(node.name)
        add_error(node, "dynamic dispatch is not allowed in shader code") if DYNAMIC_METHODS.include?(node.name)
        add_error(node, "dynamic array mutation is not allowed in SSL") if node.name == :<<
        add_error(node, "recursive shader methods are not allowed") if node.receiver.nil? && node.name == method_name
      end

      def validate_return(node, method_name)
        args = node.arguments&.arguments || []
        add_error(node, "shader return must have exactly one value") unless args.length == 1
        return unless method_name == :main
        return if direct_fragment_return?(node)

        add_error(node, "shader main return is only supported for single-output fragment shaders")
      end

      def direct_fragment_return?(node)
        node.is_a?(Prism::ReturnNode) && @shader.stage == :fragment && @shader.outputs.length == 1
      end

      def validate_method_parameters(method)
        return if method.name == :main
        return if unsupported_params(method).empty?

        add_error(method, "shader helper methods only support required positional arguments")
      end

      def validate_supported_node(node, node_class)
        return if SUPPORTED_NODE_CLASSES.include?(node_class)

        add_error(node, "unsupported SSL construct #{node_class.delete_prefix('Prism::')}")
      end

      def validate_local_write(node, assigned_outputs)
        name = node.name.to_sym
        if name == :gl_position && @shader.stage != :vertex
          add_error(node, "gl_position is only valid in vertex shaders")
        end
        assigned_outputs << name if name == :gl_position || @shader.outputs.any? { |decl| decl.name&.to_sym == name }
      end

      def validate_forbidden_literal(node, node_class)
        messages = {
          "Prism::NilNode" => "nil is not representable in SSL",
          "Prism::SymbolNode" => "symbols are not representable in SSL",
          "Prism::ArrayNode" => "arrays are not representable in SSL",
          "Prism::HashNode" => "hashes are not representable in SSL",
          "Prism::RangeNode" => "ranges are not representable in SSL"
        }
        message = messages[node_class]
        add_error(node, message) if message
      end

      def color_hex_literal?(node, ancestors)
        ancestors.any? do |parent|
          parent.is_a?(Prism::CallNode) &&
            parent.name == :hex &&
            parent.arguments&.arguments&.include?(node) &&
            const_path(parent.receiver) == "Color"
        end
      end

      def declarations
        @shader.inputs + @shader.outputs + @shader.uniforms
      end

      def shader_method_calls
        graph = Hash.new { |hash, key| hash[key] = [] }
        method_names = @shader.methods.map(&:name)
        @shader.methods.each do |method|
          walk(method.body) do |node, _parent|
            next unless node.is_a?(Prism::CallNode)
            next unless node.receiver.nil?
            next unless method_names.include?(node.name)

            graph[method.name] << node.name
          end
        end
        graph
      end

      def recursive?(start, current, graph, stack)
        graph[current].any? do |callee|
          callee == start || (!stack.include?(callee) && recursive?(start, callee, graph, stack + [current]))
        end
      end

      def method_node(name)
        @shader.methods.find { |method| method.name == name }
      end

      def required_params(method)
        method.parameters&.requireds || []
      end

      def unsupported_params(method)
        params = method.parameters
        return [] unless params

        values = []
        %i[optionals posts keywords].each do |name|
          values.concat(params.public_send(name)) if params.respond_to?(name) && params.public_send(name)
        end
        values << params.rest if params.respond_to?(:rest) && params.rest
        values << params.keyword_rest if params.respond_to?(:keyword_rest) && params.keyword_rest
        values << params.block if params.respond_to?(:block) && params.block
        values
      end

      def const_path(node)
        case node
        when Prism::ConstantReadNode
          node.name.to_s
        when Prism::ConstantPathNode
          parent = const_path(node.parent)
          parent.empty? ? node.name.to_s : "#{parent}::#{node.name}"
        else
          node&.slice.to_s
        end
      end

      def add_error(node, message)
        location = node.location
        add_location_error(location, message)
      end

      def add_location_error(location, message)
        @errors << SSL::Error.new(
          message: message,
          line: location.start_line,
          column: location.start_column,
          source_path: @shader.source_path
        )
      end

      def walk(node, ancestors = [], &block)
        return unless node

        yield node, ancestors.last, ancestors
        return unless node.respond_to?(:child_nodes)

        node.child_nodes.compact.each { |child| walk(child, ancestors + [node], &block) }
      end
    end
  end
end
