# SPDX-License-Identifier: MIT

module Spwgl
  module MathSupport
    EPSILON = 1.0e-12

    def self.scalar?(value)
      value.is_a?(Numeric)
    end
  end

  class Vec2
    attr_accessor :x, :y

    def initialize(x = 0.0, y = 0.0)
      @x = x.to_f
      @y = y.to_f
    end

    def self.zero
      new(0.0, 0.0)
    end

    def +(other)
      Vec2.new(@x + other.x, @y + other.y)
    end

    def -(other)
      Vec2.new(@x - other.x, @y - other.y)
    end

    def *(other)
      return Vec2.new(@x * other, @y * other) if MathSupport.scalar?(other)
      raise TypeError, "Vec2 multiplication expects Numeric or Vec2" unless other.is_a?(Vec2)

      Vec2.new(@x * other.x, @y * other.y)
    end

    def /(scalar)
      raise TypeError, "Vec2 division expects Numeric" unless MathSupport.scalar?(scalar)

      Vec2.new(@x / scalar, @y / scalar)
    end

    def ==(other)
      other.is_a?(Vec2) && @x == other.x && @y == other.y
    end

    def dot(other)
      @x * other.x + @y * other.y
    end

    def length_squared
      dot(self)
    end

    def length
      ::Math.sqrt(length_squared)
    end

    def normalize
      len = length
      return Vec2.zero if len <= MathSupport::EPSILON

      self / len
    end

    def lerp(other, t)
      self + ((other - self) * t)
    end

    def to_a
      [@x, @y]
    end
  end

  class Vec3
    attr_accessor :x, :y, :z

    def initialize(x = 0.0, y = 0.0, z = 0.0)
      @x = x.to_f
      @y = y.to_f
      @z = z.to_f
    end

    def self.zero
      new(0.0, 0.0, 0.0)
    end

    def +(other)
      Vec3.new(@x + other.x, @y + other.y, @z + other.z)
    end

    def -(other)
      Vec3.new(@x - other.x, @y - other.y, @z - other.z)
    end

    def *(other)
      return Vec3.new(@x * other, @y * other, @z * other) if MathSupport.scalar?(other)
      raise TypeError, "Vec3 multiplication expects Numeric or Vec3" unless other.is_a?(Vec3)

      Vec3.new(@x * other.x, @y * other.y, @z * other.z)
    end

    def /(scalar)
      raise TypeError, "Vec3 division expects Numeric" unless MathSupport.scalar?(scalar)

      Vec3.new(@x / scalar, @y / scalar, @z / scalar)
    end

    def ==(other)
      other.is_a?(Vec3) && @x == other.x && @y == other.y && @z == other.z
    end

    def dot(other)
      @x * other.x + @y * other.y + @z * other.z
    end

    def cross(other)
      Vec3.new(
        @y * other.z - @z * other.y,
        @z * other.x - @x * other.z,
        @x * other.y - @y * other.x
      )
    end

    def length_squared
      dot(self)
    end

    def length
      ::Math.sqrt(length_squared)
    end

    def normalize
      len = length
      return Vec3.zero if len <= MathSupport::EPSILON

      self / len
    end

    def lerp(other, t)
      self + ((other - self) * t)
    end

    def to_a
      [@x, @y, @z]
    end
  end

  class Vec4
    attr_accessor :x, :y, :z, :w

    def initialize(x = 0.0, y = 0.0, z = 0.0, w = 0.0)
      if x.is_a?(Vec3)
        @x = x.x
        @y = x.y
        @z = x.z
        @w = y.to_f
      else
        @x = x.to_f
        @y = y.to_f
        @z = z.to_f
        @w = w.to_f
      end
    end

    def self.zero
      new(0.0, 0.0, 0.0, 0.0)
    end

    def +(other)
      Vec4.new(@x + other.x, @y + other.y, @z + other.z, @w + other.w)
    end

    def -(other)
      Vec4.new(@x - other.x, @y - other.y, @z - other.z, @w - other.w)
    end

    def *(other)
      return Vec4.new(@x * other, @y * other, @z * other, @w * other) if MathSupport.scalar?(other)
      raise TypeError, "Vec4 multiplication expects Numeric or Vec4" unless other.is_a?(Vec4)

      Vec4.new(@x * other.x, @y * other.y, @z * other.z, @w * other.w)
    end

    def /(scalar)
      raise TypeError, "Vec4 division expects Numeric" unless MathSupport.scalar?(scalar)

      Vec4.new(@x / scalar, @y / scalar, @z / scalar, @w / scalar)
    end

    def ==(other)
      other.is_a?(Vec4) && @x == other.x && @y == other.y && @z == other.z && @w == other.w
    end

    def dot(other)
      @x * other.x + @y * other.y + @z * other.z + @w * other.w
    end

    def xyz
      Vec3.new(@x, @y, @z)
    end

    def length_squared
      dot(self)
    end

    def length
      ::Math.sqrt(length_squared)
    end

    def normalize
      len = length
      return Vec4.zero if len <= MathSupport::EPSILON

      self / len
    end

    def lerp(other, t)
      self + ((other - self) * t)
    end

    def to_a
      [@x, @y, @z, @w]
    end
  end
end

Vec2 = Spwgl::Vec2 unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Vec2)
Vec3 = Spwgl::Vec3 unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Vec3)
Vec4 = Spwgl::Vec4 unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Vec4)
