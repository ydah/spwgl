# SPDX-License-Identifier: MIT

module Spwgl
  class Sprite
    attr_accessor :texture, :position, :rotation

    def initialize(texture:, position: Vec2.zero, rotation: 0.0)
      @texture = texture
      @position = position
      @rotation = rotation
    end
  end
end

Sprite = Spwgl::Sprite unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Sprite)
