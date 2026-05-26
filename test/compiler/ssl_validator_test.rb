# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "frontend/parser"
require "frontend/shader_extractor"
require "analyzer/ssl_validator"
require "analyzer/type_inference"

class SSLValidatorTest < Minitest::Test
  def test_rejects_forbidden_shader_constructs
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          arr = []
          arr << 1.0
          raise "x"
          puts "hello"
          eval("1 + 1")
          color = uv
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "dynamic array mutation is not allowed in SSL"
    assert_includes messages, "exceptions are not allowed in shader code"
    assert_includes messages, "I/O is not allowed in shader code"
    assert_includes messages, "dynamic dispatch is not allowed in shader code"
    assert_includes messages, "string values are not representable in SSL"

    type_errors = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert type_errors.any? { |message| message.include?("cannot assign Vec2 to color") }
  end

  def test_rejects_unsupported_shader_constructs_by_allowlist
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          while true
            break
          end

          case 1
          when 1
            color = Color.rgb(1.0, 0.0, 0.0)
          end
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "unsupported SSL construct WhileNode"
    assert_includes messages, "unsupported SSL construct BreakNode"
    assert_includes messages, "unsupported SSL construct CaseNode"
    assert_includes messages, "unsupported SSL construct WhenNode"
  end

  def test_accepts_simple_fragment_shader
    shader = extract_shader(<<~RUBY)
      class GoodFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          color = Color.rgba(1.0, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    assert_empty Spwgl::Analyzer::SSLValidator.validate(shader)
    assert_empty Spwgl::Analyzer::TypeInference.infer_shader(shader).errors
  end

  def test_accepts_single_fragment_output_return
    shader = extract_shader(<<~RUBY)
      class GoodFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          return Color.rgb(1.0, 0.0, 0.0)
        end
      end
    RUBY

    assert_empty Spwgl::Analyzer::SSLValidator.validate(shader)
    assert_empty Spwgl::Analyzer::TypeInference.infer_shader(shader).errors
  end

  def test_rejects_single_fragment_output_return_type_mismatch
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          return Vec2.new(1.0, 0.0)
        end
      end
    RUBY

    assert_empty Spwgl::Analyzer::SSLValidator.validate(shader)
    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "cannot return Vec2 from main (expected Color)"
  end

  def test_malformed_output_name_does_not_crash_return_validation
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out "color", Color

        def main
          return Color.rgb(1.0, 0.0, 0.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "shader declaration name must be a symbol literal"
  end

  def test_infers_user_shader_function_from_call_site
    shader = extract_shader(<<~RUBY)
      class GoodFS < Spwgl::FragmentShader
        fs_in :normal, Vec3
        fs_out :color, Color

        def main
          adjusted = gamma_correct(normal)
          color = Color.rgba(adjusted.x, adjusted.y, adjusted.z, 1.0)
        end

        def gamma_correct(c)
          Vec3.new(c.x ** 2.2, c.y ** 2.2, c.z ** 2.2)
        end
      end
    RUBY

    result = Spwgl::Analyzer::TypeInference.infer_shader(shader)
    assert_empty result.errors
    assert_equal "Vec3", result.locals[:adjusted]
  end

  def test_validates_shader_structure_and_declarations
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_in "uv", Vec2
        vs_in :pos, Vec3
        uniform :time
        fs_out :bad, "Color"
        fs_out :color, MissingType
        fs_out :color, Color

        def helper(a = 1.0)
          a
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "shader declaration name must be a symbol literal"
    assert_includes messages, "uniform declaration expects name symbol and type constant"
    assert_includes messages, "shader declaration type must be a type constant"
    assert_includes messages, "vs_in is not valid in fragment shader"
    assert_includes messages, "unknown shader type MissingType"
    assert_includes messages, "duplicate declaration color"
    assert_includes messages, "shader must define main"
    assert_includes messages, "shader helper methods only support required positional arguments"
  end

  def test_rejects_fragment_position_and_unassigned_outputs
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "gl_position is only valid in vertex shaders"
    assert_includes messages, "shader output color is never assigned"
  end

  def test_detects_mutual_recursion
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          color = Color.rgba(a(1.0), 0.0, 0.0, 1.0)
        end

        def a(v)
          b(v)
        end

        def b(v)
          a(v)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert messages.count("recursive shader methods are not allowed") >= 2
  end

  def test_constructor_and_method_errors_are_diagnostic
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          c = Vec2.new(1.0)
          m = Mat3.new(1.0)
          d = Vec2.new(1.0, 2.0).cross(Vec2.new(3.0, 4.0))
          color = Color.hex("#xyz")
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert messages.any? { |message| message.include?("new expects (Float, Float)") }
    assert messages.any? { |message| message.include?("new expects (Float, Float, Float, Float, Float, Float, Float, Float, Float)") }
    assert messages.any? { |message| message.include?("unsupported call Vec2.cross") }
    assert_includes messages, "Color.hex expects RRGGBB or RRGGBBAA"
  end

  def test_texture_sample_requires_one_vec2_argument
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        uniform :tex, Texture2D
        fs_out :color, Color

        def main
          color = tex.sample(uv, uv)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "Texture2D#sample expects one Vec2 argument"
  end

  def test_texture_unsupported_call_lists_sample_candidate
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        uniform :tex, Texture2D
        fs_out :color, Color

        def main
          color = tex.fetch(uv)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "unsupported call Texture2D.fetch (candidates: sample)"
  end

  def test_vector_instance_methods_validate_arity_and_argument_types
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_in :normal, Vec3
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          normalized = normal.normalize(1.0)
          lit = normal.dot()
          tangent = normal.cross(uv)
          color = Color.rgb(0.0, 0.0, 0.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "Vec3#normalize expects no arguments"
    assert_includes messages, "Vec3#dot expects one Vec3 argument"
    assert_includes messages, "Vec3#cross expects one Vec3 argument"
  end

  def test_shader_helper_methods_reject_multiple_signatures
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          a = adjust(1.0)
          b = adjust(Vec3.new(1.0, 0.0, 0.0))
          color = Color.rgba(a, 0.0, 0.0, 1.0)
        end

        def adjust(value)
          value
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "shader method adjust called with multiple signatures"
  end

  def test_operators_reject_extra_arguments
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          base = 1.0
          sum = base.+(2.0, 3.0)
          lit = base.>(0.0, -1.0)
          pow = base.**(2.0, 3.0)
          color = Color.rgba(sum, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "operator + expects one argument"
    assert_includes messages, "operator > expects one argument"
    assert_includes messages, "operator ** expects one argument"
  end

  def test_float_builtins_reject_bool_arguments
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          value = clamp(true, false, true)
          color = Color.rgb(0.0, 0.0, 0.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "clamp expects 3 compatible arguments"
  end

  def test_suppresses_type_cascade_from_unknown_values
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          value = missing + 1.0
          color = Color.rgb(value, 0.0, 0.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::TypeInference.infer_shader(shader).errors.map(&:message)
    assert_includes messages, "unsupported call self.missing"
    refute messages.any? { |message| message.include?("unsupported operator") }
    refute messages.any? { |message| message.include?("undefined variable value") }
    refute messages.any? { |message| message.include?("Color.rgb") || message.include?("rgb expects") }
    refute messages.any? { |message| message.include?("cannot assign unknown to color") }
  end

  def test_allows_color_hex_literals
    shader = extract_shader(<<~RUBY)
      class GoodFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          color = Color.hex("#ff0080")
        end
      end
    RUBY

    assert_empty Spwgl::Analyzer::SSLValidator.validate(shader)
    assert_empty Spwgl::Analyzer::TypeInference.infer_shader(shader).errors
  end

  def test_vertex_shader_must_assign_gl_position
    shader = extract_shader(<<~RUBY)
      class BadVS < Spwgl::VertexShader
        vs_out :pos, Vec3

        def main
          pos = Vec3.new(0.0, 0.0, 0.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "vertex shader must assign gl_position"
  end

  def test_rejects_unsupported_literal_values_explicitly
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          a = nil
          b = :name
          c = [1.0]
          d = { x: 1.0 }
          e = 1..2
          color = Color.rgba(1.0, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_includes messages, "nil is not representable in SSL"
    assert_includes messages, "symbols are not representable in SSL"
    assert_includes messages, "arrays are not representable in SSL"
    assert_includes messages, "hashes are not representable in SSL"
    assert_includes messages, "ranges are not representable in SSL"
  end

  def test_rejects_return_without_exactly_one_value
    shader = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          return
        end

        def pair
          return 1.0, 2.0
        end
      end
    RUBY

    messages = Spwgl::Analyzer::SSLValidator.validate(shader).map(&:message)
    assert_equal 2, messages.count("shader return must have exactly one value")
  end

  def test_rejects_main_return_outside_single_output_fragment_shader
    multi_output = extract_shader(<<~RUBY)
      class BadFS < Spwgl::FragmentShader
        fs_out :color, Color
        fs_out :normal, Vec3

        def main
          return Color.rgb(1.0, 0.0, 0.0)
        end
      end
    RUBY
    vertex = extract_shader(<<~RUBY)
      class BadVS < Spwgl::VertexShader
        def main
          return Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    multi_messages = Spwgl::Analyzer::SSLValidator.validate(multi_output).map(&:message)
    vertex_messages = Spwgl::Analyzer::SSLValidator.validate(vertex).map(&:message)

    assert_includes multi_messages, "shader main return is only supported for single-output fragment shaders"
    assert_includes vertex_messages, "shader main return is only supported for single-output fragment shaders"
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
