# SPDX-License-Identifier: MIT

module Spwgl
  class Scene
    Entry = Struct.new(:node, :material, keyword_init: true)

    attr_reader :nodes

    def initialize
      @nodes = []
    end

    def add(node, material: nil)
      entry = Entry.new(node: node, material: material)
      @nodes << entry
      entry
    end
  end
end

Scene = Spwgl::Scene unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Scene)
