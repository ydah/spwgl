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

  def test_mat4_rotation_convention
    rotated = Mat4.rotation_z(Math::PI / 2.0) * Vec4.new(1.0, 0.0, 0.0, 1.0)

    assert_array_in_delta [0.0, 1.0, 0.0, 1.0], rotated.to_a
  end

  def test_mat4_projection_and_view_convention
    projected = Mat4.perspective(90.0, 1.0, 1.0, 10.0) * Vec4.new(0.0, 0.0, -5.0, 1.0)
    viewed = Mat4.look_at(Vec3.new(0.0, 0.0, 5.0), Vec3.new(0.0, 0.0, 0.0)) * Vec4.new(0.0, 0.0, 0.0, 1.0)

    assert_array_in_delta [0.0, 0.0, 35.0 / 9.0, 5.0], projected.to_a
    assert_array_in_delta [0.0, 0.0, -5.0, 1.0], viewed.to_a
  end

  def test_mat4_inverse
    matrix = Mat4.translation(Vec3.new(2.0, 3.0, 4.0))
    result = matrix.inverse * (matrix * Vec4.new(1.0, 2.0, 3.0, 1.0))
    assert_in_delta 1.0, result.x, 0.000001
    assert_in_delta 2.0, result.y, 0.000001
    assert_in_delta 3.0, result.z, 0.000001
    assert_in_delta 1.0, result.w, 0.000001
  end

  def test_mat4_inverse_rejects_singular_matrix
    error = assert_raises(ZeroDivisionError) { Mat4.new.inverse }

    assert_equal "matrix is not invertible", error.message
  end

  def test_quat_to_mat4
    quat = Quat.from_axis_angle(Vec3.new(0.0, 1.0, 0.0), 0.0)
    assert_equal Mat4.identity.to_a, quat.to_mat4.to_a
  end

  def test_quat_slerp
    halfway = Quat.slerp(Quat.identity, Quat.from_axis_angle(Vec3.new(0.0, 1.0, 0.0), Math::PI), 0.5)
    rotated = halfway.to_mat4 * Vec4.new(0.0, 0.0, 1.0, 1.0)

    assert_array_in_delta [1.0, 0.0, 0.0, 1.0], rotated.to_a
  end

  def test_quat_slerp_handles_same_orientation
    result = Quat.slerp(Quat.identity, Quat.identity, 0.5)

    assert_array_in_delta Quat.identity.to_a, result.to_a
  end

  def test_quat_slerp_uses_shortest_path_for_negated_quaternion
    result = Quat.slerp(Quat.identity, Quat.new(0.0, 0.0, 0.0, -1.0), 0.5)

    assert_array_in_delta Quat.identity.to_a, result.to_a
  end

  def test_color_hex
    color = Color.hex("#ff0080")
    assert_in_delta 1.0, color.r, 0.000001
    assert_in_delta 0.0, color.g, 0.000001
    assert_in_delta 128.0 / 255.0, color.b, 0.000001
    assert_in_delta 1.0, color.a, 0.000001
  end

  def test_color_hex_rejects_non_hex_digits
    error = assert_raises(ArgumentError) { Color.hex("#xx0080") }

    assert_equal "hex color contains non-hex digits", error.message
  end

  def test_color_hex_rejects_invalid_length
    error = assert_raises(ArgumentError) { Color.hex("#fff") }

    assert_equal "hex color must be RRGGBB or RRGGBBAA", error.message
  end

  def test_color_clamp
    assert_equal [1.0, 0.0, 0.5, 1.0], Color.rgba(2.0, -1.0, 0.5, 4.0).clamp.to_a
  end

  def test_color_srgb_linear_conversion
    linear = Color.rgba(0.5, 0.25, 0.0, 0.75).to_linear
    assert_in_delta 0.214041, linear.r, 0.000001
    assert_in_delta 0.050876, linear.g, 0.000001
    assert_in_delta 0.0, linear.b, 0.000001
    assert_in_delta 0.75, linear.a, 0.000001

    round_trip = linear.to_srgb
    assert_in_delta 0.5, round_trip.r, 0.000001
    assert_in_delta 0.25, round_trip.g, 0.000001
    assert_in_delta 0.0, round_trip.b, 0.000001
    assert_in_delta 0.75, round_trip.a, 0.000001
  end

  def test_vec_multiplication_type_errors_are_clear
    assert_equal "Vec2 multiplication expects Numeric or Vec2", assert_raises(TypeError) { Vec2.new(1, 2) * "x" }.message
    assert_equal "Vec3 multiplication expects Numeric or Vec3", assert_raises(TypeError) { Vec3.new(1, 2, 3) * "x" }.message
    assert_equal "Vec4 multiplication expects Numeric or Vec4", assert_raises(TypeError) { Vec4.new(1, 2, 3, 4) * "x" }.message
  end

  def test_vec_division_type_errors_are_clear
    assert_equal "Vec2 division expects Numeric", assert_raises(TypeError) { Vec2.new(1, 2) / "x" }.message
    assert_equal "Vec3 division expects Numeric", assert_raises(TypeError) { Vec3.new(1, 2, 3) / "x" }.message
    assert_equal "Vec4 division expects Numeric", assert_raises(TypeError) { Vec4.new(1, 2, 3, 4) / "x" }.message
  end
end
