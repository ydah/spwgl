# SPDX-License-Identifier: MIT

module Spwgl
  class ShaderBase
    class << self
      def declarations
        @declarations ||= []
      end

      def vs_in(name, type)
        declarations << [:vs_in, name, type]
      end

      def vs_out(name, type)
        declarations << [:vs_out, name, type]
      end

      def fs_in(name, type)
        declarations << [:fs_in, name, type]
      end

      def fs_out(name, type)
        declarations << [:fs_out, name, type]
      end

      def uniform(name, type)
        declarations << [:uniform, name, type]
      end
    end
  end

  class VertexShader < ShaderBase; end
  class FragmentShader < ShaderBase; end
end

