# SPDX-License-Identifier: MIT

require_relative "../analyzer/builtin_types"
require_relative "../analyzer/type_inference"
require_relative "wgsl_identifiers"

module Spwgl
  module Codegen
    class WGSLBackend
      class UnsupportedExpressionError < StandardError; end
      DECLARATIONS_BY_STAGE = {
        vertex: %i[vs_in vs_out uniform],
        fragment: %i[fs_in fs_out uniform]
      }.freeze
      BINDING_BASE_BY_STAGE = {
        vertex: 0,
        fragment: 16
      }.freeze

      def self.generate(shaders, type_results: nil)
        new.generate(shaders, type_results: type_results)
      end

      def generate(shaders, type_results: nil)
        @type_results = type_results || {}
        shaders.map { |shader| generate_shader(shader) }.join("\n\n")
      end

      private

      def generate_shader(shader)
        @shader = shader
        validate_shader_shape!(shader)
        @type_result = @type_results.fetch(shader) { Analyzer::TypeInference.infer_shader(shader) }
        raise UnsupportedExpressionError, @type_result.errors.map(&:to_s).join("\n") unless @type_result.errors.empty?

        @method_types = @type_result.respond_to?(:method_types) ? @type_result.method_types : {}
        pieces = []
        pieces << "// Generated from #{File.basename(shader.source_path)}: #{shader.class_name}"
        pieces << generate_uniforms(shader)
        pieces << generate_output_struct(shader)
        pieces << generate_helper_functions(shader)
        pieces << generate_entry(shader)
        pieces.compact.reject(&:empty?).join("\n")
      end

      def validate_shader_shape!(shader)
        main = shader.methods.find { |method| method.name == :main }
        raise UnsupportedExpressionError, "shader #{shader.class_name} must define main" unless main
        unless required_params(main).empty? && unsupported_params(main).empty?
          raise UnsupportedExpressionError, "shader main must not take arguments"
        end

        seen = {}
        shader_declarations(shader).each do |decl|
          unless decl.name && decl.type
            raise UnsupportedExpressionError, "#{decl.method_name} declaration must have symbol name and type"
          end
          unless DECLARATIONS_BY_STAGE.fetch(shader.stage).include?(decl.method_name)
            raise UnsupportedExpressionError, "#{decl.method_name} is not valid in #{shader.stage} shader"
          end
          raise UnsupportedExpressionError, "duplicate declaration #{decl.name}" if seen[decl.name]

          seen[decl.name] = true
          unless Analyzer::Builtins::TYPE_TABLE.key?(decl.type)
            raise UnsupportedExpressionError, "unknown shader type #{decl.type}"
          end
        end
      end

      def shader_declarations(shader)
        shader.inputs + shader.outputs + shader.uniforms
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

      def generate_helper_functions(shader)
        shader.methods.reject { |method| method.name == :main }.filter_map do |method|
          info = @method_types[method.name]
          next unless info && info.fetch(:return)

          params = method.parameters&.requireds || []
          typed_params = params.zip(info.fetch(:args)).map do |param, type|
            "#{wgsl_ident(param.name)}: #{Analyzer::Builtins.wgsl_type(type)}"
          end.join(", ")
          lines = ["fn #{helper_name(method.name)}(#{typed_params}) -> #{Analyzer::Builtins.wgsl_type(info.fetch(:return))} {"]
          with_method_context(method) do
            lines.concat(generate_function_body(method))
          end
          lines << "}"
          lines.join("\n")
        end.join("\n\n")
      end

      def generate_uniforms(shader)
        numeric_uniforms = shader.uniforms.reject { |decl| texture_type?(decl.type) }
        texture_uniforms = shader.uniforms.select { |decl| texture_type?(decl.type) }
        binding_base = BINDING_BASE_BY_STAGE.fetch(shader.stage)
        lines = []

        unless numeric_uniforms.empty?
          lines << "struct #{uniform_type(shader)} {"
          numeric_uniforms.each do |decl|
            lines << "  #{wgsl_ident(decl.name)}: #{Analyzer::Builtins.wgsl_type(decl.type)},"
          end
          lines << "};"
          lines << "@group(1) @binding(#{binding_base}) var<uniform> #{uniform_var(shader)}: #{uniform_type(shader)};"
        end

        texture_uniforms.each_with_index do |decl, index|
          binding = binding_base + (numeric_uniforms.empty? ? index : index + 1)
          lines << "@group(1) @binding(#{binding}) var #{wgsl_ident(decl.name)}: texture_2d<f32>;"
          lines << "@group(1) @binding(#{binding + texture_uniforms.length}) var #{sampler_name(decl.name)}: sampler;"
        end

        lines.join("\n")
      end

      def generate_output_struct(shader)
        members = []
        if shader.stage == :vertex
          members << "  @builtin(position) position: vec4<f32>,"
        end

        shader.outputs.each_with_index do |decl, index|
          members << "  @location(#{index}) #{wgsl_ident(decl.name)}: #{Analyzer::Builtins.wgsl_type(decl.type)},"
        end

        return "" if members.empty? && shader.stage == :fragment

        ["struct #{output_type(shader)} {", *members, "};"].join("\n")
      end

      def generate_entry(shader)
        main = shader.methods.find { |method| method.name == :main }
        stage_attr = shader.stage == :vertex ? "@vertex" : "@fragment"
        params = shader.inputs.each_with_index.map do |decl, index|
          "@location(#{index}) #{wgsl_ident(decl.name)}: #{Analyzer::Builtins.wgsl_type(decl.type)}"
        end.join(", ")
        return_type = entry_return_type(shader)
        lines = [stage_attr, "fn #{entry_name(shader)}(#{params}) -> #{return_type} {"]
        lines << "  var out: #{output_type(shader)};" if struct_return?(shader)
        body = with_method_context(main) { generate_body(main) }
        lines.concat(body)
        unless body.any? { |line| line.strip.start_with?("return ") }
          lines << (struct_return?(shader) ? "  return out;" : "  return vec4<f32>(0.0, 0.0, 0.0, 1.0);")
        end
        lines << "}"
        lines.join("\n")
      end

      def generate_body(main)
        return [] unless main&.body

        statement_nodes(main.body).flat_map { |node| generate_statement(node) }
      end

      def generate_statement(node)
        with_source_comment(node, generate_statement_lines(node))
      end

      def generate_statement_lines(node)
        return generate_local_write(node) if node.is_a?(Prism::LocalVariableWriteNode)
        return generate_if(node) if node.is_a?(Prism::IfNode)
        return ["  return #{generate_return_expression(node)};"] if node.is_a?(Prism::ReturnNode)

        ["  #{generate_expression(node)};"]
      end

      def generate_local_write(node)
        name = node.name.to_sym
        expr = generate_expression(node.value)
        if output_names.include?(name)
          [output_statement(name, expr)]
        elsif name == :gl_position
          ["  out.position = #{expr};"]
        else
          [local_write_statement(name, expr)]
        end
      end

      def generate_expression(node)
        case node
        when Prism::FloatNode
          float_literal(node.value)
        when Prism::IntegerNode
          node.value.to_s
        when Prism::TrueNode
          "true"
        when Prism::FalseNode
          "false"
        when Prism::LocalVariableReadNode
          wgsl_ident(node.name)
        when Prism::ConstantReadNode
          wgsl_ident(node.name)
        when Prism::ParenthesesNode
          "(#{generate_expression(statement_nodes(node.body).first)})"
        when Prism::IfNode
          raise UnsupportedExpressionError, "if expressions are not supported; use statement if"
        when Prism::AndNode
          "(#{generate_expression(node.left)} && #{generate_expression(node.right)})"
        when Prism::OrNode
          "(#{generate_expression(node.left)} || #{generate_expression(node.right)})"
        when Prism::CallNode
          generate_call(node)
        else
          raise UnsupportedExpressionError, "unsupported expression #{node.class.name.split('::').last}"
        end
      end

      def generate_call(node)
        if node.receiver.nil? && (node.arguments.nil? || node.arguments.arguments.empty?) && in_scope_name?(node.name)
          return scoped_name(node.name)
        end
        if node.receiver.nil? && shader_helper?(node.name)
          args = (node.arguments&.arguments || []).map { |arg| generate_expression(arg) }
          return "#{helper_name(node.name)}(#{args.join(', ')})"
        end

        return generate_operator(node) if %i[+ - * / < <= > >= == !=].include?(node.name)
        return "(-#{generate_expression(node.receiver)})" if node.name == :-@
        return "(!#{generate_expression(node.receiver)})" if node.name == :!
        return "pow(#{generate_float_expression(node.receiver)}, #{generate_float_expression(node.arguments.arguments.first)})" if node.name == :**
        return generate_builtin_function(node) if node.receiver.nil? && builtin_function?(node.name)

        receiver = node.receiver ? generate_expression(node.receiver) : nil
        receiver_name = receiver&.to_s
        return color_hex_literal(node) if receiver_name == "Color" && node.name == :hex

        args = (node.arguments&.arguments || []).map { |arg| generate_expression(arg) }

        case [receiver_name, node.name]
        when ["Vec2", :new] then "vec2<f32>(#{float_args(node).join(', ')})"
        when ["Vec3", :new] then "vec3<f32>(#{float_args(node).join(', ')})"
        when ["Vec4", :new] then "vec4<f32>(#{float_args(node).join(', ')})"
        when ["Mat3", :new] then "mat3x3<f32>(#{matrix_args(node, 3).join(', ')})"
        when ["Mat4", :new] then "mat4x4<f32>(#{matrix_args(node, 4).join(', ')})"
        when ["Color", :new], ["Color", :rgba] then "vec4<f32>(#{float_args(node).join(', ')})"
        when ["Color", :rgb] then "vec4<f32>(#{float_args(node).join(', ')}, 1.0)"
        when ["Float", :max] then "max(#{float_args(node).join(', ')})"
        when ["Float", :min] then "min(#{float_args(node).join(', ')})"
        when ["Float", :clamp] then "clamp(#{float_args(node).join(', ')})"
        else
          generate_instance_call(node, receiver, args)
        end
      end

      def generate_operator(node)
        right_node = node.arguments.arguments.first
        left_type = expression_type(node.receiver)
        right_type = expression_type(right_node)
        result_type = Analyzer::Builtins.operator_result(left_type, node.name, right_type)
        if result_type == "Float"
          left = generate_float_expression(node.receiver)
          right = generate_float_expression(right_node)
        else
          left = generate_operator_operand(node.receiver, right_type)
          right = generate_operator_operand(right_node, left_type)
        end
        "(#{left} #{node.name} #{right})"
      end

      def generate_operator_operand(node, counterpart_type)
        return generate_float_expression(node) if float_context?(counterpart_type) && integer_expression?(node)

        generate_expression(node)
      end

      def generate_instance_call(node, receiver, args)
        return "normalize(#{receiver})" if node.name == :normalize
        return "dot(#{receiver}, #{args.first})" if node.name == :dot
        return "cross(#{receiver}, #{args.first})" if node.name == :cross
        return "#{receiver}.#{node.name}" if %i[xy xyz rgb rgba x y z w].include?(node.name)
        return "textureSample(#{receiver}, #{sampler_name(receiver)}, #{args.first})" if node.name == :sample

        raise UnsupportedExpressionError, "unsupported call #{receiver}.#{node.name}"
      end

      def generate_builtin_function(node)
        args = if float_builtin_function?(node.name)
                 float_args(node)
               else
                 (node.arguments&.arguments || []).map { |arg| generate_expression(arg) }
               end
        "#{node.name}(#{args.join(', ')})"
      end

      def entry_return_type(shader)
        if struct_return?(shader)
          output_type(shader)
        elsif shader.outputs.first
          "@location(0) #{Analyzer::Builtins.wgsl_type(shader.outputs.first.type)}"
        else
          "vec4<f32>"
        end
      end

      def struct_return?(shader)
        shader.stage == :vertex || shader.outputs.length != 1
      end

      def output_statement(name, expr)
        return "  out.#{wgsl_ident(name)} = #{expr};" if struct_return?(@shader)

        "  return #{expr};"
      end

      def output_names
        @shader.outputs.map { |decl| decl.name.to_sym }
      end

      def local_write_statement(name, expr)
        if @emitted_locals[name]
          return "  #{wgsl_ident(name)} = #{expr};"
        end

        @emitted_locals[name] = true
        keyword = @assignment_counts[name] && @assignment_counts[name] > 1 ? "var" : "let"
        "  #{keyword} #{wgsl_ident(name)} = #{expr};"
      end

      def in_scope_name?(name)
        (@shader.inputs + @shader.outputs + @shader.uniforms).any? { |decl| decl.name.to_sym == name.to_sym }
      end

      def shader_helper?(name)
        @shader.methods.any? { |method| method.name == name && method.name != :main }
      end

      def generate_function_body(method)
        body = statement_nodes(method.body)
        return ["  return;"] if body.empty?

        lines = []
        body[0...-1].each { |node| lines.concat(generate_statement(node)) }
        last = body.last
        if last.is_a?(Prism::ReturnNode)
          lines.concat(generate_statement(last))
        elsif last.is_a?(Prism::LocalVariableWriteNode)
          lines.concat(generate_statement(last))
          lines << "  return #{wgsl_ident(last.name)};"
        else
          lines << "  return #{generate_expression(last)};"
        end
        lines
      end

      def generate_if(node)
        lines = ["  if (#{generate_expression(node.predicate)}) {"]
        lines.concat(nested_statements(node.statements))
        lines << "  }"
        else_lines = generate_else(node.subsequent)
        lines.concat(else_lines) unless else_lines.empty?
        lines
      end

      def generate_else(node)
        case node
        when Prism::ElseNode
          ["  else {", *nested_statements(node.statements), "  }"]
        when Prism::IfNode
          nested = generate_if(node)
          ["  else #{nested.first.strip}", *nested[1..]]
        else
          []
        end
      end

      def nested_statements(statements)
        statement_nodes(statements).flat_map { |child| generate_statement(child) }.map { |line| "  #{line}" }
      end

      def generate_return_expression(node)
        args = node.arguments&.arguments || []
        return "" if args.empty?

        generate_expression(args.first)
      end

      def with_source_comment(node, lines)
        return lines unless node&.respond_to?(:location)

        ["  // source: #{File.basename(@shader.source_path)}:#{node.location.start_line}", *lines]
      end

      def scoped_name(name)
        uniform = @shader.uniforms.find { |decl| decl.name.to_sym == name.to_sym }
        return wgsl_ident(name) unless uniform
        return wgsl_ident(name) if texture_type?(uniform.type)

        "#{uniform_var(@shader)}.#{wgsl_ident(name)}"
      end

      def entry_name(shader)
        WGSLIdentifiers.entry_name(shader.class_name)
      end

      def uniform_var(shader)
        WGSLIdentifiers.uniform_var(shader.class_name)
      end

      def uniform_type(shader)
        "#{wgsl_ident(shader.class_name)}_Uniforms"
      end

      def output_type(shader)
        "#{wgsl_ident(shader.class_name)}_Out"
      end

      def helper_name(name)
        WGSLIdentifiers.helper_name(@shader.class_name, name)
      end

      def sampler_name(name)
        "#{wgsl_ident(name)}_sampler"
      end

      def wgsl_ident(name)
        WGSLIdentifiers.ident(name)
      end

      def texture_type?(type)
        type == "Texture2D"
      end

      def with_method_context(method)
        previous_counts = @assignment_counts
        previous_emitted = @emitted_locals
        @assignment_counts = assignment_counts(method&.body)
        @emitted_locals = {}
        yield
      ensure
        @assignment_counts = previous_counts
        @emitted_locals = previous_emitted
      end

      def assignment_counts(body)
        counts = Hash.new(0)
        walk(body) do |node|
          next unless node.is_a?(Prism::LocalVariableWriteNode)
          next if output_names.include?(node.name.to_sym) || node.name.to_sym == :gl_position

          counts[node.name.to_sym] += 1
        end
        counts
      end

      def statement_nodes(statements)
        return [] unless statements&.respond_to?(:body)

        statements.body || []
      end

      def float_args(node)
        (node.arguments&.arguments || []).map { |arg| generate_float_expression(arg) }
      end

      def matrix_args(node, size)
        values = float_args(node)
        (0...size).flat_map do |column|
          (0...size).map { |row| values[row * size + column] }
        end
      end

      def generate_float_expression(node)
        return "#{node.value}.0" if node.is_a?(Prism::IntegerNode)
        return "f32(#{wgsl_ident(node.name)})" if int_local_read?(node)
        return "f32(#{generate_expression(node)})" if expression_type(node) == "Int"

        generate_expression(node)
      end

      def expression_type(node)
        case node
        when Prism::FloatNode
          "Float"
        when Prism::IntegerNode
          "Int"
        when Prism::LocalVariableReadNode
          @type_result.locals[node.name.to_sym]
        when Prism::ConstantReadNode
          node.name.to_s
        when Prism::CallNode
          return @type_result.locals[node.name.to_sym] if node.receiver.nil? && (node.arguments.nil? || node.arguments.arguments.empty?)
          if %i[+ - * /].include?(node.name)
            return Analyzer::Builtins.operator_result(
              expression_type(node.receiver),
              node.name,
              expression_type(node.arguments&.arguments&.first)
            )
          end
          "Float" if node.name == :**
        end
      end

      def float_context?(type)
        %w[Float Vec2 Vec3 Vec4 Mat3 Mat4 Color].include?(type)
      end

      def integer_expression?(node)
        node.is_a?(Prism::IntegerNode) || int_local_read?(node)
      end

      def int_local_read?(node)
        node.is_a?(Prism::LocalVariableReadNode) && @type_result.locals[node.name.to_sym] == "Int"
      end

      def color_hex_literal(node)
        string = node.arguments.arguments.first.unescaped.delete_prefix("#")
        channels = string.scan(/../).map { |part| part.to_i(16) / 255.0 }
        channels << 1.0 if channels.length == 3
        "vec4<f32>(#{channels.map { |value| float_literal(value) }.join(', ')})"
      end

      def builtin_function?(name)
        %i[sin cos tan abs floor ceil length distance reflect clamp mix smoothstep].include?(name)
      end

      def float_builtin_function?(name)
        %i[sin cos tan abs floor ceil clamp mix smoothstep].include?(name)
      end

      def walk(node, &block)
        return unless node

        yield node
        return unless node.respond_to?(:child_nodes)

        node.child_nodes.compact.each { |child| walk(child, &block) }
      end

      def float_literal(value)
        text = value.to_s
        text.include?(".") ? text : "#{text}.0"
      end
    end
  end
end
