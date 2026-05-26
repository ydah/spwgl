# SPDX-License-Identifier: MIT

require_relative "vec"

module Spwgl
  class Color
    attr_accessor :r, :g, :b, :a

    def initialize(r = 0.0, g = 0.0, b = 0.0, a = 1.0)
      if r.is_a?(Vec3)
        @r = r.x
        @g = r.y
        @b = r.z
        @a = g.to_f
      else
        @r = r.to_f
        @g = g.to_f
        @b = b.to_f
        @a = a.to_f
      end
    end

    def self.rgb(r, g, b)
      new(r, g, b, 1.0)
    end

    def self.rgba(r, g, b, a)
      new(r, g, b, a)
    end

    def self.hex(value)
      hex = value.to_s.delete_prefix("#")
      raise ArgumentError, "hex color must be RRGGBB or RRGGBBAA" unless [6, 8].include?(hex.length)
      raise ArgumentError, "hex color contains non-hex digits" unless /\A[0-9a-fA-F]+\z/.match?(hex)

      channels = hex.scan(/../).map { |part| part.to_i(16) / 255.0 }
      channels << 1.0 if channels.length == 3
      new(*channels)
    end

    def clamp
      self.class.new(
        [[@r, 0.0].max, 1.0].min,
        [[@g, 0.0].max, 1.0].min,
        [[@b, 0.0].max, 1.0].min,
        [[@a, 0.0].max, 1.0].min
      )
    end

    def to_linear
      self.class.new(
        srgb_to_linear(@r),
        srgb_to_linear(@g),
        srgb_to_linear(@b),
        @a
      )
    end

    def to_srgb
      self.class.new(
        linear_to_srgb(@r),
        linear_to_srgb(@g),
        linear_to_srgb(@b),
        @a
      )
    end

    def self.white
      rgb(1.0, 1.0, 1.0)
    end

    def self.black
      rgb(0.0, 0.0, 0.0)
    end

    def self.red
      rgb(1.0, 0.0, 0.0)
    end

    def self.green
      rgb(0.0, 1.0, 0.0)
    end

    def self.blue
      rgb(0.0, 0.0, 1.0)
    end

    def rgb
      Vec3.new(@r, @g, @b)
    end

    def rgba
      Vec4.new(@r, @g, @b, @a)
    end

    def ==(other)
      other.is_a?(Color) && to_a == other.to_a
    end

    def to_a
      [@r, @g, @b, @a]
    end

    private

    def srgb_to_linear(value)
      value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
    end

    def linear_to_srgb(value)
      value <= 0.0031308 ? value * 12.92 : 1.055 * (value**(1.0 / 2.4)) - 0.055
    end
  end
end

Color = Spwgl::Color unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Color)
