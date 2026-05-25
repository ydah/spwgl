# SPDX-License-Identifier: MIT

class HelloFS < Spwgl::FragmentShader
  fs_in :uv, Vec2
  fs_out :color, Color

  def main
    color = Color.rgba(1.0, 0.0, 0.0, 1.0)
  end
end

