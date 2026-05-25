# SPDX-License-Identifier: MIT

module Spwgl
  module Diagnostics
    module SourceExcerpt
      def source_excerpt
        return "" unless source_path && File.file?(source_path)

        lines = File.readlines(source_path, chomp: true)
        source_line = lines[line - 1]
        return "" unless source_line

        number = line.to_s.rjust(4)
        caret = " " * (6 + column) + "^"
        "\n#{number}| #{source_line}\n#{caret}"
      end
    end
  end
end

