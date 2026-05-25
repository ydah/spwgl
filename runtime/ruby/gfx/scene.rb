# SPDX-License-Identifier: MIT

module Spwgl
  class Scene
    attr_reader :nodes

    def initialize
      @nodes = []
    end

    def add(node, material: nil)
      entry = { node: node, material: material }
      @nodes << entry
      entry
    end
  end
end

Scene = Spwgl::Scene unless Object.const_defined?(:Scene)

