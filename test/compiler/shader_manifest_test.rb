# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "frontend/parser"
require "frontend/shader_extractor"
require "codegen/shader_manifest"

class ShaderManifestTest < Minitest::Test
  def test_builds_entrypoint_io_and_binding_manifest
    manifest = build_manifest(<<~RUBY)
      class TextureFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        uniform :time, Float
        uniform :normal, Vec3
        uniform :mvp, Mat4
        uniform :tex, Texture2D
        fs_out :color, Color

        def main
          color = tex.sample(uv)
        end
      end
    RUBY

    shader = manifest.fetch(:shaders).first
    assert_equal "TextureFS", shader.fetch(:class_name)
    assert_equal :fragment, shader.fetch(:stage)
    assert_match %r{/shader\.rb\z}, shader.fetch(:source_path)
    source_path = shader.fetch(:source_path)
    assert_equal "texture_fs_main", shader.fetch(:entry)
    assert_declaration({ name: :uv, wgsl_name: "uv", type: "Vec2", location: 0, source_path: source_path, line: 2 }, shader.fetch(:inputs).first)
    assert_declaration({ name: :color, wgsl_name: "color", type: "Color", location: 0, source_path: source_path, line: 7 }, shader.fetch(:outputs).first)

    bindings = shader.fetch(:uniforms)
    assert_equal "uniform_buffer", bindings[0].fetch(:kind)
    assert_equal 16, bindings[0].fetch(:binding)
    assert_equal 96, bindings[0].fetch(:size)
    assert_equal 16, bindings[0].fetch(:align)
    assert_declaration({ name: :time, wgsl_name: "time", type: "Float", location: 0, offset: 0, size: 4, align: 4, source_path: source_path, line: 3 }, bindings[0].fetch(:fields)[0])
    assert_declaration({ name: :normal, wgsl_name: "normal", type: "Vec3", location: 1, offset: 16, size: 12, align: 16, source_path: source_path, line: 4 }, bindings[0].fetch(:fields)[1])
    assert_declaration({ name: :mvp, wgsl_name: "mvp", type: "Mat4", location: 2, offset: 32, size: 64, align: 16, source_path: source_path, line: 5 }, bindings[0].fetch(:fields)[2])
    assert_equal "texture", bindings[1].fetch(:kind)
    assert_equal :tex, bindings[1].fetch(:name)
    assert_equal "tex", bindings[1].fetch(:wgsl_name)
    assert_equal 17, bindings[1].fetch(:binding)
    assert_equal source_path, bindings[1].fetch(:source_path)
    assert_equal 6, bindings[1].fetch(:line)
    assert_equal "sampler", bindings[2].fetch(:kind)
    assert_equal :tex_sampler, bindings[2].fetch(:name)
    assert_equal :tex_sampler, bindings[2].fetch(:wgsl_name)
    assert_equal 18, bindings[2].fetch(:binding)
    assert_equal source_path, bindings[2].fetch(:source_path)
    assert_equal 6, bindings[2].fetch(:line)
  end

  def test_records_mangled_wgsl_names_for_reserved_words
    manifest = build_manifest(<<~RUBY)
      class ReservedFS < Spwgl::FragmentShader
        uniform :var, Float
        fs_out :fn, Color

        def main
          fn = Color.rgba(var, var, var, 1.0)
        end
      end
    RUBY

    shader = manifest.fetch(:shaders).first
    assert_equal "var_spwgl", shader.fetch(:uniforms).first.fetch(:fields).first.fetch(:wgsl_name)
    assert_equal "fn_spwgl", shader.fetch(:outputs).first.fetch(:wgsl_name)
  end

  def test_separates_vertex_and_fragment_binding_ranges
    manifest = build_manifest(<<~RUBY)
      class TransformVS < Spwgl::VertexShader
        uniform :mvp, Mat4

        def main
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end

      class TintFS < Spwgl::FragmentShader
        uniform :tint, Color
        fs_out :color, Color

        def main
          color = tint
        end
      end
    RUBY

    shaders = manifest.fetch(:shaders)
    vertex = shaders.find { |shader| shader.fetch(:class_name) == "TransformVS" }
    fragment = shaders.find { |shader| shader.fetch(:class_name) == "TintFS" }

    assert_equal 0, vertex.fetch(:uniforms).first.fetch(:binding)
    assert_equal 16, fragment.fetch(:uniforms).first.fetch(:binding)
  end

  private

  def build_manifest(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shader.rb")
      File.write(path, source)
      program = Spwgl::Frontend::Parser.parse(path)
      shaders = Spwgl::Frontend::ShaderExtractor.extract(program).shaders
      return Spwgl::Codegen::ShaderManifest.build(shaders)
    end
  end

  def assert_declaration(expected, actual)
    assert_equal expected, actual.slice(*expected.keys)
    assert_kind_of Integer, actual.fetch(:column)
  end
end
