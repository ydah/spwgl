# SPDX-License-Identifier: MIT

module Spwgl
  module Analyzer
    module TypedIR
      Source = Struct.new(:path, :line, :column, keyword_init: true)
      Parameter = Struct.new(:name, :type, :source_node, :source, keyword_init: true)
      Expression = Struct.new(:kind, :type, :source_node, :source, :value, :name, :receiver, :arguments, :left, :right, :body, keyword_init: true)
      Statement = Struct.new(:kind, :type, :source_node, :source, :name, :local_write_kind, :expression, :predicate, :then_body, :else_body, keyword_init: true)
      Method = Struct.new(:name, :parameters, :body, :return_type, :source_node, :source, keyword_init: true)
      Shader = Struct.new(:source_shader, :methods, keyword_init: true)

      class Builder
        def self.build(shader, node_types:, method_types:)
          new(shader, node_types, method_types).build
        end

        def initialize(shader, node_types, method_types)
          @shader = shader
          @node_types = node_types
          @method_types = method_types
        end

        def build
          Shader.new(
            source_shader: @shader,
            methods: @shader.methods.map { |method| build_method(method) }
          )
        end

        private

        def build_method(method)
          method_type = @method_types[method.name] || {}
          local_write_counts = assignment_counts(method.body)
          local_write_state = {}
          Method.new(
            name: method.name,
            parameters: build_parameters(method, method_type.fetch(:args, [])),
            body: build_statements(method.body, local_write_counts, local_write_state),
            return_type: method_type[:return],
            source_node: method,
            source: source(method)
          )
        end

        def build_parameters(method, types)
          (method.parameters&.requireds || []).zip(types).map do |param, type|
            Parameter.new(
              name: param.name,
              type: type,
              source_node: param,
              source: source(param)
            )
          end
        end

        def build_statements(statements, local_write_counts, local_write_state)
          statement_nodes(statements).map { |node| build_statement(node, local_write_counts, local_write_state) }
        end

        def build_statement(node, local_write_counts, local_write_state)
          case node
          when Prism::LocalVariableWriteNode
            name = node.name.to_sym
            Statement.new(
              kind: :local_write,
              type: node_type(node) || node_type(node.value),
              source_node: node,
              source: source(node),
              name: name,
              local_write_kind: local_write_kind(name, local_write_counts, local_write_state),
              expression: build_expression(node.value)
            )
          when Prism::ReturnNode
            expression = build_expression((node.arguments&.arguments || []).first)
            Statement.new(
              kind: :return,
              type: node_type(node) || expression&.type,
              source_node: node,
              source: source(node),
              expression: expression
            )
          when Prism::IfNode
            Statement.new(
              kind: :if,
              type: node_type(node),
              source_node: node,
              source: source(node),
              predicate: build_expression(node.predicate),
              then_body: build_statements(node.statements, local_write_counts, local_write_state),
              else_body: build_else(node.subsequent, local_write_counts, local_write_state)
            )
          else
            expression = build_expression(node)
            Statement.new(
              kind: :expression,
              type: expression&.type,
              source_node: node,
              source: source(node),
              expression: expression
            )
          end
        end

        def build_expression(node)
          return nil unless node

          base = {
            type: node_type(node),
            source_node: node,
            source: source(node)
          }
          case node
          when Prism::FloatNode
            Expression.new(**base, kind: :float_literal, value: node.value)
          when Prism::IntegerNode
            Expression.new(**base, kind: :integer_literal, value: node.value)
          when Prism::TrueNode
            Expression.new(**base, kind: :boolean_literal, value: true)
          when Prism::FalseNode
            Expression.new(**base, kind: :boolean_literal, value: false)
          when Prism::StringNode
            Expression.new(**base, kind: :string_literal, value: node.unescaped)
          when Prism::LocalVariableReadNode
            Expression.new(**base, kind: :local_read, name: node.name.to_sym)
          when Prism::ConstantReadNode
            Expression.new(**base, kind: :constant, name: node.name.to_sym)
          when Prism::ParenthesesNode
            Expression.new(**base, kind: :parentheses, body: statement_nodes(node.body).map { |child| build_expression(child) })
          when Prism::IfNode
            Expression.new(**base, kind: :if_expression)
          when Prism::AndNode
            Expression.new(**base, kind: :and, left: build_expression(node.left), right: build_expression(node.right))
          when Prism::OrNode
            Expression.new(**base, kind: :or, left: build_expression(node.left), right: build_expression(node.right))
          when Prism::CallNode
            Expression.new(
              **base,
              kind: :call,
              name: node.name,
              receiver: build_expression(node.receiver),
              arguments: (node.arguments&.arguments || []).map { |arg| build_expression(arg) }
            )
          else
            Expression.new(**base, kind: :unsupported)
          end
        end

        def build_else(node, local_write_counts, local_write_state)
          case node
          when Prism::ElseNode
            build_statements(node.statements, local_write_counts, local_write_state)
          when Prism::IfNode
            [build_statement(node, local_write_counts, local_write_state)]
          else
            []
          end
        end

        def assignment_counts(body)
          counts = Hash.new(0)
          walk(body) do |node|
            next unless node.is_a?(Prism::LocalVariableWriteNode)
            next if output_name?(node.name) || node.name.to_sym == :gl_position

            counts[node.name.to_sym] += 1
          end
          counts
        end

        def local_write_kind(name, counts, state)
          return nil if output_name?(name) || name == :gl_position
          return :assign if state[name]

          state[name] = true
          counts[name] && counts[name] > 1 ? :var : :let
        end

        def output_name?(name)
          @shader.outputs.any? { |decl| decl.name&.to_sym == name.to_sym }
        end

        def node_type(node)
          @node_types[node.object_id] if node
        end

        def source(node)
          return nil unless node&.respond_to?(:location)

          Source.new(path: @shader.source_path, line: node.location.start_line, column: node.location.start_column)
        end

        def statement_nodes(statements)
          return [] unless statements&.respond_to?(:body)

          statements.body || []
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
end
