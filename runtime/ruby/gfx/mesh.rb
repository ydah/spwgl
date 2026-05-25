# SPDX-License-Identifier: MIT

module Spwgl
  class Mesh
    attr_accessor :positions, :indices, :normals, :uvs, :rotation

    def initialize(positions:, indices:, normals: [], uvs: [])
      @positions = positions
      @indices = indices
      @normals = normals
      @uvs = uvs
      @rotation = Quat.identity
    end

    def self.from_vertices(positions:, indices:, normals: [], uvs: [])
      new(positions: positions, indices: indices, normals: normals, uvs: uvs)
    end

    def self.cube
      p = [
        Vec3.new(-1.0, -1.0, -1.0), Vec3.new(1.0, -1.0, -1.0),
        Vec3.new(1.0, 1.0, -1.0), Vec3.new(-1.0, 1.0, -1.0),
        Vec3.new(-1.0, -1.0, 1.0), Vec3.new(1.0, -1.0, 1.0),
        Vec3.new(1.0, 1.0, 1.0), Vec3.new(-1.0, 1.0, 1.0)
      ]
      i = [0, 1, 2, 2, 3, 0, 4, 6, 5, 6, 4, 7, 0, 4, 5, 5, 1, 0, 3, 2, 6, 6, 7, 3, 1, 5, 6, 6, 2, 1, 0, 3, 7, 7, 4, 0]
      new(positions: p, indices: i)
    end
  end
end

Mesh = Spwgl::Mesh unless Object.const_defined?(:Mesh)

