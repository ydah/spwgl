# SPDX-License-Identifier: MIT

require_relative "../math/color"

module Spwgl
  class Canvas2D
    Command = Struct.new(:name, :args, keyword_init: true)

    class << self
      def commands
        @commands ||= []
      end

      def clear(color)
        commands << Command.new(name: :clear, args: [color])
      end

      def draw_rect(x, y, w, h, color:)
        commands << Command.new(name: :draw_rect, args: [x, y, w, h, color])
      end

      def draw_circle(x, y, radius, color:)
        commands << Command.new(name: :draw_circle, args: [x, y, radius, color])
      end

      def draw_line(from, to, width: 1.0, color:)
        commands << Command.new(name: :draw_line, args: [from, to, width, color])
      end

      def reset
        @commands = []
      end
    end
  end
end

Canvas2D = Spwgl::Canvas2D unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Canvas2D)
