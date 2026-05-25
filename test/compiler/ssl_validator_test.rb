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
