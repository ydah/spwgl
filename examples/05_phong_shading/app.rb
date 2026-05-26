# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"
require_relative "phong_shader"

class PhongDemo < Spwgl::App
  def setup
    @cube = Mesh.cube
    @material = Material.new(vertex: PhongVS, fragment: PhongFS)
  end

  def draw
    clear(Color.hex("#121722"))
  end
end

Spwgl.run(PhongDemo, width: 960, height: 540, title: "Phong Shading", msaa: true)
