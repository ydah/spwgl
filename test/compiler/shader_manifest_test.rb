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
    assert_equal "texture_fs_main", shader.fetch(:entry)
    assert_equal({ name: :uv, wgsl_name: "uv", type: "Vec2", location: 0 }, shader.fetch(:inputs).first)
    assert_equal({ name: :color, wgsl_name: "color", type: "Color", location: 0 }, shader.fetch(:outputs).first)

    bindings = shader.fetch(:uniforms)
    assert_equal "uniform_buffer", bindings[0].fetch(:kind)
    assert_equal 0, bindings[0].fetch(:binding)
    assert_equal :time, bindings[0].fetch(:fields).first.fetch(:name)
    assert_equal "time", bindings[0].fetch(:fields).first.fetch(:wgsl_name)
    assert_equal "texture", bindings[1].fetch(:kind)
    assert_equal :tex, bindings[1].fetch(:name)
    assert_equal "tex", bindings[1].fetch(:wgsl_name)
    assert_equal 1, bindings[1].fetch(:binding)
    assert_equal "sampler", bindings[2].fetch(:kind)
    assert_equal :tex_sampler, bindings[2].fetch(:name)
    assert_equal :tex_sampler, bindings[2].fetch(:wgsl_name)
    assert_equal 2, bindings[2].fetch(:binding)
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
end
