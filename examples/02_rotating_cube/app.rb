# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class RotatingCube < Spwgl::App
  def setup
    @cube = Mesh.cube
  end

  def draw
    clear(Color.hex("#181820"))
  end
end

Spwgl.run(RotatingCube, width: 960, height: 540, title: "Rotating Cube")

