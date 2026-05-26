# SPDX-License-Identifier: MIT

module Spwgl
  module Codegen
    module WGSLIdentifiers
      RESERVED_WORDS = %w[
        alias break case const const_assert continue continuing diagnostic
        discard else enable false fn for if let loop override requires
        return struct switch true var while
        array atomic bool f16 f32 i32 mat2x2 mat2x3 mat2x4 mat3x2
        mat3x3 mat3x4 mat4x2 mat4x3 mat4x4 ptr sampler sampler_comparison
        texture_1d texture_2d texture_2d_array texture_3d texture_cube
        texture_cube_array texture_depth_2d texture_depth_2d_array
        texture_depth_cube texture_depth_cube_array texture_external
        texture_multisampled_2d texture_storage_1d texture_storage_2d
        texture_storage_2d_array texture_storage_3d u32 vec2 vec3 vec4
      ].freeze

      module_function

      def ident(name)
        candidate = name.to_s.gsub(/[^A-Za-z0-9_]/, "_")
        candidate = "_#{candidate}" unless candidate.match?(/\A[A-Za-z_]/)
        RESERVED_WORDS.include?(candidate) ? "#{candidate}_spwgl" : candidate
      end

      def type_name(name)
        ident(name)
      end

      def entry_name(class_name)
        "#{underscore(class_name)}_main"
      end

      def uniform_var(class_name)
        "#{underscore(class_name)}_uniforms"
      end

      def helper_name(class_name, method_name)
        "#{underscore(class_name)}_#{ident(method_name)}"
      end

      def underscore(name)
        name.gsub(/::/, "_ns_")
            .gsub(/([A-Z]+)([A-Z][a-z])/, "\\1_\\2")
            .gsub(/([a-z\d])([A-Z])/, "\\1_\\2")
            .downcase
      end
    end
  end
end
