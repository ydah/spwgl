# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "frontend/parser"
require "frontend/shader_extractor"
require "analyzer/shader_linker"

class ShaderLinkerTest < Minitest::Test
  def test_accepts_matching_vertex_fragment_linkage
    errors = link(<<~RUBY)
      class VS < Spwgl::VertexShader
        vs_out :normal, Vec3
        def main
          normal = Vec3.new(0.0, 0.0, 1.0)
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end

      class FS < Spwgl::FragmentShader
        fs_in :normal, Vec3
        fs_out :color, Color
        def main
          color = Color.rgba(normal.x, normal.y, normal.z, 1.0)
        end
      end
    RUBY

    assert_empty errors
  end

  def test_reports_mismatched_vertex_output_for_fragment_input_location
    errors = link(<<~RUBY)
      class VS < Spwgl::VertexShader
        vs_out :normal, Vec3
        def main
          normal = Vec3.new(0.0, 0.0, 1.0)
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end

      class FS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color
        def main
          color = Color.rgba(uv.x, uv.y, 0.0, 1.0)
        end
      end
    RUBY

    assert_equal 1, errors.length
    assert_includes errors.first.message, "fragment input uv:Vec2 does not match vertex output normal:Vec3 at location 0"
    assert_includes errors.first.to_s, "ERROR (SSL link)"
  end

  def test_reports_missing_vertex_output_for_fragment_input
    errors = link(<<~RUBY)
      class VS < Spwgl::VertexShader
        def main
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end

      class FS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color
        def main
          color = Color.rgba(uv.x, uv.y, 0.0, 1.0)
        end
      end
    RUBY

    assert_equal 1, errors.length
    assert_includes errors.first.message, "fragment input uv:Vec2 is not produced"
    assert_includes errors.first.message, "location 0"
  end

  private

  def link(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shader.rb")
      File.write(path, source)
      program = Spwgl::Frontend::Parser.parse(path)
      shaders = Spwgl::Frontend::ShaderExtractor.extract(program).shaders
      return Spwgl::Analyzer::ShaderLinker.validate(shaders)
    end
  end
end
