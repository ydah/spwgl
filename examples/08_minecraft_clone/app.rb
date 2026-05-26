# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class VoxelDemo < Spwgl::App
  def draw
    clear(Color.hex("#87a9d8"))
  end
end

Spwgl.run(VoxelDemo, width: 960, height: 540, title: "Voxel Demo", kind: "voxels")
