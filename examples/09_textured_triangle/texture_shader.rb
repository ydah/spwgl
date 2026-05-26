# SPDX-License-Identifier: MIT

class TextureVS < Spwgl::VertexShader
  vs_in :position, Vec3

  def main
    gl_position = Vec4.new(position, 1.0)
  end
end

class TextureFS < Spwgl::FragmentShader
  uniform :tex, Texture2D
  fs_out :color, Color

  def main
    color = tex.sample(Vec2.new(0.5, 0.5))
  end
end
