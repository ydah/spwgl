# SPDX-License-Identifier: MIT

class PhongVS < Spwgl::VertexShader
  vs_in :position, Vec3
  vs_in :normal, Vec3
  vs_out :v_normal, Vec3

  def main
    v_normal = normal
    gl_position = Vec4.new(position, 1.0)
  end
end

class PhongFS < Spwgl::FragmentShader
  fs_in :v_normal, Vec3
  fs_out :color, Color

  def main
    n = v_normal.normalize
    light = Vec3.new(-0.45, 0.7, 0.55).normalize
    diffuse = Float.max(n.dot(light), 0.0)
    color = Color.rgba(diffuse, diffuse, diffuse, 1.0)
  end
end

