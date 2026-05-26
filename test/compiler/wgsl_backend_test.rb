# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "frontend/parser"
require "frontend/shader_extractor"
require "codegen/wgsl_backend"

class WGSLBackendTest < Minitest::Test
  def test_generates_fragment_shader
    wgsl = compile(<<~RUBY)
      class HelloFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          color = Color.rgba(1.0, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "@fragment"
    assert_includes wgsl, "fn hello_fs_main(@location(0) uv: vec2<f32>) -> @location(0) vec4<f32>"
    assert_includes wgsl, "// source: shader.rb:6"
    assert_includes wgsl, "return vec4<f32>(1.0, 0.0, 0.0, 1.0);"
  end

  def test_generates_single_fragment_output_return
    wgsl = compile(<<~RUBY)
      class ReturnFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          return Color.rgb(1.0, 0.0, 0.0)
        end
      end
    RUBY

    assert_includes wgsl, "return vec4<f32>(1.0, 0.0, 0.0, 1.0);"
    refute_includes wgsl, "shader output color is never assigned"
  end

  def test_generates_vertex_shader_with_position
    wgsl = compile(<<~RUBY)
      class QuadVS < Spwgl::VertexShader
        vs_in :position, Vec3
        vs_out :v_pos, Vec3

        def main
          v_pos = position
          gl_position = Vec4.new(position, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "@vertex"
    assert_includes wgsl, "struct QuadVS_Out"
    assert_includes wgsl, "@builtin(position) position: vec4<f32>"
    assert_includes wgsl, "out.v_pos = position;"
    assert_includes wgsl, "out.position = vec4<f32>(position, 1.0);"
  end

  def test_generates_texture_sample
    wgsl = compile(<<~RUBY)
      class TextureFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        uniform :tex, Texture2D
        fs_out :color, Color

        def main
          color = tex.sample(uv)
        end
      end
    RUBY

    assert_includes wgsl, "@group(1) @binding(16) var tex: texture_2d<f32>"
    assert_includes wgsl, "@group(1) @binding(17) var tex_sampler: sampler"
    assert_includes wgsl, "return textureSample(tex, tex_sampler, uv);"
  end

  def test_generates_numeric_uniform_struct
    wgsl = compile(<<~RUBY)
      class TimeFS < Spwgl::FragmentShader
        uniform :time, Float
        fs_out :color, Color

        def main
          pulse = Float.max(time, 0.0)
          color = Color.rgba(pulse, 0.0, 1.0, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "struct TimeFS_Uniforms"
    assert_includes wgsl, "@group(1) @binding(16) var<uniform> time_fs_uniforms"
    assert_includes wgsl, "let pulse = max(time_fs_uniforms.time, 0.0);"
  end

  def test_generates_vertex_transform_uniform
    wgsl = compile(<<~RUBY)
      class TransformVS < Spwgl::VertexShader
        vs_in :position, Vec3
        uniform :mvp, Mat4

        def main
          gl_position = mvp * Vec4.new(position, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "mvp: mat4x4<f32>"
    assert_includes wgsl, "@group(1) @binding(0) var<uniform> transform_vs_uniforms"
    assert_includes wgsl, "out.position = (transform_vs_uniforms.mvp * vec4<f32>(position, 1.0));"
  end

  def test_generates_swizzle
    wgsl = compile(<<~RUBY)
      class SwizzleFS < Spwgl::FragmentShader
        fs_in :tint, Color
        fs_out :color, Color

        def main
          rgb = tint.rgb
          color = Color.rgba(rgb.x, rgb.y, rgb.z, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "let rgb = tint.rgb;"
    assert_includes wgsl, "return vec4<f32>(rgb.x, rgb.y, rgb.z, 1.0);"
  end

  def test_generates_vec4_rgba_swizzle
    wgsl = compile(<<~RUBY)
      class Vec4SwizzleFS < Spwgl::FragmentShader
        fs_in :tint, Vec4
        fs_out :color, Color

        def main
          color = tint.rgba
        end
      end
    RUBY

    assert_includes wgsl, "return tint.rgba;"
  end

  def test_generates_pow
    wgsl = compile(<<~RUBY)
      class PowFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          v = uv.x ** 2.2
          color = Color.rgba(v, v, v, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "let v = pow(uv.x, 2.2);"
  end

  def test_generates_pow_float_promotions
    wgsl = compile(<<~RUBY)
      class PowPromotionFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          count = 2
          v = count ** 3
          color = Color.rgb(v, v, v)
        end
      end
    RUBY

    assert_includes wgsl, "let v = pow(f32(count), 3.0);"
  end

  def test_generates_vector_operator
    wgsl = compile(<<~RUBY)
      class VecOpFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          scaled = uv * 2.0
          squared = scaled * uv
          inverted = -squared
          color = Color.rgba(inverted.x, inverted.y, 0.0, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "let scaled = (uv * 2.0);"
    assert_includes wgsl, "let squared = (scaled * uv);"
    assert_includes wgsl, "let inverted = (-squared);"
  end

  def test_generates_float_promotions_for_int_literals_and_locals
    wgsl = compile(<<~RUBY)
      class IntPromotionFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          count = 1
          total = count + 2
          ratio = count / 2
          scaled = uv * count
          pulse = count + 2.0
          color = Color.rgb(total, ratio, scaled.x)
        end
      end
    RUBY

    assert_includes wgsl, "let count = 1;"
    assert_includes wgsl, "let total = (count + 2);"
    assert_includes wgsl, "let ratio = (f32(count) / 2.0);"
    assert_includes wgsl, "let scaled = (uv * f32(count));"
    assert_includes wgsl, "let pulse = (f32(count) + 2.0);"
    assert_includes wgsl, "return vec4<f32>(f32(total), ratio, scaled.x, 1.0);"
  end

  def test_generates_phong_like_fragment
    wgsl = compile(<<~RUBY)
      class LightFS < Spwgl::FragmentShader
        fs_in :normal, Vec3
        uniform :light_dir, Vec3
        fs_out :color, Color

        def main
          n = normal.normalize
          l = light_dir.normalize
          d = Float.max(n.dot(l), 0.0)
          color = Color.rgba(d, d, d, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "let l = normalize(light_fs_uniforms.light_dir);"
    assert_includes wgsl, "let d = max(dot(n, l), 0.0);"
  end

  def test_generates_matrix_constructors
    wgsl = compile(<<~RUBY)
      class MatrixCtorFS < Spwgl::FragmentShader
        fs_in :normal, Vec3
        fs_out :color, Color

        def main
          m = Mat3.new(
            1.0, 2.0, 3.0,
            4.0, 5.0, 6.0,
            7.0, 8.0, 9.0
          )
          m4 = Mat4.new(
            1.0, 0.0, 0.0, 2.0,
            0.0, 1.0, 0.0, 3.0,
            0.0, 0.0, 1.0, 4.0,
            0.0, 0.0, 0.0, 1.0
          )
          transformed = m * normal
          position = m4 * Vec4.new(normal, 1.0)
          color = Color.rgba(transformed.x, transformed.y, transformed.z, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "let m = mat3x3<f32>(1.0, 4.0, 7.0, 2.0, 5.0, 8.0, 3.0, 6.0, 9.0);"
    assert_includes wgsl, "let m4 = mat4x4<f32>(1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 2.0, 3.0, 4.0, 1.0);"
    assert_includes wgsl, "let transformed = (m * normal);"
    assert_includes wgsl, "let position = (m4 * vec4<f32>(normal, 1.0));"
  end

  def test_generates_float_clamp
    wgsl = compile(<<~RUBY)
      class ClampFS < Spwgl::FragmentShader
        uniform :time, Float
        fs_out :color, Color

        def main
          pulse = Float.clamp(time, 0.0, 1.0)
          color = Color.rgba(pulse, pulse, pulse, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "let pulse = clamp(clamp_fs_uniforms.time, 0.0, 1.0);"
  end

  def test_generates_float_builtin_promotions
    wgsl = compile(<<~RUBY)
      class FloatBuiltinPromotionFS < Spwgl::FragmentShader
        uniform :time, Float
        fs_out :color, Color

        def main
          count = 1
          wave = sin(count)
          hi = Float.max(count, time)
          lo = Float.min(0, time)
          clipped = clamp(1.0, 0, 2)
          color = Color.rgb(hi, lo, clipped)
        end
      end
    RUBY

    assert_includes wgsl, "let wave = sin(f32(count));"
    assert_includes wgsl, "let hi = max(f32(count), float_builtin_promotion_fs_uniforms.time);"
    assert_includes wgsl, "let lo = min(0.0, float_builtin_promotion_fs_uniforms.time);"
    assert_includes wgsl, "let clipped = clamp(1.0, 0.0, 2.0);"
  end

  def test_generates_multiple_fragment_outputs
    wgsl = compile(<<~RUBY)
      class MultiOutFS < Spwgl::FragmentShader
        fs_out :color, Color
        fs_out :bright, Color

        def main
          color = Color.rgba(0.2, 0.3, 0.4, 1.0)
          bright = Color.rgba(0.0, 0.0, 0.0, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "struct MultiOutFS_Out"
    assert_includes wgsl, "@location(1) bright: vec4<f32>"
    assert_includes wgsl, "out.bright = vec4<f32>(0.0, 0.0, 0.0, 1.0);"
  end

  def test_generates_user_shader_function
    wgsl = compile(<<~RUBY)
      class HelperFS < Spwgl::FragmentShader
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

    assert_includes wgsl, "fn helper_fs_gamma_correct(c: vec3<f32>) -> vec3<f32>"
    assert_includes wgsl, "return vec3<f32>(pow(c.x, 2.2), pow(c.y, 2.2), pow(c.z, 2.2));"
    assert_includes wgsl, "let adjusted = helper_fs_gamma_correct(normal);"
  end

  def test_mangles_reserved_wgsl_identifiers
    wgsl = compile(<<~RUBY)
      class ReservedFS < Spwgl::FragmentShader
        uniform :var, Float
        fs_out :fn, Color

        def main
          let = var
          fn = Color.rgba(let, let, let, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "var_spwgl: f32"
    assert_includes wgsl, "fn_spwgl: vec4<f32>"
    assert_includes wgsl, "let let_spwgl = reserved_fs_uniforms.var_spwgl;"
    assert_includes wgsl, "return vec4<f32>(let_spwgl, let_spwgl, let_spwgl, 1.0);"
  end

  def test_generates_color_hex_literal
    wgsl = compile(<<~RUBY)
      class HexFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          color = Color.hex("#ff0080")
        end
      end
    RUBY

    assert_includes wgsl, "return vec4<f32>(1.0, 0.0, 0.5019607843137255, 1.0);"
  end

  def test_generates_if_comparison_and_boolean_operators
    wgsl = compile(<<~RUBY)
      class BranchFS < Spwgl::FragmentShader
        uniform :time, Float
        fs_out :color, Color

        def main
          if time > 1.0 && !(time > 3.0)
            color = Color.rgb(1, 0, 0)
          else
            color = Color.rgb(0, 0, 1)
          end
        end
      end
    RUBY

    assert_includes wgsl, "if (((branch_fs_uniforms.time > 1.0) && (!((branch_fs_uniforms.time > 3.0))))) {"
    assert_includes wgsl, "return vec4<f32>(1.0, 0.0, 0.0, 1.0);"
    assert_includes wgsl, "return vec4<f32>(0.0, 0.0, 1.0, 1.0);"
  end

  def test_generates_var_for_reassigned_locals
    wgsl = compile(<<~RUBY)
      class ReassignFS < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          pulse = 0.0
          pulse = 1.0
          color = Color.rgba(pulse, pulse, pulse, 1.0)
        end
      end
    RUBY

    assert_includes wgsl, "var pulse = 0.0;"
    assert_includes wgsl, "pulse = 1.0;"
  end

  def test_rejects_unsupported_expression_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out :color, Color

          def main
            color = [1.0, 0.0, 0.0]
          end
        end
      RUBY
    end

    assert_includes error.message, "unsupported expression ArrayNode"
  end

  def test_rejects_shader_without_main_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out :color, Color
        end
      RUBY
    end

    assert_includes error.message, "shader BadFS must define main"
  end

  def test_rejects_malformed_declarations_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out "color", Color

          def main
            color = Color.rgb(1.0, 0.0, 0.0)
          end
        end
      RUBY
    end

    assert_includes error.message, "fs_out declaration must have symbol name and type"
  end

  def test_rejects_unknown_declaration_types_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out :color, MissingType

          def main
            color = Color.rgb(1.0, 0.0, 0.0)
          end
        end
      RUBY
    end

    assert_includes error.message, "unknown shader type MissingType"
  end

  def test_rejects_main_arguments_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out :color, Color

          def main(value)
            color = Color.rgb(value, 0.0, 0.0)
          end
        end
      RUBY
    end

    assert_includes error.message, "shader main must not take arguments"
  end

  def test_rejects_stage_mismatch_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          vs_in :position, Vec3
          fs_out :color, Color

          def main
            color = Color.rgb(1.0, 0.0, 0.0)
          end
        end
      RUBY
    end

    assert_includes error.message, "vs_in is not valid in fragment shader"
  end

  def test_rejects_duplicate_declarations_before_generating_wgsl
    error = assert_raises(Spwgl::Codegen::WGSLBackend::UnsupportedExpressionError) do
      compile(<<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out :color, Color
          uniform :color, Float

          def main
            color = Color.rgb(1.0, 0.0, 0.0)
          end
        end
      RUBY
    end

    assert_includes error.message, "duplicate declaration color"
  end

  private

  def compile(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "shader.rb")
      File.write(path, source)
      program = Spwgl::Frontend::Parser.parse(path)
      shaders = Spwgl::Frontend::ShaderExtractor.extract(program).shaders
      return Spwgl::Codegen::WGSLBackend.generate(shaders)
    end
  end
end
