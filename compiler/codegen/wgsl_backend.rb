# SPDX-License-Identifier: MIT

require_relative "../analyzer/builtin_types"
require_relative "../analyzer/type_inference"

module Spwgl
  module Codegen
    class WGSLBackend
      def self.generate(shaders)
        new.generate(shaders)
      end

      def generate(shaders)
        shaders.map { |shader| generate_shader(shader) }.join("\n\n")
      end

      private

      def generate_shader(shader)
        @shader = shader
        @type_result = Analyzer::TypeInference.infer_shader(shader)
        @method_types = @type_result.respond_to?(:method_types) ? @type_result.method_types : {}
        pieces = []
        pieces << "// Generated from #{File.basename(shader.source_path)}: #{shader.class_name}"
        pieces << generate_uniforms(shader)
        pieces << generate_output_struct(shader)
        pieces << generate_helper_functions(shader)
        pieces << generate_entry(shader)
        pieces.compact.reject(&:empty?).join("\n")
      end

      def generate_helper_functions(shader)
        shader.methods.reject { |method| method.name == :main }.filter_map do |method|
          info = @method_types[method.name]
          next unless info && info.fetch(:return)

          params = method.parameters&.requireds || []
          typed_params = params.zip(info.fetch(:args)).map do |param, type|
            "#{param.name}: #{Analyzer::Builtins.wgsl_type(type)}"
          end.join(", ")
          lines = ["fn #{method.name}(#{typed_params}) -> #{Analyzer::Builtins.wgsl_type(info.fetch(:return))} {"]
          lines.concat(generate_function_body(method))
          lines << "}"
          lines.join("\n")
        end.join("\n\n")
      end

      def generate_uniforms(shader)
        numeric_uniforms = shader.uniforms.reject { |decl| texture_type?(decl.type) }
        texture_uniforms = shader.uniforms.select { |decl| texture_type?(decl.type) }
        lines = []

        unless numeric_uniforms.empty?
          lines << "struct #{shader.class_name}_Uniforms {"
          numeric_uniforms.each do |decl|
            lines << "  #{decl.name}: #{Analyzer::Builtins.wgsl_type(decl.type)},"
          end
          lines << "};"
          lines << "@group(1) @binding(0) var<uniform> #{uniform_var(shader)}: #{shader.class_name}_Uniforms;"
        end

        texture_uniforms.each_with_index do |decl, index|
          binding = numeric_uniforms.empty? ? index : index + 1
          lines << "@group(1) @binding(#{binding}) var #{decl.name}: texture_2d<f32>;"
          lines << "@group(1) @binding(#{binding + texture_uniforms.length}) var #{decl.name}_sampler: sampler;"
        end

        lines.join("\n")
      end

      def generate_output_struct(shader)
        members = []
        if shader.stage == :vertex
          members << "  @builtin(position) position: vec4<f32>,"
        end

        shader.outputs.each_with_index do |decl, index|
          members << "  @location(#{index}) #{decl.name}: #{Analyzer::Builtins.wgsl_type(decl.type)},"
        end

        return "" if members.empty? && shader.stage == :fragment

        ["struct #{shader.class_name}_Out {", *members, "};"].join("\n")
      end

      def generate_entry(shader)
        main = shader.methods.find { |method| method.name == :main }
        stage_attr = shader.stage == :vertex ? "@vertex" : "@fragment"
        params = shader.inputs.each_with_index.map do |decl, index|
          "@location(#{index}) #{decl.name}: #{Analyzer::Builtins.wgsl_type(decl.type)}"
        end.join(", ")
        return_type = entry_return_type(shader)
        lines = [stage_attr, "fn #{entry_name(shader)}(#{params}) -> #{return_type} {"]
        lines << "  var out: #{shader.class_name}_Out;" if struct_return?(shader)
        body = generate_body(main)
        lines.concat(body)
        unless body.any? { |line| line.strip.start_with?("return ") }
          lines << (struct_return?(shader) ? "  return out;" : "  return vec4<f32>(0.0, 0.0, 0.0, 1.0);")
        end
        lines << "}"
        lines.join("\n")
      end

      def generate_body(main)
        return [] unless main&.body

        main.body.body.flat_map { |node| generate_statement(node) }
      end

      def generate_statement(node)
        case node
        when Prism::LocalVariableWriteNode
          name = node.name.to_sym
          expr = generate_expression(node.value)
          if output_names.include?(name)
            [output_statement(name, expr)]
          elsif name == :gl_position
            ["  out.position = #{expr};"]
          else
            ["  let #{name} = #{expr};"]
          end
        else
          ["  #{generate_expression(node)};"]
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
          node.name.to_s
        when Prism::CallNode
          generate_call(node)
        else
          node&.slice.to_s
        end
      end

      def generate_call(node)
        if node.receiver.nil? && (node.arguments.nil? || node.arguments.arguments.empty?) && in_scope_name?(node.name)
          return scoped_name(node.name)
        end
        if node.receiver.nil? && shader_helper?(node.name)
          args = (node.arguments&.arguments || []).map { |arg| generate_expression(arg) }
          return "#{node.name}(#{args.join(', ')})"
        end

        return generate_operator(node) if %i[+ - * /].include?(node.name)
        return "pow(#{generate_expression(node.receiver)}, #{generate_expression(node.arguments.arguments.first)})" if node.name == :**

        receiver = node.receiver ? generate_expression(node.receiver) : nil
        args = (node.arguments&.arguments || []).map { |arg| generate_expression(arg) }
        receiver_name = receiver&.to_s

        case [receiver_name, node.name]
        when ["Vec2", :new] then "vec2<f32>(#{args.join(', ')})"
        when ["Vec3", :new] then "vec3<f32>(#{args.join(', ')})"
        when ["Vec4", :new] then "vec4<f32>(#{args.join(', ')})"
        when ["Color", :new], ["Color", :rgba] then "vec4<f32>(#{args.join(', ')})"
        when ["Color", :rgb] then "vec4<f32>(#{args.join(', ')}, 1.0)"
        when ["Float", :max] then "max(#{args.join(', ')})"
        when ["Float", :min] then "min(#{args.join(', ')})"
        else
          generate_instance_call(node, receiver, args)
        end
      end

      def generate_operator(node)
        left = generate_expression(node.receiver)
        right = generate_expression(node.arguments.arguments.first)
        "(#{left} #{node.name} #{right})"
      end

      def generate_instance_call(node, receiver, args)
        return "normalize(#{receiver})" if node.name == :normalize
        return "dot(#{receiver}, #{args.first})" if node.name == :dot
        return "cross(#{receiver}, #{args.first})" if node.name == :cross
        return "#{receiver}.#{node.name}" if %i[xy xyz rgb rgba x y z w].include?(node.name)
        return "textureSample(#{receiver}, #{receiver}_sampler, #{args.first})" if node.name == :sample

        "#{receiver}.#{node.name}(#{args.join(', ')})"
      end

      def entry_return_type(shader)
        if struct_return?(shader)
          "#{shader.class_name}_Out"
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
        return "  out.#{name} = #{expr};" if struct_return?(@shader)

        "  return #{expr};"
      end

      def output_names
        @shader.outputs.map { |decl| decl.name.to_sym }
      end

      def in_scope_name?(name)
        (@shader.inputs + @shader.outputs + @shader.uniforms).any? { |decl| decl.name.to_sym == name.to_sym }
      end

      def shader_helper?(name)
        @shader.methods.any? { |method| method.name == name && method.name != :main }
      end

      def generate_function_body(method)
        body = method.body&.body || []
        return ["  return;"] if body.empty?

        lines = []
        body[0...-1].each { |node| lines.concat(generate_statement(node)) }
        last = body.last
        if last.is_a?(Prism::LocalVariableWriteNode)
          lines.concat(generate_statement(last))
          lines << "  return #{last.name};"
        else
          lines << "  return #{generate_expression(last)};"
        end
        lines
      end

      def scoped_name(name)
        uniform = @shader.uniforms.find { |decl| decl.name.to_sym == name.to_sym }
        return name.to_s unless uniform
        return name.to_s if texture_type?(uniform.type)

        "#{uniform_var(@shader)}.#{name}"
      end

      def entry_name(shader)
        "#{underscore(shader.class_name)}_main"
      end

      def uniform_var(shader)
        "#{underscore(shader.class_name)}_uniforms"
      end

      def texture_type?(type)
        type == "Texture2D"
      end

      def underscore(name)
        name.gsub(/::/, "_")
            .gsub(/([A-Z]+)([A-Z][a-z])/, "\\1_\\2")
            .gsub(/([a-z\d])([A-Z])/, "\\1_\\2")
            .downcase
      end

      def float_literal(value)
        text = value.to_s
        text.include?(".") ? text : "#{text}.0"
      end
    end
  end
end
