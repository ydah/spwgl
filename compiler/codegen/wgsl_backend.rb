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

        @typed_shader = @type_result.typed_shader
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
          typed_method = typed_method(method.name)
          next unless typed_method&.return_type

          typed_params = typed_method.parameters.map do |param|
            "#{wgsl_ident(param.name)}: #{Analyzer::Builtins.wgsl_type(param.type)}"
          end.join(", ")
          lines = ["fn #{helper_name(method.name)}(#{typed_params}) -> #{Analyzer::Builtins.wgsl_type(typed_method.return_type)} {"]
          with_method_context(typed_method) do
            lines.concat(generate_function_body(typed_method))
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
        typed_main = typed_method(:main)
        stage_attr = shader.stage == :vertex ? "@vertex" : "@fragment"
        params = shader.inputs.each_with_index.map do |decl, index|
          "@location(#{index}) #{wgsl_ident(decl.name)}: #{Analyzer::Builtins.wgsl_type(decl.type)}"
        end.join(", ")
        return_type = entry_return_type(shader)
        lines = [stage_attr, "fn #{entry_name(shader)}(#{params}) -> #{return_type} {"]
        lines << "  var out: #{output_type(shader)};" if struct_return?(shader)
        body = with_method_context(typed_main) { generate_body(typed_main) }
        lines.concat(body)
        unless body.any? { |line| line.strip.start_with?("return ") }
          lines << (struct_return?(shader) ? "  return out;" : "  return vec4<f32>(0.0, 0.0, 0.0, 1.0);")
        end
        lines << "}"
        lines.join("\n")
      end

      def generate_body(main)
        return [] unless main

        main.body.flat_map { |statement| generate_statement(statement) }
      end

      def generate_statement(statement)
        with_source_comment(statement, generate_statement_lines(statement))
      end

      def generate_statement_lines(statement)
        return generate_local_write(statement) if statement.kind == :local_write
        return generate_if(statement) if statement.kind == :if
        return ["  return #{generate_return_expression(statement)};"] if statement.kind == :return

        ["  #{generate_expression(statement.expression)};"]
      end

      def generate_local_write(statement)
        name = statement.name.to_sym
        expr = generate_expression(statement.expression)
        if output_names.include?(name)
          [output_statement(name, expr)]
        elsif name == :gl_position
          ["  out.position = #{expr};"]
        else
          [local_write_statement(name, expr)]
        end
      end

      def generate_expression(expression)
        case expression&.kind
        when :float_literal
          float_literal(expression.value)
        when :integer_literal
          expression.value.to_s
        when :boolean_literal
          expression.value ? "true" : "false"
        when :local_read, :constant
          wgsl_ident(expression.name)
        when :parentheses
          "(#{generate_expression(expression.body.first)})"
        when :if_expression
          raise UnsupportedExpressionError, "if expressions are not supported; use statement if"
        when :and
          "(#{generate_expression(expression.left)} && #{generate_expression(expression.right)})"
        when :or
          "(#{generate_expression(expression.left)} || #{generate_expression(expression.right)})"
        when :call
          generate_call(expression)
        else
          node_name = expression&.source_node&.class&.name&.split("::")&.last || "nil"
          raise UnsupportedExpressionError, "unsupported expression #{node_name}"
        end
      end

      def generate_call(expression)
        if expression.receiver.nil? && expression.arguments.empty? && in_scope_name?(expression.name)
          return scoped_name(expression.name)
        end
        if expression.receiver.nil? && shader_helper?(expression.name)
          args = expression.arguments.map { |arg| generate_expression(arg) }
          return "#{helper_name(expression.name)}(#{args.join(', ')})"
        end

        if Analyzer::Builtins.arithmetic_operator?(expression.name) || Analyzer::Builtins.comparison_operator?(expression.name)
          return generate_operator(expression)
        end
        return "(-#{generate_expression(expression.receiver)})" if expression.name == :-@
        return "(!#{generate_expression(expression.receiver)})" if expression.name == :!
        return "pow(#{generate_float_expression(expression.receiver)}, #{generate_float_expression(expression.arguments.first)})" if expression.name == :**
        if expression.receiver.nil? && (global_function = Analyzer::Builtins.global_function(expression.name))
          return generate_semantic_call(global_function, nil, expression)
        end

        receiver = expression.receiver ? generate_expression(expression.receiver) : nil
        receiver_type = expression_type(expression.receiver)

        if expression.receiver&.kind == :constant && (class_function = Analyzer::Builtins.class_function(receiver_type, expression.name))
          return generate_semantic_call(class_function, receiver, expression)
        end

        if Analyzer::Builtins.swizzle_result(receiver_type, expression.name)
          return "#{receiver}.#{expression.name}"
        end

        if (instance_method = Analyzer::Builtins.instance_method(receiver_type, expression.name))
          return generate_semantic_call(instance_method, receiver, expression)
        end

        raise UnsupportedExpressionError, "unsupported call #{receiver}.#{expression.name}"
      end

      def generate_operator(expression)
        right_expression = expression.arguments.first
        left_type = expression_type(expression.receiver)
        right_type = expression_type(right_expression)
        result_type = Analyzer::Builtins.operator_result(left_type, expression.name, right_type)
        if result_type == "Float"
          left = generate_float_expression(expression.receiver)
          right = generate_float_expression(right_expression)
        else
          left = generate_operator_operand(expression.receiver, right_type)
          right = generate_operator_operand(right_expression, left_type)
        end
        "(#{left} #{expression.name} #{right})"
      end

      def generate_operator_operand(expression, counterpart_type)
        return generate_float_expression(expression) if float_context?(counterpart_type) && integer_expression?(expression)

        generate_expression(expression)
      end

      def generate_semantic_call(spec, receiver, expression)
        case spec.fetch(:wgsl)
        when :constructor
          "#{spec.fetch(:wgsl_name)}(#{semantic_args(spec, expression).join(', ')})"
        when :matrix_constructor
          "#{spec.fetch(:wgsl_name)}(#{matrix_args(expression, spec.fetch(:matrix_size)).join(', ')})"
        when :color_rgb
          "#{spec.fetch(:wgsl_name)}(#{semantic_args(spec, expression).join(', ')}, 1.0)"
        when :color_hex
          color_hex_literal(expression)
        when :function
          "#{spec.fetch(:wgsl_name)}(#{semantic_args(spec, expression).join(', ')})"
        when :receiver_function
          "#{spec.fetch(:wgsl_name)}(#{([receiver] + semantic_args(spec, expression)).join(', ')})"
        when :texture_sample
          args = semantic_args(spec, expression)
          "textureSample(#{receiver}, #{sampler_name(receiver)}, #{args.first})"
        else
          raise UnsupportedExpressionError, "unsupported semantic WGSL form #{spec.fetch(:wgsl)}"
        end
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
        body = method.body
        return ["  return;"] if body.empty?

        lines = []
        body[0...-1].each { |statement| lines.concat(generate_statement(statement)) }
        last = body.last
        if last.kind == :return
          lines.concat(generate_statement(last))
        elsif last.kind == :local_write
          lines.concat(generate_statement(last))
          lines << "  return #{wgsl_ident(last.name)};"
        else
          lines << "  return #{generate_expression(last.expression)};"
        end
        lines
      end

      def generate_if(statement)
        lines = ["  if (#{generate_expression(statement.predicate)}) {"]
        lines.concat(nested_statements(statement.then_body))
        lines << "  }"
        unless statement.else_body.empty?
          lines << "  else {"
          lines.concat(nested_statements(statement.else_body))
          lines << "  }"
        end
        lines
      end

      def nested_statements(statements)
        statements.flat_map { |child| generate_statement(child) }.map { |line| "  #{line}" }
      end

      def generate_return_expression(statement)
        return "" unless statement.expression

        generate_expression(statement.expression)
      end

      def with_source_comment(statement, lines)
        source = statement.source
        return lines unless source

        ["  // source: #{File.basename(source.path)}:#{source.line}", *lines]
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

      def typed_method(name)
        @typed_shader&.methods&.find { |method| method.name == name }
      end

      def with_method_context(method)
        previous_counts = @assignment_counts
        previous_emitted = @emitted_locals
        @assignment_counts = method&.assignment_counts || {}
        @emitted_locals = {}
        yield
      ensure
        @assignment_counts = previous_counts
        @emitted_locals = previous_emitted
      end

      def float_args(expression)
        expression.arguments.map { |arg| generate_float_expression(arg) }
      end

      def semantic_args(spec, expression)
        return float_args(expression) if spec[:float_args]

        expression.arguments.map { |arg| generate_expression(arg) }
      end

      def matrix_args(expression, size)
        values = float_args(expression)
        (0...size).flat_map do |column|
          (0...size).map { |row| values[row * size + column] }
        end
      end

      def generate_float_expression(expression)
        return "#{expression.value}.0" if expression&.kind == :integer_literal
        return "f32(#{wgsl_ident(expression.name)})" if int_local_read?(expression)
        return "f32(#{generate_expression(expression)})" if expression_type(expression) == "Int"

        generate_expression(expression)
      end

      def expression_type(expression)
        expression&.type
      end

      def float_context?(type)
        Analyzer::Builtins.float_context?(type)
      end

      def integer_expression?(expression)
        expression&.kind == :integer_literal || int_local_read?(expression)
      end

      def int_local_read?(expression)
        expression&.kind == :local_read && expression.type == "Int"
      end

      def color_hex_literal(expression)
        string = expression.arguments.first.value.delete_prefix("#")
        channels = string.scan(/../).map { |part| part.to_i(16) / 255.0 }
        channels << 1.0 if channels.length == 3
        "vec4<f32>(#{channels.map { |value| float_literal(value) }.join(', ')})"
      end

      def float_literal(value)
        text = value.to_s
        text.include?(".") ? text : "#{text}.0"
      end
    end
  end
end
