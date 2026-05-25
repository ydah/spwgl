# SPDX-License-Identifier: MIT

require_relative "builtin_types"
require_relative "../diagnostics/source_excerpt"

module Spwgl
  module Analyzer
    TypeError = Struct.new(:message, :line, :column, :source_path, keyword_init: true) do
      include Diagnostics::SourceExcerpt

      def to_s
        "#{source_path}:#{line}:#{column}: ERROR (SSL type): #{message}#{source_excerpt}"
      end
    end

    TypeResult = Struct.new(:shader, :locals, :errors, :method_types, keyword_init: true)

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
      end

      def infer
        seed_declarations
        main = @shader.methods.find { |method| method.name == :main }
        infer_statements(main.body) if main&.body
        TypeResult.new(shader: @shader, locals: @locals, errors: @errors, method_types: @method_types)
      end

      private

      def seed_declarations
        (@shader.inputs + @shader.uniforms + @shader.outputs).each do |decl|
          @locals[decl.name.to_sym] = decl.type
        end
      end

      def infer_statements(statements)
        last_type = nil
        statements.body.each { |node| last_type = infer_statement(node) }
        last_type
      end

      def infer_statement(node)
        case node
        when Prism::LocalVariableWriteNode
          assign_type(node.name, infer_expression(node.value), node)
        else
          infer_expression(node)
        end
      end

      def assign_type(name, type, node)
        expected = @locals[name.to_sym]
        if expected && !compatible?(expected, type)
          add_error(node, "cannot assign #{type || 'unknown'} to #{name} (expected #{expected})")
          return expected
        end

        @locals[name.to_sym] ||= type
        type
      end

      def infer_expression(node)
        case node
        when Prism::FloatNode
          "Float"
        when Prism::IntegerNode
          "Int"
        when Prism::TrueNode, Prism::FalseNode
          "Bool"
        when Prism::LocalVariableReadNode
          @locals[node.name.to_sym] || unknown(node, "undefined variable #{node.name}")
        when Prism::ConstantReadNode
          node.name.to_s
        when Prism::CallNode
          infer_call(node)
        else
          unknown(node, "unsupported expression #{node.class.name.split('::').last}")
        end
      end

      def infer_call(node)
        return @locals[node.name.to_sym] if node.receiver.nil? && @locals.key?(node.name.to_sym) && node.arguments.nil?
        return infer_shader_method_call(node) if node.receiver.nil? && shader_method?(node.name)
        return infer_power(node) if node.name == :**

        if operator?(node.name)
          left = infer_expression(node.receiver)
          right = infer_expression(node.arguments&.arguments&.first)
          return Builtins.operator_result(left, node.name, right) || unknown(node, "unsupported operator #{left} #{node.name} #{right}")
        end

        receiver_type = node.receiver ? infer_expression(node.receiver) : nil
        argument_types = (node.arguments&.arguments || []).map { |arg| infer_expression(arg) }

        case [receiver_type, node.name]
        when ["Vec2", :new] then "Vec2"
        when ["Vec3", :new] then "Vec3"
        when ["Vec4", :new] then "Vec4"
        when ["Color", :new], ["Color", :rgb], ["Color", :rgba], ["Color", :hex] then "Color"
        when ["Float", :max], ["Float", :min] then "Float"
        when ["Texture2D", :sample] then argument_types.first == "Vec2" ? "Color" : unknown(node, "Texture2D#sample expects Vec2")
        else
          infer_instance_call(node, receiver_type, argument_types)
        end
      end

      def infer_instance_call(node, receiver_type, argument_types)
        return receiver_type if node.name == :normalize && vector?(receiver_type)
        return "Float" if node.name == :dot && vector?(receiver_type) && argument_types.first == receiver_type
        return "Vec3" if node.name == :cross && receiver_type == "Vec3" && argument_types.first == "Vec3"
        return "Vec3" if node.name == :xyz && receiver_type == "Vec4"
        return "Vec3" if node.name == :rgb && receiver_type == "Color"
        return "Float" if %i[x y z w].include?(node.name) && vector?(receiver_type)

        unknown(node, "unsupported call #{receiver_type || 'self'}.#{node.name}")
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
        left = infer_expression(node.receiver)
        right = infer_expression(node.arguments&.arguments&.first)
        return "Float" if compatible?("Float", left) && compatible?("Float", right)

        unknown(node, "unsupported operator #{left} ** #{right}")
      end

      def operator?(name)
        %i[+ - * /].include?(name)
      end

      def vector?(type)
        %w[Vec2 Vec3 Vec4 Color].include?(type)
      end

      def compatible?(expected, actual)
        expected == actual || (expected == "Float" && actual == "Int") || (expected == "Color" && actual == "Vec4")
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
