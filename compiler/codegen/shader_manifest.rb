# SPDX-License-Identifier: MIT

require_relative "wgsl_identifiers"

module Spwgl
  module Codegen
    class ShaderManifest
      UNIFORM_LAYOUT = {
        "Float" => { align: 4, size: 4 },
        "Int" => { align: 4, size: 4 },
        "Bool" => { align: 4, size: 4 },
        "Vec2" => { align: 8, size: 8 },
        "Vec3" => { align: 16, size: 12 },
        "Vec4" => { align: 16, size: 16 },
        "Color" => { align: 16, size: 16 },
        "Quat" => { align: 16, size: 16 },
        "Mat3" => { align: 16, size: 48 },
        "Mat4" => { align: 16, size: 64 }
      }.freeze
      BINDING_BASE_BY_STAGE = {
        vertex: 0,
        fragment: 16
      }.freeze

      def self.build(shaders)
        new(shaders).build
      end

      def initialize(shaders)
        @shaders = shaders
      end

      def build
        {
          shaders: @shaders.map { |shader| shader_manifest(shader) }
        }
      end

      private

      def shader_manifest(shader)
        {
          class_name: shader.class_name,
          stage: shader.stage,
          source_path: shader.source_path,
          entry: entry_name(shader),
          inputs: declarations(shader.inputs),
          outputs: declarations(shader.outputs),
          uniforms: uniform_bindings(shader)
        }
      end

      def declarations(values)
        values.each_with_index.map do |decl, index|
          {
            name: decl.name,
            wgsl_name: WGSLIdentifiers.ident(decl.name),
            type: decl.type,
            location: index
          }.merge(source_location(decl))
        end
      end

      def uniform_bindings(shader)
        numeric_uniforms = shader.uniforms.reject { |decl| texture_type?(decl.type) }
        texture_uniforms = shader.uniforms.select { |decl| texture_type?(decl.type) }
        binding_base = BINDING_BASE_BY_STAGE.fetch(shader.stage)
        bindings = []

        unless numeric_uniforms.empty?
          layout = uniform_layout(numeric_uniforms)
          bindings << {
            name: WGSLIdentifiers.uniform_var(shader.class_name),
            kind: "uniform_buffer",
            group: 1,
            binding: binding_base,
            size: layout.fetch(:size),
            align: layout.fetch(:align),
            fields: layout.fetch(:fields)
          }
        end

        texture_uniforms.each_with_index do |decl, index|
          binding = binding_base + (numeric_uniforms.empty? ? index : index + 1)
          bindings << {
            name: decl.name,
            wgsl_name: WGSLIdentifiers.ident(decl.name),
            type: decl.type,
            kind: "texture",
            group: 1,
            binding: binding
          }.merge(source_location(decl))
          bindings << {
            name: :"#{decl.name}_sampler",
            wgsl_name: :"#{WGSLIdentifiers.ident(decl.name)}_sampler",
            kind: "sampler",
            group: 1,
            binding: binding + texture_uniforms.length
          }.merge(source_location(decl))
        end

        bindings
      end

      def uniform_layout(uniforms)
        offset = 0
        max_align = 1
        fields = uniforms.each_with_index.map do |decl, index|
          shape = UNIFORM_LAYOUT.fetch(decl.type)
          align = shape.fetch(:align)
          size = shape.fetch(:size)
          max_align = [max_align, align].max
          offset = align_to(offset, align)
          field = declarations([decl]).first.merge(
            location: index,
            offset: offset,
            size: size,
            align: align
          )
          offset += size
          field
        end

        {
          fields: fields,
          align: max_align,
          size: align_to(offset, max_align)
        }
      end

      def align_to(offset, align)
        ((offset + align - 1) / align) * align
      end

      def entry_name(shader)
        WGSLIdentifiers.entry_name(shader.class_name)
      end

      def texture_type?(type)
        type == "Texture2D"
      end

      def source_location(decl)
        return {} unless decl.source_path && decl.location

        {
          source_path: decl.source_path,
          line: decl.location.start_line,
          column: decl.location.start_column
        }
      end
    end
  end
end
