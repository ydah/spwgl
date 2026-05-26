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

Image = Spwgl::Image unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Image)
