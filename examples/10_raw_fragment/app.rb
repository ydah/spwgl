# SPDX-License-Identifier: MIT

require_relative "../../runtime/ruby/spwgl"

class RawVS < Spwgl::VertexShader
  vs_in :position, Vec3

  def main
    gl_position = Vec4.new(position, 1.0)
  end
end

class RawFragmentDemo < Spwgl::App
  def setup
    @mesh = Mesh.from_vertices(
      positions: [
        Vec3.new(-0.75, -0.65, 0.0),
        Vec3.new(0.75, -0.65, 0.0),
        Vec3.new(0.0, 0.75, 0.0)
      ],
      indices: [0, 1, 2]
    )
    @material = Material.new(
      vertex: RawVS,
      fragment_raw: <<~WGSL
        @fragment
        fn fs_main() -> @location(0) vec4<f32> {
          return vec4<f32>(1.0, 0.45, 0.05, 1.0);
        }
      WGSL
    )
  end

  def draw
    clear(Color.hex("#101018"))
  end
end

Spwgl.run(RawFragmentDemo, width: 640, height: 480, title: "Raw Fragment")
