# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "frontend/parser"
require "frontend/shader_extractor"
require "analyzer/type_inference"

class TypedIRTest < Minitest::Test
  def test_builds_typed_shader_ir_for_methods_and_statements
    shader = extract_shader(<<~RUBY)
      class TypedFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          shade = helper(uv.x)
          color = Color.rgb(shade, 0.0, 1.0)
        end

        def helper(v)
          doubled = v * 2.0
          return doubled
        end
      end
    RUBY

    result = Spwgl::Analyzer::TypeInference.infer_shader(shader)

    assert_empty result.errors
    typed = result.typed_shader
    assert_equal shader, typed.source_shader

    main = typed.methods.find { |method| method.name == :main }
    helper = typed.methods.find { |method| method.name == :helper }

    shade_write = main.body.fetch(0)
    assert_equal :local_write, shade_write.kind
    assert_equal :shade, shade_write.name
    assert_equal "Float", shade_write.type
    assert_equal :let, shade_write.local_write_kind
    assert_equal 6, shade_write.source.line
    assert_equal "shader.rb", File.basename(shade_write.source.path)

    helper_call = shade_write.expression
    assert_equal :call, helper_call.kind
    assert_equal :helper, helper_call.name
    assert_equal "Float", helper_call.type
    assert_equal "Float", helper_call.arguments.fetch(0).type

    color_write = main.body.fetch(1)
    assert_equal :local_write, color_write.kind
    assert_equal :color, color_write.name
    assert_nil color_write.local_write_kind
    assert_equal :call, color_write.expression.kind
    assert_equal :rgb, color_write.expression.name
    assert_equal "Color", color_write.expression.type

    assert_equal "Float", helper.return_type
    assert_equal [:v], helper.parameters.map(&:name)
    assert_equal ["Float"], helper.parameters.map(&:type)
    assert_equal :let, helper.body.first.local_write_kind
    assert_equal :return, helper.body.last.kind
    assert_equal "Float", helper.body.last.expression.type
  end

  def test_marks_reassigned_local_write_kinds
    shader = extract_shader(<<~RUBY)
      class ReassignFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          pulse = 0.0
          pulse = 1.0
          color = Color.rgba(pulse, pulse, pulse, 1.0)
        end
      end
    RUBY

    result = Spwgl::Analyzer::TypeInference.infer_shader(shader)

    assert_empty result.errors
    main = result.typed_shader.methods.find { |method| method.name == :main }
    writes = main.body

    assert_equal [:var, :assign, nil], writes.map(&:local_write_kind)
  end

  def test_preserves_color_hex_string_literal
    shader = extract_shader(<<~RUBY)
      class HexFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          color = Color.hex("#336699")
        end
      end
    RUBY

    result = Spwgl::Analyzer::TypeInference.infer_shader(shader)

    assert_empty result.errors
    main = result.typed_shader.methods.find { |method| method.name == :main }
    hex_call = main.body.fetch(0).expression
    literal = hex_call.arguments.fetch(0)

    assert_equal :string_literal, literal.kind
    assert_equal "String", literal.type
    assert_equal "#336699", literal.value
    assert_equal "Color", hex_call.type
  end

  private

  def extract_shader(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shader.rb")
      File.write(path, source)
      program = Spwgl::Frontend::Parser.parse(path)
      return Spwgl::Frontend::ShaderExtractor.extract(program).shaders.first
    end
  end
end
