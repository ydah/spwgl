# SPDX-License-Identifier: MIT

module Spwgl
  class Material
    attr_reader :vertex, :fragment, :uniforms

    def initialize(vertex:, fragment: nil, fragment_raw: nil)
      @vertex = vertex
      @fragment = fragment
      @fragment_raw = fragment_raw
      @uniforms = {}
    end

    def []=(name, value)
      @uniforms[name.to_sym] = value
    end

    def [](name)
      @uniforms[name.to_sym]
    end
  end
end

Material = Spwgl::Material unless Object.const_defined?(:Material)

