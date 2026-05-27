# SPDX-License-Identifier: MIT

require_relative "builtin_types"
require_relative "typed_ir"
require_relative "../diagnostics/source_excerpt"

module Spwgl
  module Analyzer
    TypeError = Struct.new(:message, :line, :column, :source_path, keyword_init: true) do
      include Diagnostics::SourceExcerpt

      def to_s
        "#{source_path}:#{line}:#{column}: ERROR (SSL type): #{message}#{source_excerpt}"
      end
    end

    TypeResult = Struct.new(:shader, :locals, :errors, :method_types, :node_types, :typed_shader, keyword_init: true)

    class TypeInference
      def self.infer_shader(shader)
        new(shader).infer
      end

      def initialize(shader)
        @shader = shader
        @locals = {}
        @errors = []
        @method_types = {}
        @infer_stack = []
        @node_types = {}
      end

      def infer
        seed_declarations
        main = @shader.methods.find { |method| method.name == :main }
        infer_statements(main.body) if main&.body
        typed_shader = TypedIR::Builder.build(@shader, node_types: @node_types, method_types: @method_types)
        TypeResult.new(
          shader: @shader,
          locals: @locals,
          errors: @errors,
          method_types: @method_types,
          node_types: @node_types,
          typed_shader: typed_shader
        )
      end

      private

      def seed_declarations
        (@shader.inputs + @shader.uniforms + @shader.outputs).each do |decl|
          next unless decl.name && decl.type

          @locals[decl.name.to_sym] = decl.type
        end
      end

      def infer_statements(statements)
        last_type = nil
        statement_nodes(statements).each { |node| last_type = infer_statement(node) }
        last_type
      end

      def infer_statement(node)
        type = case node
               when Prism::LocalVariableWriteNode
                 assign_type(node.name, infer_expression(node.value), node)
               when Prism::ReturnNode
                 infer_return(node)
               else
                 infer_expression(node)
               end
        record_type(node, type)
      end

      def assign_type(name, type, node)
        if type.nil?
          @locals[name.to_sym] = nil
          return nil
        end

        expected = @locals[name.to_sym]
        if expected && !compatible?(expected, type)
          add_error(node, "cannot assign #{type || 'unknown'} to #{name} (expected #{expected})")
          return expected
        end

        @locals[name.to_sym] ||= type
        type
      end

      def infer_expression(node)
        return nil unless node

        record_type(node, infer_expression_type(node))
      end

      def infer_expression_type(node)
        case node
        when Prism::FloatNode
          "Float"
        when Prism::IntegerNode
          "Int"
        when Prism::TrueNode, Prism::FalseNode
          "Bool"
        when Prism::LocalVariableReadNode
          @locals.key?(node.name.to_sym) ? @locals[node.name.to_sym] : unknown(node, "undefined variable #{node.name}")
        when Prism::ConstantReadNode
          node.name.to_s
        when Prism::ParenthesesNode
          infer_statements(node.body)
        when Prism::IfNode
          infer_if(node)
        when Prism::AndNode, Prism::OrNode
          infer_boolean_operator(node)
        when Prism::CallNode
          infer_call(node)
        else
          unknown(node, "unsupported expression #{node.class.name.split('::').last}")
        end
      end

      def record_type(node, type)
        @node_types[node.object_id] = type if node
        type
      end

      def infer_call(node)
        return @locals[node.name.to_sym] if node.receiver.nil? && @locals.key?(node.name.to_sym) && node.arguments.nil?
        return infer_shader_method_call(node) if node.receiver.nil? && shader_method?(node.name)
        return infer_power(node) if node.name == :**
        return infer_unary_minus(node) if node.name == :-@
        return infer_not(node) if node.name == :!
        return infer_global_function(node) if node.receiver.nil? && Builtins.global_function(node.name)

        if arithmetic_operator?(node.name)
          args = node.arguments&.arguments || []
          return unknown(node, "operator #{node.name} expects one argument") unless args.length == 1

          left = infer_expression(node.receiver)
          right = infer_expression(args.first)
          return nil if left.nil? || right.nil?

          return Builtins.operator_result(left, node.name, right) || unknown(node, "unsupported operator #{left} #{node.name} #{right}")
        end

        return infer_comparison(node) if comparison_operator?(node.name)

        receiver_type = node.receiver ? infer_expression(node.receiver) : nil
        args = node.arguments&.arguments || []
        class_function = Builtins.class_function(receiver_type, node.name) if type_constant?(node.receiver)
        return infer_color_hex(node, args) if class_function&.fetch(:wgsl) == :color_hex

        argument_types = args.map { |arg| infer_expression(arg) }

        if class_function
          return infer_semantic_call(node, class_function, argument_types)
        end

        infer_instance_call(node, receiver_type, argument_types)
      end

      def infer_instance_call(node, receiver_type, argument_types)
        return nil if node.receiver && receiver_type.nil?
        return nil if argument_types.any?(&:nil?)

        semantic_method = Builtins.instance_method(receiver_type, node.name)
        return infer_semantic_call(node, semantic_method, argument_types) if semantic_method

        if swizzle?(node.name)
          type = swizzle_type(receiver_type, node.name)
          return type if type

          return unknown(node, "unsupported swizzle #{receiver_type || 'self'}.#{node.name}")
        end

        unknown(node, "unsupported call #{receiver_type || 'self'}.#{node.name}#{candidate_suffix(receiver_type)}")
      end

      def infer_shader_method_call(node)
        method = @shader.methods.find { |candidate| candidate.name == node.name }
        arg_types = (node.arguments&.arguments || []).map { |arg| infer_expression(arg) }
        previous = @method_types[node.name]
        if previous && previous.fetch(:args) != arg_types
          return unknown(node, "shader method #{node.name} called with multiple signatures")
        end
        return previous.fetch(:return) if previous&.fetch(:return)
        return unknown(node, "recursive shader method #{node.name} is not allowed") if @infer_stack.include?(node.name)

        params = method.parameters&.requireds || []
        if params.length != arg_types.length
          return unknown(node, "shader method #{node.name} expects #{params.length} args, got #{arg_types.length}")
        end

        @method_types[node.name] = { args: arg_types, return: nil }
        saved_locals = @locals
        @locals = @locals.merge(Hash[params.map(&:name).zip(arg_types)])
        @infer_stack << node.name
        return_type = infer_statements(method.body)
        @infer_stack.pop
        @locals = saved_locals
        @method_types[node.name] = { args: arg_types, return: return_type }
        return_type
      end

      def shader_method?(name)
        @shader.methods.any? { |method| method.name == name && method.name != :main }
      end

      def infer_power(node)
        args = node.arguments&.arguments || []
        return unknown(node, "operator ** expects one argument") unless args.length == 1

        left = infer_expression(node.receiver)
        right = infer_expression(args.first)
        return nil if left.nil? || right.nil?

        return "Float" if compatible?("Float", left) && compatible?("Float", right)

        unknown(node, "unsupported operator #{left} ** #{right}")
      end

      def infer_unary_minus(node)
        receiver = infer_expression(node.receiver)
        return receiver if numeric?(receiver) || vector?(receiver)

        unknown(node, "- requires numeric or vector operand")
      end

      def infer_comparison(node)
        args = node.arguments&.arguments || []
        return unknown(node, "operator #{node.name} expects one argument") unless args.length == 1

        left = infer_expression(node.receiver)
        right = infer_expression(args.first)
        return nil if left.nil? || right.nil?

        return "Bool" if comparable?(left, right)

        unknown(node, "unsupported comparison #{left} #{node.name} #{right}")
      end

      def infer_boolean_operator(node)
        left = infer_expression(node.left)
        right = infer_expression(node.right)
        return nil if left.nil? || right.nil?

        return "Bool" if left == "Bool" && right == "Bool"

        unknown(node, "boolean operators require Bool operands")
      end

      def infer_not(node)
        receiver = infer_expression(node.receiver)
        return "Bool" if receiver == "Bool"

        unknown(node, "! requires Bool")
      end

      def infer_if(node)
        condition = infer_expression(node.predicate)
        add_error(node.predicate, "if condition must be Bool") unless condition == "Bool" || condition.nil?

        before = @locals.dup
        then_type = infer_statements(node.statements)
        then_locals = @locals
        @locals = before.dup
        else_type = infer_else(node.subsequent)
        else_locals = @locals
        @locals = join_locals(before, then_locals, else_locals)
        join_types(then_type, else_type)
      end

      def infer_else(node)
        case node
        when Prism::ElseNode
          infer_statements(node.statements)
        when Prism::IfNode
          infer_if(node)
        else
          nil
        end
      end

      def infer_return(node)
        args = node.arguments&.arguments || []
        return nil if args.empty?

        type = infer_expression(args.first)
        validate_main_return_type(node, type) if @infer_stack.empty?
        type
      end

      def validate_main_return_type(node, type)
        return unless @shader.stage == :fragment && @shader.outputs.length == 1
        return if type.nil?

        expected = @shader.outputs.first.type
        add_error(node, "cannot return #{type} from main (expected #{expected})") unless compatible?(expected, type)
      end

      def infer_global_function(node)
        args = node.arguments&.arguments || []
        types = args.map { |arg| infer_expression(arg) }
        spec = Builtins.global_function(node.name)
        result = Builtins.call_result(spec, types)
        return result if result
        return nil if types.any?(&:nil?)

        unknown(node, spec.fetch(:error))
      end

      def infer_semantic_call(node, spec, types)
        result = Builtins.call_result(spec, types)
        return result if result
        return nil if types.any?(&:nil?)

        if spec[:error]
          unknown(node, spec.fetch(:error))
        else
          unknown(node, "#{node.name} expects #{Builtins.signature_description(spec)}, got (#{types.join(', ')})")
        end
      end

      def infer_color_hex(node, args)
        unless args.length == 1 && args.first.is_a?(Prism::StringNode)
          return unknown(node, "Color.hex expects one literal string")
        end

        record_type(args.first, "String")
        hex = args.first.unescaped.delete_prefix("#")
        return "Color" if /\A(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})\z/.match?(hex)

        unknown(node, "Color.hex expects RRGGBB or RRGGBBAA")
      end

      def arithmetic_operator?(name)
        Builtins.arithmetic_operator?(name)
      end

      def comparison_operator?(name)
        Builtins.comparison_operator?(name)
      end

      def type_constant?(node, expected = nil)
        return false unless node.is_a?(Prism::ConstantReadNode)
        return true unless expected

        node.name.to_s == expected
      end

      def vector?(type)
        Builtins.vector_type?(type)
      end

      def numeric?(type)
        Builtins.numeric_type?(type)
      end

      def comparable?(left, right)
        return true if compatible?(left, right) || compatible?(right, left)

        numeric?(left) && numeric?(right)
      end

      def compatible?(expected, actual)
        Builtins.compatible?(expected, actual)
      end

      def swizzle?(name)
        Builtins::SWIZZLE_NAMES.include?(name)
      end

      def swizzle_type(receiver_type, name)
        Builtins.swizzle_result(receiver_type, name)
      end

      def join_types(left, right)
        return left if right.nil?
        return right if left.nil?
        return left if compatible?(left, right)
        return right if compatible?(right, left)

        nil
      end

      def join_locals(before, then_locals, else_locals)
        keys = then_locals.keys | else_locals.keys
        keys.each_with_object(before.dup) do |key, locals|
          joined = join_types(then_locals[key], else_locals[key])
          locals[key] = joined if joined
        end
      end

      def statement_nodes(statements)
        return [] unless statements&.respond_to?(:body)

        statements.body || []
      end

      def candidate_suffix(receiver_type)
        Builtins.candidate_suffix(receiver_type)
      end

      def unknown(node, message)
        add_error(node, message)
        nil
      end

      def add_error(node, message)
        location = node.location
        @errors << TypeError.new(
          message: message,
          line: location.start_line,
          column: location.start_column,
          source_path: @shader.source_path
        )
      end
    end
  end
end
