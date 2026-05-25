# SPDX-License-Identifier: MIT

require "open3"
require "fileutils"

module Spwgl
  module Codegen
    class SpinelBridge
      class Unavailable < StandardError; end

      def initialize(root: Dir.pwd)
        @root = root
        @spinel_root = detect_spinel_root
      end

      def available?
        !@spinel_root.nil? && File.executable?(spinel_command)
      end

      def generate_c(input_path, output_path)
        raise Unavailable, "Spinel is not installed; set SPWGL_SPINEL_PATH or place it at ../spinel" unless available?

        FileUtils.mkdir_p(File.dirname(output_path))
        stdout, stderr, status = Open3.capture3(spinel_command, input_path, "-c", "-o", output_path)
        raise "spinel_codegen failed: #{stderr}" unless status.success?

        raise "spinel did not write #{output_path}" unless File.exist?(output_path)

        output_path
      end

      def include_path
        File.join(@spinel_root, "lib") if @spinel_root
      end

      def root
        @spinel_root
      end

      private

      def detect_spinel_root
        candidates = [
          ENV["SPWGL_SPINEL_PATH"],
          File.expand_path("../spinel", @root)
        ].compact

        candidates.find { |path| File.executable?(File.join(path, "spinel")) }
      end

      def spinel_command
        File.join(@spinel_root, "spinel")
      end
    end
  end
end
