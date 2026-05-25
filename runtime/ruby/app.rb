# SPDX-License-Identifier: MIT

module Spwgl
  class App
    def setup; end

    def update(_dt); end

    def draw; end

    def clear(color)
      Canvas2D.clear(color)
    end
  end
end

