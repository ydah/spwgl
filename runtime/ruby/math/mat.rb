# SPDX-License-Identifier: MIT

require_relative "vec"

module Spwgl
  class Mat3
    attr_reader :m

    def initialize(values = nil)
      @m = values ? values.map(&:to_f) : Array.new(9, 0.0)
      raise ArgumentError, "Mat3 requires 9 values" unless @m.length == 9
    end

    def self.identity
      new([1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0])
    end

    def [](row, col)
      @m[row * 3 + col]
    end

    def *(other)
      if other.is_a?(Mat3)
        Mat3.new((0...3).flat_map do |row|
          (0...3).map do |col|
            (0...3).sum { |i| self[row, i] * other[i, col] }
          end
        end)
      elsif other.is_a?(Vec3)
        Vec3.new(
          self[0, 0] * other.x + self[0, 1] * other.y + self[0, 2] * other.z,
          self[1, 0] * other.x + self[1, 1] * other.y + self[1, 2] * other.z,
          self[2, 0] * other.x + self[2, 1] * other.y + self[2, 2] * other.z
        )
      else
        raise TypeError, "unsupported Mat3 multiplication"
      end
    end

    def transpose
      Mat3.new((0...3).flat_map { |row| (0...3).map { |col| self[col, row] } })
    end

    def to_a
      @m.dup
    end
  end

  class Mat4
    attr_reader :m

    def initialize(values = nil)
      @m = values ? values.map(&:to_f) : Array.new(16, 0.0)
      raise ArgumentError, "Mat4 requires 16 values" unless @m.length == 16
    end

    def self.identity
      new([
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.translation(vec)
      m = identity.to_a
      m[3] = vec.x
      m[7] = vec.y
      m[11] = vec.z
      new(m)
    end

    def self.scale(vec)
      new([
        vec.x, 0.0, 0.0, 0.0,
        0.0, vec.y, 0.0, 0.0,
        0.0, 0.0, vec.z, 0.0,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.rotation_x(rad)
      c = ::Math.cos(rad)
      s = ::Math.sin(rad)
      new([
        1.0, 0.0, 0.0, 0.0,
        0.0, c, -s, 0.0,
        0.0, s, c, 0.0,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.rotation_y(rad)
      c = ::Math.cos(rad)
      s = ::Math.sin(rad)
      new([
        c, 0.0, s, 0.0,
        0.0, 1.0, 0.0, 0.0,
        -s, 0.0, c, 0.0,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.rotation_z(rad)
      c = ::Math.cos(rad)
      s = ::Math.sin(rad)
      new([
        c, -s, 0.0, 0.0,
        s, c, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.perspective(fov, aspect, near, far)
      f = 1.0 / ::Math.tan((fov * ::Math::PI / 180.0) / 2.0)
      nf = 1.0 / (near - far)
      new([
        f / aspect, 0.0, 0.0, 0.0,
        0.0, f, 0.0, 0.0,
        0.0, 0.0, (far + near) * nf, 2.0 * far * near * nf,
        0.0, 0.0, -1.0, 0.0
      ])
    end

    def self.orthographic(left, right, bottom, top, near, far)
      rl = right - left
      tb = top - bottom
      fn = far - near
      new([
        2.0 / rl, 0.0, 0.0, -(right + left) / rl,
        0.0, 2.0 / tb, 0.0, -(top + bottom) / tb,
        0.0, 0.0, -2.0 / fn, -(far + near) / fn,
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def self.look_at(eye, target, up = Vec3.new(0.0, 1.0, 0.0))
      z_axis = (eye - target).normalize
      x_axis = up.cross(z_axis).normalize
      y_axis = z_axis.cross(x_axis)
      new([
        x_axis.x, x_axis.y, x_axis.z, -x_axis.dot(eye),
        y_axis.x, y_axis.y, y_axis.z, -y_axis.dot(eye),
        z_axis.x, z_axis.y, z_axis.z, -z_axis.dot(eye),
        0.0, 0.0, 0.0, 1.0
      ])
    end

    def [](row, col)
      @m[row * 4 + col]
    end

    def *(other)
      if other.is_a?(Mat4)
        Mat4.new((0...4).flat_map do |row|
          (0...4).map do |col|
            (0...4).sum { |i| self[row, i] * other[i, col] }
          end
        end)
      elsif other.is_a?(Vec4)
        Vec4.new(
          self[0, 0] * other.x + self[0, 1] * other.y + self[0, 2] * other.z + self[0, 3] * other.w,
          self[1, 0] * other.x + self[1, 1] * other.y + self[1, 2] * other.z + self[1, 3] * other.w,
          self[2, 0] * other.x + self[2, 1] * other.y + self[2, 2] * other.z + self[2, 3] * other.w,
          self[3, 0] * other.x + self[3, 1] * other.y + self[3, 2] * other.z + self[3, 3] * other.w
        )
      else
        raise TypeError, "unsupported Mat4 multiplication"
      end
    end

    def transpose
      Mat4.new((0...4).flat_map { |row| (0...4).map { |col| self[col, row] } })
    end

    def inverse
      a = @m.each_slice(4).map(&:dup)
      inv = Mat4.identity.to_a.each_slice(4).map(&:dup)

      (0...4).each do |i|
        pivot = (i...4).max_by { |row| a[row][i].abs }
        raise ZeroDivisionError, "matrix is not invertible" if a[pivot][i].abs <= MathSupport::EPSILON

        a[i], a[pivot] = a[pivot], a[i]
        inv[i], inv[pivot] = inv[pivot], inv[i]
        scale = a[i][i]
        (0...4).each do |col|
          a[i][col] /= scale
          inv[i][col] /= scale
        end
        (0...4).each do |row|
          next if row == i

          factor = a[row][i]
          (0...4).each do |col|
            a[row][col] -= factor * a[i][col]
            inv[row][col] -= factor * inv[i][col]
          end
        end
      end

      Mat4.new(inv.flatten)
    end

    def to_a
      @m.dup
    end
  end
end

Mat3 = Spwgl::Mat3 unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Mat3)
Mat4 = Spwgl::Mat4 unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Mat4)
