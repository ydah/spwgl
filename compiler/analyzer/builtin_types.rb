# SPDX-License-Identifier: MIT

module Spwgl
  module Analyzer
    BuiltinTypes = Struct.new(:types, :operators, keyword_init: true)

    module Builtins
      TYPE_TABLE = {
        "Float" => { c: "double", wgsl: "f32" },
        "Int" => { c: "int", wgsl: "i32" },
        "Bool" => { c: "bool", wgsl: "bool" },
        "Vec2" => { c: "sp_Vec2", wgsl: "vec2<f32>" },
        "Vec3" => { c: "sp_Vec3", wgsl: "vec3<f32>" },
        "Vec4" => { c: "sp_Vec4", wgsl: "vec4<f32>" },
        "Mat3" => { c: "sp_Mat3", wgsl: "mat3x3<f32>" },
        "Mat4" => { c: "sp_Mat4", wgsl: "mat4x4<f32>" },
        "Quat" => { c: "sp_Quat", wgsl: "vec4<f32>" },
        "Color" => { c: "sp_Color", wgsl: "vec4<f32>" },
        "Texture2D" => { c: "int", wgsl: "texture_2d<f32>" }
      }.freeze

      NUMERIC_TYPES = %w[Float Int].freeze
      VECTOR_TYPES = %w[Vec2 Vec3 Vec4 Color].freeze
      FLOAT_CONTEXT_TYPES = %w[Float Vec2 Vec3 Vec4 Mat3 Mat4 Color].freeze
      COMPARISON_OPERATORS = %i[< <= > >= == !=].freeze
      SWIZZLE_NAMES = %i[x y z w xy xyz rgb rgba].freeze
      SWIZZLE_COMPONENTS = {
        "Vec2" => %i[x y],
        "Vec3" => %i[x y z],
        "Vec4" => %i[x y z w r g b a],
        "Color" => %i[r g b a x y z w]
      }.freeze

      OPERATOR_TABLE = {
        ["Vec2", :+, "Vec2"] => "Vec2",
        ["Vec3", :+, "Vec3"] => "Vec3",
        ["Vec4", :+, "Vec4"] => "Vec4",
        ["Vec2", :-, "Vec2"] => "Vec2",
        ["Vec3", :-, "Vec3"] => "Vec3",
        ["Vec4", :-, "Vec4"] => "Vec4",
        ["Vec2", :*, "Float"] => "Vec2",
        ["Vec3", :*, "Float"] => "Vec3",
        ["Vec4", :*, "Float"] => "Vec4",
        ["Vec2", :*, "Vec2"] => "Vec2",
        ["Vec3", :*, "Vec3"] => "Vec3",
        ["Vec4", :*, "Vec4"] => "Vec4",
        ["Float", :*, "Vec2"] => "Vec2",
        ["Float", :*, "Vec3"] => "Vec3",
        ["Float", :*, "Vec4"] => "Vec4",
        ["Vec2", :/, "Float"] => "Vec2",
        ["Vec3", :/, "Float"] => "Vec3",
        ["Vec4", :/, "Float"] => "Vec4",
        ["Mat4", :*, "Vec4"] => "Vec4",
        ["Mat4", :*, "Mat4"] => "Mat4",
        ["Mat3", :*, "Vec3"] => "Vec3",
        ["Mat3", :*, "Mat3"] => "Mat3",
        ["Float", :+, "Float"] => "Float",
        ["Float", :-, "Float"] => "Float",
        ["Float", :*, "Float"] => "Float",
        ["Float", :/, "Float"] => "Float",
        ["Int", :+, "Int"] => "Int",
        ["Int", :-, "Int"] => "Int",
        ["Int", :*, "Int"] => "Int"
      }.freeze

      ARITHMETIC_OPERATORS = OPERATOR_TABLE.keys.map { |(_, operator, _)| operator }.uniq.freeze

      CLASS_FUNCTIONS = {
        ["Vec2", :new] => { return: "Vec2", signatures: [%w[Float Float]], wgsl: :constructor, wgsl_name: "vec2<f32>", float_args: true },
        ["Vec3", :new] => { return: "Vec3", signatures: [%w[Float Float Float]], wgsl: :constructor, wgsl_name: "vec3<f32>", float_args: true },
        ["Vec4", :new] => { return: "Vec4", signatures: [%w[Float Float Float Float], %w[Vec3 Float]], wgsl: :constructor, wgsl_name: "vec4<f32>", float_args: true },
        ["Mat3", :new] => { return: "Mat3", signatures: [Array.new(9, "Float")], wgsl: :matrix_constructor, wgsl_name: "mat3x3<f32>", matrix_size: 3, float_args: true },
        ["Mat4", :new] => { return: "Mat4", signatures: [Array.new(16, "Float")], wgsl: :matrix_constructor, wgsl_name: "mat4x4<f32>", matrix_size: 4, float_args: true },
        ["Color", :new] => { return: "Color", signatures: [%w[Float Float Float Float], %w[Vec3 Float]], wgsl: :constructor, wgsl_name: "vec4<f32>", float_args: true },
        ["Color", :rgb] => { return: "Color", signatures: [%w[Float Float Float]], wgsl: :color_rgb, wgsl_name: "vec4<f32>", float_args: true },
        ["Color", :rgba] => { return: "Color", signatures: [%w[Float Float Float Float]], wgsl: :constructor, wgsl_name: "vec4<f32>", float_args: true },
        ["Color", :hex] => { return: "Color", signatures: [%w[String]], wgsl: :color_hex },
        ["Float", :max] => { return: "Float", signatures: [%w[Float Float]], wgsl: :function, wgsl_name: "max", float_args: true },
        ["Float", :min] => { return: "Float", signatures: [%w[Float Float]], wgsl: :function, wgsl_name: "min", float_args: true },
        ["Float", :clamp] => { return: "Float", signatures: [%w[Float Float Float]], wgsl: :function, wgsl_name: "clamp", float_args: true }
      }.freeze

      GLOBAL_FUNCTIONS = {
        sin: { result: :numeric_or_vector, arity: 1, error: "sin expects one numeric or vector argument", wgsl: :function, wgsl_name: "sin", float_args: true },
        cos: { result: :numeric_or_vector, arity: 1, error: "cos expects one numeric or vector argument", wgsl: :function, wgsl_name: "cos", float_args: true },
        tan: { result: :numeric_or_vector, arity: 1, error: "tan expects one numeric or vector argument", wgsl: :function, wgsl_name: "tan", float_args: true },
        abs: { result: :numeric_or_vector, arity: 1, error: "abs expects one numeric or vector argument", wgsl: :function, wgsl_name: "abs", float_args: true },
        floor: { result: :numeric_or_vector, arity: 1, error: "floor expects one numeric or vector argument", wgsl: :function, wgsl_name: "floor", float_args: true },
        ceil: { result: :numeric_or_vector, arity: 1, error: "ceil expects one numeric or vector argument", wgsl: :function, wgsl_name: "ceil", float_args: true },
        length: { result: :vector_length, arity: 1, error: "length expects one vector argument", wgsl: :function, wgsl_name: "length" },
        distance: { result: :same_vector_float, arity: 2, error: "distance expects two compatible vector arguments", wgsl: :function, wgsl_name: "distance" },
        reflect: { result: :same_vector, arity: 2, error: "reflect expects two compatible vector arguments", wgsl: :function, wgsl_name: "reflect" },
        clamp: { result: :compatible_arguments, arity: 3, error: "clamp expects 3 compatible arguments", wgsl: :function, wgsl_name: "clamp", float_args: true },
        mix: { result: :compatible_arguments, arity: 3, error: "mix expects 3 compatible arguments", wgsl: :function, wgsl_name: "mix", float_args: true },
        smoothstep: { result: :compatible_arguments, arity: 3, error: "smoothstep expects 3 compatible arguments", wgsl: :function, wgsl_name: "smoothstep", float_args: true }
      }.freeze

      INSTANCE_METHODS = begin
        methods = {}
        VECTOR_TYPES.each do |type|
          methods[[type, :normalize]] = {
            return: type,
            signatures: [[]],
            error: "#{type}#normalize expects no arguments",
            wgsl: :receiver_function,
            wgsl_name: "normalize"
          }
          methods[[type, :dot]] = {
            return: "Float",
            signatures: [[type]],
            error: "#{type}#dot expects one #{type} argument",
            wgsl: :receiver_function,
            wgsl_name: "dot"
          }
        end
        methods[["Vec3", :cross]] = {
          return: "Vec3",
          signatures: [%w[Vec3]],
          error: "Vec3#cross expects one Vec3 argument",
          wgsl: :receiver_function,
          wgsl_name: "cross"
        }
        methods[["Texture2D", :sample]] = {
          return: "Color",
          signatures: [%w[Vec2]],
          error: "Texture2D#sample expects one Vec2 argument",
          wgsl: :texture_sample
        }
        methods.freeze
      end

      VALUE_TYPES = %w[Vec2 Vec3 Vec4 Mat3 Mat4 Quat Color].freeze

      def self.wgsl_type(type)
        TYPE_TABLE.fetch(type) { { wgsl: type } }.fetch(:wgsl)
      end

      def self.operator_result(left, operator, right)
        OPERATOR_TABLE[[left, operator, right]] ||
          OPERATOR_TABLE[[promote_int(left), operator, promote_int(right)]]
      end

      def self.arithmetic_operator?(operator)
        ARITHMETIC_OPERATORS.include?(operator)
      end

      def self.comparison_operator?(operator)
        COMPARISON_OPERATORS.include?(operator)
      end

      def self.class_function(receiver_type, name)
        CLASS_FUNCTIONS[[receiver_type, name]]
      end

      def self.global_function(name)
        GLOBAL_FUNCTIONS[name]
      end

      def self.instance_method(receiver_type, name)
        INSTANCE_METHODS[[receiver_type, name]]
      end

      def self.call_result(spec, actual_types)
        return nil if actual_types.any?(&:nil?)

        if spec[:signatures]
          return spec.fetch(:return) if spec.fetch(:signatures).any? { |signature| signature_matches?(signature, actual_types) }

          return nil
        end

        return nil unless actual_types.length == spec.fetch(:arity)

        case spec.fetch(:result)
        when :numeric_or_vector
          builtin_numeric_result(actual_types.first) || (actual_types.first if vector_type?(actual_types.first))
        when :vector_length
          "Float" if vector_type?(actual_types.first)
        when :same_vector_float
          "Float" if actual_types.first == actual_types.last && vector_type?(actual_types.first)
        when :same_vector
          actual_types.first if actual_types.first == actual_types.last && vector_type?(actual_types.first)
        when :compatible_arguments
          compatible_arguments_result(actual_types)
        end
      end

      def self.signature_description(spec)
        spec.fetch(:signatures).map { |signature| "(#{signature.join(', ')})" }.join(" or ")
      end

      def self.swizzle_result(receiver_type, name)
        return nil unless SWIZZLE_NAMES.include?(name)

        components = SWIZZLE_COMPONENTS.fetch(receiver_type, [])
        requested = name.to_s.chars.map(&:to_sym)
        return nil unless requested.all? { |component| components.include?(component) }

        case requested.length
        when 1 then "Float"
        when 2 then "Vec2"
        when 3 then "Vec3"
        when 4 then receiver_type == "Color" ? "Color" : "Vec4"
        end
      end

      def self.candidate_suffix(receiver_type)
        candidates = candidate_methods(receiver_type)
        return "" if candidates.empty?

        " (candidates: #{candidates.join(', ')})"
      end

      def self.float_context?(type)
        FLOAT_CONTEXT_TYPES.include?(type)
      end

      def self.vector_type?(type)
        VECTOR_TYPES.include?(type)
      end

      def self.numeric_type?(type)
        NUMERIC_TYPES.include?(type)
      end

      def self.compatible?(expected, actual)
        expected == actual || (expected == "Float" && actual == "Int") || (expected == "Color" && actual == "Vec4")
      end

      def self.promote_int(type)
        type == "Int" ? "Float" : type
      end

      def self.builtin_numeric_result(type)
        "Float" if numeric_type?(type)
      end

      def self.signature_matches?(signature, actual_types)
        return false unless signature.length == actual_types.length

        signature.zip(actual_types).all? { |expected, actual| compatible?(expected, actual) }
      end

      def self.compatible_arguments_result(types)
        return "Float" if types.all? { |type| numeric_type?(type) }
        return types.first if vector_type?(types.first) && types.all? { |type| compatible?(types.first, type) }

        nil
      end
      private_class_method :compatible_arguments_result

      def self.candidate_methods(receiver_type)
        method_names = INSTANCE_METHODS.keys.filter_map { |type, name| name if type == receiver_type }
        swizzle_names = SWIZZLE_NAMES.select { |name| swizzle_result(receiver_type, name) }
        (method_names + swizzle_names).uniq
      end
      private_class_method :candidate_methods
    end
  end
end
