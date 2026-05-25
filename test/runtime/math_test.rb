# SPDX-License-Identifier: MIT

require_relative "../test_helper"
require "spwgl"

class MathTest < Minitest::Test
  def test_vec3_normalize
    value = Vec3.new(1.0, 2.0, 3.0).normalize
    assert_in_delta 1.0, value.length, 0.000001
  end

  def test_vec3_cross
    assert_equal Vec3.new(0.0, 0.0, 1.0), Vec3.new(1.0, 0.0, 0.0).cross(Vec3.new(0.0, 1.0, 0.0))
  end

  def test_vec4_from_vec3
    assert_equal [1.0, 2.0, 3.0, 1.0], Vec4.new(Vec3.new(1.0, 2.0, 3.0), 1.0).to_a
  end

  def test_mat4_identity_times_vec4
    vec = Vec4.new(1.0, 2.0, 3.0, 1.0)
    assert_equal vec, Mat4.identity * vec
  end

  def test_mat4_translation
    translated = Mat4.translation(Vec3.new(2.0, 3.0, 4.0)) * Vec4.new(1.0, 1.0, 1.0, 1.0)
    assert_equal [3.0, 4.0, 5.0, 1.0], translated.to_a
  end

  def test_mat4_inverse
    matrix = Mat4.translation(Vec3.new(2.0, 3.0, 4.0))
    result = matrix.inverse * (matrix * Vec4.new(1.0, 2.0, 3.0, 1.0))
    assert_in_delta 1.0, result.x, 0.000001
    assert_in_delta 2.0, result.y, 0.000001
    assert_in_delta 3.0, result.z, 0.000001
    assert_in_delta 1.0, result.w, 0.000001
  end

  def test_quat_to_mat4
    quat = Quat.from_axis_angle(Vec3.new(0.0, 1.0, 0.0), 0.0)
    assert_equal Mat4.identity.to_a, quat.to_mat4.to_a
  end

  def test_color_hex
    color = Color.hex("#ff0080")
    assert_in_delta 1.0, color.r, 0.000001
    assert_in_delta 0.0, color.g, 0.000001
    assert_in_delta 128.0 / 255.0, color.b, 0.000001
    assert_in_delta 1.0, color.a, 0.000001
  end
end

