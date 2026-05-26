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

      VALUE_TYPES = %w[Vec2 Vec3 Vec4 Mat3 Mat4 Quat Color].freeze

      def self.wgsl_type(type)
        TYPE_TABLE.fetch(type) { { wgsl: type } }.fetch(:wgsl)
      end

      def self.operator_result(left, operator, right)
        OPERATOR_TABLE[[left, operator, right]] ||
          OPERATOR_TABLE[[promote_int(left), operator, promote_int(right)]]
      end

      def self.promote_int(type)
        type == "Int" ? "Float" : type
      end
    end
  end
end
