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
      ARITHMETIC_OPERATORS = %i[+ - * /].freeze
      COMPARISON_OPERATORS = %i[< <= > >= == !=].freeze
      UNARY_BUILTINS = %i[sin cos tan abs floor ceil].freeze
      LENGTH_BUILTINS = %i[length].freeze
      TWO_ARG_BUILTINS = %i[distance reflect].freeze
      THREE_ARG_FLOAT_FUNCTIONS = %i[clamp mix smoothstep].freeze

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
        return infer_builtin_function(node) if node.receiver.nil? && builtin_function?(node.name)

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
        return infer_color_hex(node, args) if type_constant?(node.receiver, "Color") && node.name == :hex

        argument_types = args.map { |arg| infer_expression(arg) }

        if type_constant?(node.receiver)
          handled = true
          result = case [receiver_type, node.name]
                   when ["Vec2", :new] then infer_constructor(node, "Vec2", argument_types, [%w[Float Float]])
                   when ["Vec3", :new] then infer_constructor(node, "Vec3", argument_types, [%w[Float Float Float]])
                   when ["Vec4", :new] then infer_constructor(node, "Vec4", argument_types, [%w[Float Float Float Float], %w[Vec3 Float]])
                   when ["Mat3", :new] then infer_constructor(node, "Mat3", argument_types, [Array.new(9, "Float")])
                   when ["Mat4", :new] then infer_constructor(node, "Mat4", argument_types, [Array.new(16, "Float")])
                   when ["Color", :new] then infer_constructor(node, "Color", argument_types, [%w[Float Float Float Float], %w[Vec3 Float]])
                   when ["Color", :rgb] then infer_constructor(node, "Color", argument_types, [%w[Float Float Float]])
                   when ["Color", :rgba] then infer_constructor(node, "Color", argument_types, [%w[Float Float Float Float]])
                   when ["Float", :max], ["Float", :min] then infer_constructor(node, "Float", argument_types, [%w[Float Float]])
                   when ["Float", :clamp] then infer_constructor(node, "Float", argument_types, [%w[Float Float Float]])
                   else
                     handled = false
                     nil
                   end
          return nil if handled && result.nil?
          return result if result
        end

        if receiver_type == "Texture2D" && node.name == :sample
          return "Color" if argument_types.length == 1 && argument_types.first == "Vec2"

          return unknown(node, "Texture2D#sample expects one Vec2 argument")
        end

        infer_instance_call(node, receiver_type, argument_types)
      end

      def infer_instance_call(node, receiver_type, argument_types)
        return nil if node.receiver && receiver_type.nil?
        return nil if argument_types.any?(&:nil?)

        if node.name == :normalize && vector?(receiver_type)
          return receiver_type if argument_types.empty?

          return unknown(node, "#{receiver_type}#normalize expects no arguments")
        end

        if node.name == :dot && vector?(receiver_type)
          return "Float" if argument_types.length == 1 && argument_types.first == receiver_type

          return unknown(node, "#{receiver_type}#dot expects one #{receiver_type} argument")
        end

        if node.name == :cross && receiver_type == "Vec3"
          return "Vec3" if argument_types.length == 1 && argument_types.first == "Vec3"

          return unknown(node, "Vec3#cross expects one Vec3 argument")
        end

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

      def infer_builtin_function(node)
        args = node.arguments&.arguments || []
        types = args.map { |arg| infer_expression(arg) }
        return infer_unary_builtin(node, types) if UNARY_BUILTINS.include?(node.name)
        return infer_length_builtin(node, types) if LENGTH_BUILTINS.include?(node.name)
        return infer_two_arg_builtin(node, types) if TWO_ARG_BUILTINS.include?(node.name)
        return infer_fixed_arity_builtin(node, types, 3) if THREE_ARG_FLOAT_FUNCTIONS.include?(node.name)

        unknown(node, "unsupported builtin function #{node.name}")
      end

      def infer_unary_builtin(node, types)
        return nil if types.any?(&:nil?)

        return builtin_numeric_result(types.first) if types.length == 1 && numeric?(types.first)
        return types.first if types.length == 1 && vector?(types.first)

        unknown(node, "#{node.name} expects one numeric or vector argument")
      end

      def infer_length_builtin(node, types)
        return nil if types.any?(&:nil?)

        return "Float" if types.length == 1 && vector?(types.first)

        unknown(node, "#{node.name} expects one vector argument")
      end

      def infer_two_arg_builtin(node, types)
        return nil if types.any?(&:nil?)

        return "Float" if node.name == :distance && types.length == 2 && types.first == types.last && vector?(types.first)
        return types.first if node.name == :reflect && types.length == 2 && types.first == types.last && vector?(types.first)

        unknown(node, "#{node.name} expects two compatible vector arguments")
      end

      def infer_fixed_arity_builtin(node, types, arity)
        return nil if types.any?(&:nil?)

        if types.length == arity && types.all? { |type| numeric?(type) }
          return "Float"
        end

        if types.length == arity && vector?(types.first) && types.all? { |type| compatible?(types.first, type) }
          return types.first
        end

        unknown(node, "#{node.name} expects #{arity} compatible arguments")
      end

      def infer_constructor(node, result_type, actual_types, signatures)
        return nil if actual_types.any?(&:nil?)

        return result_type if signatures.any? { |signature| signature_matches?(signature, actual_types) }

        expected = signatures.map { |signature| "(#{signature.join(', ')})" }.join(" or ")
        unknown(node, "#{node.name} expects #{expected}, got (#{actual_types.map { |type| type || 'unknown' }.join(', ')})")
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
        ARITHMETIC_OPERATORS.include?(name)
      end

      def comparison_operator?(name)
        COMPARISON_OPERATORS.include?(name)
      end

      def builtin_function?(name)
        UNARY_BUILTINS.include?(name) || LENGTH_BUILTINS.include?(name) || TWO_ARG_BUILTINS.include?(name) || THREE_ARG_FLOAT_FUNCTIONS.include?(name)
      end

      def type_constant?(node, expected = nil)
        return false unless node.is_a?(Prism::ConstantReadNode)
        return true unless expected

        node.name.to_s == expected
      end

      def vector?(type)
        %w[Vec2 Vec3 Vec4 Color].include?(type)
      end

      def numeric?(type)
        %w[Float Int].include?(type)
      end

      def builtin_numeric_result(type)
        return "Float" if numeric?(type)

        nil
      end

      def comparable?(left, right)
        return true if compatible?(left, right) || compatible?(right, left)

        numeric?(left) && numeric?(right)
      end

      def compatible?(expected, actual)
        expected == actual || (expected == "Float" && actual == "Int") || (expected == "Color" && actual == "Vec4")
      end

      def signature_matches?(signature, actual_types)
        return false unless signature.length == actual_types.length

        signature.zip(actual_types).all? { |expected, actual| compatible?(expected, actual) }
      end

      def swizzle?(name)
        %i[x y z w xy xyz rgb rgba].include?(name)
      end

      def swizzle_type(receiver_type, name)
        components = {
          Vec2: %i[x y],
          Vec3: %i[x y z],
          Vec4: %i[x y z w r g b a],
          Color: %i[r g b a x y z w]
        }.fetch(receiver_type&.to_sym, [])
        requested = name.to_s.chars.map(&:to_sym)
        return nil unless requested.all? { |component| components.include?(component) }

        case requested.length
        when 1 then "Float"
        when 2 then "Vec2"
        when 3 then "Vec3"
        when 4 then receiver_type == "Color" ? "Color" : "Vec4"
        end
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
        candidates = {
          "Vec2" => " (candidates: normalize, dot, x, y, xy)",
          "Vec3" => " (candidates: normalize, dot, cross, x, y, z, xy, xyz)",
          "Vec4" => " (candidates: normalize, dot, x, y, z, w, xy, xyz, rgba)",
          "Color" => " (candidates: rgb, rgba, x, y, z, w)",
          "Texture2D" => " (candidates: sample)"
        }
        candidates.fetch(receiver_type, "")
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
