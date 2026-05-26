# SPDX-License-Identifier: MIT

require_relative "math/vec"
require_relative "math/mat"
require_relative "math/quat"
require_relative "math/color"
require_relative "app"
require_relative "gfx/canvas2d"
require_relative "gfx/shader_base"
require_relative "gfx/mesh"
require_relative "gfx/material"
require_relative "gfx/camera"
require_relative "gfx/scene"
require_relative "gfx/sprite"
require_relative "io/input"
require_relative "io/audio"
require_relative "io/image"

module Spwgl
  class << self
    attr_reader :app_class, :config

    def run(app_class, width: 800, height: 600, title: "spwgl", kind: nil, msaa: nil)
      @app_class = app_class
      @config = { width: width, height: height, title: title, kind: kind, msaa: msaa }
    end
  end
end
