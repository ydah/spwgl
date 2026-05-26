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
      validate_vertices!(positions, indices, normals, uvs)
      new(positions: positions, indices: indices, normals: normals, uvs: uvs)
    end

    def self.cube
      faces = [
        [[-1, -1, 1], [1, -1, 1], [1, 1, 1], [-1, 1, 1], [0, 0, 1]],
        [[1, -1, -1], [-1, -1, -1], [-1, 1, -1], [1, 1, -1], [0, 0, -1]],
        [[-1, 1, 1], [1, 1, 1], [1, 1, -1], [-1, 1, -1], [0, 1, 0]],
        [[-1, -1, -1], [1, -1, -1], [1, -1, 1], [-1, -1, 1], [0, -1, 0]],
        [[1, -1, 1], [1, -1, -1], [1, 1, -1], [1, 1, 1], [1, 0, 0]],
        [[-1, -1, -1], [-1, -1, 1], [-1, 1, 1], [-1, 1, -1], [-1, 0, 0]]
      ]
      uv = [Vec2.new(0.0, 0.0), Vec2.new(1.0, 0.0), Vec2.new(1.0, 1.0), Vec2.new(0.0, 1.0)]
      positions = []
      normals = []
      uvs = []
      indices = []

      faces.each_with_index do |face, face_index|
        normal = Vec3.new(*face[4])
        base = face_index * 4
        face[0...4].each_with_index do |position, index|
          positions << Vec3.new(*position)
          normals << normal
          uvs << uv[index]
        end
        indices.concat([base, base + 1, base + 2, base, base + 2, base + 3])
      end

      new(positions: positions, indices: indices, normals: normals, uvs: uvs)
    end

    def self.validate_vertices!(positions, indices, normals, uvs)
      raise ArgumentError, "positions must be an Array" unless positions.is_a?(Array)
      raise ArgumentError, "indices must be an Array" unless indices.is_a?(Array)
      raise ArgumentError, "normals must be an Array" unless normals.is_a?(Array)
      raise ArgumentError, "uvs must be an Array" unless uvs.is_a?(Array)
      raise ArgumentError, "positions must not be empty" if positions.empty?
      raise ArgumentError, "indices must contain integers" unless indices.all? { |index| index.is_a?(Integer) }
      raise ArgumentError, "indices length must be a multiple of 3" unless (indices.length % 3).zero?
      raise ArgumentError, "indices reference missing positions" if indices.any? { |index| index.negative? || index >= positions.length }
      raise ArgumentError, "normals length must match positions" unless normals.empty? || normals.length == positions.length
      raise ArgumentError, "uvs length must match positions" unless uvs.empty? || uvs.length == positions.length
    end
  end
end

Mesh = Spwgl::Mesh unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Mesh)
