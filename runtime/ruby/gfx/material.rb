# SPDX-License-Identifier: MIT

module Spwgl
  class Material
    attr_reader :vertex, :fragment, :fragment_raw, :uniforms

    def initialize(vertex:, fragment: nil, fragment_raw: nil)
      raise ArgumentError, "Material accepts either fragment or fragment_raw, not both" if fragment && fragment_raw

      @vertex = vertex
      @fragment = fragment
      @fragment_raw = fragment_raw
      @uniforms = {}
    end

    def raw_fragment?
      !@fragment_raw.nil?
    end

    def []=(name, value)
      @uniforms[name.to_sym] = value
    end

    def [](name)
      @uniforms[name.to_sym]
    end
  end
end

Material = Spwgl::Material unless ENV["SPWGL_GLOBAL_ALIASES"] == "0" || Object.const_defined?(:Material)
