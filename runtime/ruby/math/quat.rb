# SPDX-License-Identifier: MIT

require_relative "vec"
require_relative "mat"

module Spwgl
  class Quat
    attr_accessor :x, :y, :z, :w

    def initialize(x = 0.0, y = 0.0, z = 0.0, w = 1.0)
      @x = x.to_f
      @y = y.to_f
      @z = z.to_f
      @w = w.to_f
    end

    def self.identity
      new(0.0, 0.0, 0.0, 1.0)
    end

    def self.from_axis_angle(axis, rad)
      half = rad / 2.0
      s = ::Math.sin(half)
      n = axis.normalize
      new(n.x * s, n.y * s, n.z * s, ::Math.cos(half))
    end

    def *(other)
      Quat.new(
        @w * other.x + @x * other.w + @y * other.z - @z * other.y,
        @w * other.y - @x * other.z + @y * other.w + @z * other.x,
        @w * other.z + @x * other.y - @y * other.x + @z * other.w,
        @w * other.w - @x * other.x - @y * other.y - @z * other.z
      )
    end

    def normalize
      len = ::Math.sqrt(@x * @x + @y * @y + @z * @z + @w * @w)
      return Quat.identity if len <= MathSupport::EPSILON

      Quat.new(@x / len, @y / len, @z / len, @w / len)
    end

    def to_mat4
      q = normalize
      xx = q.x * q.x
      yy = q.y * q.y
      zz = q.z * q.z
      xy = q.x * q.y
      xz = q.x * q.z
      yz = q.y * q.z
      wx = q.w * q.x
      wy = q.w * q.y
      wz = q.w * q.z
      Mat4.new([
        1.0 - 2.0 * (yy + zz), 2.0 * (xy - wz), 2.0 * (xz + wy), 0.0,
        2.0 * (xy + wz), 1.0 - 2.0 * (xx + zz), 2.0 * (yz - wx), 0.0,
        2.0 * (xz - wy), 2.0 * (yz + wx), 1.0 - 2.0 * (xx + yy), 0.0,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.slerp(a, b, t)
      cos_half = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
      if cos_half < 0.0
        b = Quat.new(-b.x, -b.y, -b.z, -b.w)
        cos_half = -cos_half
      end
      return lerp(a, b, t).normalize if cos_half > 0.9995

      half = ::Math.acos(cos_half)
      sin_half = ::Math.sqrt(1.0 - cos_half * cos_half)
      ratio_a = ::Math.sin((1.0 - t) * half) / sin_half
      ratio_b = ::Math.sin(t * half) / sin_half
      Quat.new(
        a.x * ratio_a + b.x * ratio_b,
        a.y * ratio_a + b.y * ratio_b,
        a.z * ratio_a + b.z * ratio_b,
        a.w * ratio_a + b.w * ratio_b
      )
    end

    def self.lerp(a, b, t)
      Quat.new(
        a.x + (b.x - a.x) * t,
        a.y + (b.y - a.y) * t,
        a.z + (b.z - a.z) * t,
        a.w + (b.w - a.w) * t
      )
    end

    def to_a
      [@x, @y, @z, @w]
    end
  end
end

Quat = Spwgl::Quat unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Quat)
