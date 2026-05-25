# SPDX-License-Identifier: MIT

module Spwgl
  module Codegen
    class ShaderManifest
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
            type: decl.type,
            location: index
          }
        end
      end

      def uniform_bindings(shader)
        numeric_uniforms = shader.uniforms.reject { |decl| texture_type?(decl.type) }
        texture_uniforms = shader.uniforms.select { |decl| texture_type?(decl.type) }
        bindings = []

        unless numeric_uniforms.empty?
          bindings << {
            name: "#{underscore(shader.class_name)}_uniforms",
            kind: "uniform_buffer",
            group: 1,
            binding: 0,
            fields: declarations(numeric_uniforms)
          }
        end

        texture_uniforms.each_with_index do |decl, index|
          binding = numeric_uniforms.empty? ? index : index + 1
          bindings << {
            name: decl.name,
            type: decl.type,
            kind: "texture",
            group: 1,
            binding: binding
          }
          bindings << {
            name: :"#{decl.name}_sampler",
            kind: "sampler",
            group: 1,
            binding: binding + texture_uniforms.length
          }
        end

        bindings
      end

      def entry_name(shader)
        "#{underscore(shader.class_name)}_main"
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
    end
  end
end
