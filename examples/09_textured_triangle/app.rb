# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"
require_relative "texture_shader"

class TexturedTriangle < Spwgl::App
  def setup
    @mesh = Mesh.from_vertices(
      positions: [
        Vec3.new(-0.7, -0.6, 0.0),
        Vec3.new(0.7, -0.6, 0.0),
        Vec3.new(0.0, 0.7, 0.0)
      ],
      indices: [0, 1, 2]
    )
    @material = Material.new(vertex: TextureVS, fragment: TextureFS)
    @material[:tex] = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgOJP2HwAENAIyRC1dqwAAAABJRU5ErkJggg=="
  end

  def draw
    clear(Color.hex("#101018"))
  end
end

Spwgl.run(TexturedTriangle, width: 640, height: 480, title: "Textured Triangle")
