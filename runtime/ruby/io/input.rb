# SPDX-License-Identifier: MIT

module Spwgl
  module Input
    @keys = {}
    @pressed = {}
    @mouse_position = Vec2.zero

    class << self
      attr_accessor :mouse_position

      def key?(name)
        !!@keys[name.to_sym]
      end

      def key_pressed?(name)
        !!@pressed[name.to_sym]
      end

      def set_key(name, down)
        symbol = name.to_sym
        @pressed[symbol] = down && !@keys[symbol]
        @keys[symbol] = down
      end

      def end_frame
        @pressed = {}
      end
    end
  end
end

Input = Spwgl::Input unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Input)
