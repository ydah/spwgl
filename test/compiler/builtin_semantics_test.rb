# SPDX-License-Identifier: MIT

require_relative "../test_helper"
require "analyzer/builtin_types"

class BuiltinSemanticsTest < Minitest::Test
  def test_class_functions_describe_type_and_wgsl_forms
    vec4 = Spwgl::Analyzer::Builtins.class_function("Vec4", :new)
    color_hex = Spwgl::Analyzer::Builtins.class_function("Color", :hex)

    assert_equal "Vec4", Spwgl::Analyzer::Builtins.call_result(vec4, %w[Vec3 Int])
    assert_equal :constructor, vec4.fetch(:wgsl)
    assert_equal "vec4<f32>", vec4.fetch(:wgsl_name)

    assert_equal "Color", Spwgl::Analyzer::Builtins.call_result(color_hex, %w[String])
    assert_equal :color_hex, color_hex.fetch(:wgsl)
  end

  def test_global_functions_describe_type_and_wgsl_forms
    clamp = Spwgl::Analyzer::Builtins.global_function(:clamp)
    length = Spwgl::Analyzer::Builtins.global_function(:length)

    assert_equal "Float", Spwgl::Analyzer::Builtins.call_result(clamp, %w[Int Float Int])
    assert_equal :function, clamp.fetch(:wgsl)
    assert_equal "clamp", clamp.fetch(:wgsl_name)

    assert_equal "Float", Spwgl::Analyzer::Builtins.call_result(length, %w[Vec3])
    assert_nil Spwgl::Analyzer::Builtins.call_result(length, %w[Float])
  end

  def test_instance_methods_and_swizzles_share_candidates
    normalize = Spwgl::Analyzer::Builtins.instance_method("Vec3", :normalize)
    sample = Spwgl::Analyzer::Builtins.instance_method("Texture2D", :sample)

    assert_equal "Vec3", Spwgl::Analyzer::Builtins.call_result(normalize, [])
    assert_equal :receiver_function, normalize.fetch(:wgsl)
    assert_equal "Color", Spwgl::Analyzer::Builtins.call_result(sample, %w[Vec2])
    assert_equal :texture_sample, sample.fetch(:wgsl)

    assert_equal "Vec3", Spwgl::Analyzer::Builtins.swizzle_result("Color", :rgb)
    assert_includes Spwgl::Analyzer::Builtins.candidate_suffix("Texture2D"), "sample"
  end
end
