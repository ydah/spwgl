# SPDX-License-Identifier: MIT

module Spwgl
  class Audio
    attr_reader :path

    def self.load(path)
      new(path)
    end

    def initialize(path)
      @path = path
    end

    def play(loop: false, volume: 1.0)
      { path: @path, loop: loop, volume: volume }
    end
  end
end

Audio = Spwgl::Audio unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Audio)
