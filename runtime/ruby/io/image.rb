# SPDX-License-Identifier: MIT

module Spwgl
  class Image
    attr_reader :path, :pixels

    def self.load(path)
      new(path: path, pixels: nil)
    end

    def initialize(path:, pixels:)
      @path = path
      @pixels = pixels
    end
  end
end

Image = Spwgl::Image unless Object.const_defined?(:Image)

