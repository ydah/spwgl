# SPDX-License-Identifier: MIT

module Spwgl
  class Camera
    attr_accessor :position, :target, :projection

    def initialize(projection:)
      @projection = projection
      @position = Vec3.new(0.0, 0.0, 1.0)
      @target = Vec3.zero
    end

    def self.perspective(fov:, aspect: 16.0 / 9.0, near: 0.1, far: 100.0)
      new(projection: Mat4.perspective(fov, aspect, near, far))
    end

    def look_at(target)
      @target = target
    end

    def view_matrix
      Mat4.look_at(@position, @target)
    end

    def view_projection_matrix
      @projection * view_matrix
    end
  end
end

Camera = Spwgl::Camera unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Camera)
