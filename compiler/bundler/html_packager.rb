# SPDX-License-Identifier: MIT

require "fileutils"
require "open3"
require "tmpdir"

module Spwgl
  module Bundler
    class HTMLPackager
      def initialize(root: Dir.pwd)
        @root = root
      end

      def package(dist_dir:, title: "spwgl")
        FileUtils.mkdir_p(dist_dir)
        File.write(File.join(dist_dir, "index.html"), html(title))
        File.write(File.join(dist_dir, "spwgl-rt.js"), runtime_js)
      end

      private

      def html(title)
        <<~HTML
          <!doctype html>
          <html lang="en">
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1">
              <title>#{escape_html(title)}</title>
              <style>
                html, body { margin: 0; width: 100%; height: 100%; background: #111; color: #fff; font-family: system-ui, sans-serif; }
                #spwgl-canvas { display: block; width: 100vw; height: 100vh; }
                .spwgl-overlay { position: fixed; inset: 0; display: grid; place-items: center; background: #101014; color: white; font-size: 18px; }
                .spwgl-overlay[hidden] { display: none; }
              </style>
            </head>
            <body>
              <canvas id="spwgl-canvas"></canvas>
              <div id="webgpu-required" class="spwgl-overlay" hidden>WebGPU is required</div>
              <div id="runtime-error" class="spwgl-overlay" hidden>Runtime error</div>
              <script type="module" src="./spwgl-rt.js"></script>
            </body>
          </html>
        HTML
      end

      def runtime_js
        Dir.mktmpdir("spwgl-runtime") do |dir|
          output_path = File.join(dir, "spwgl-rt.js")
          stdout, stderr, status = Open3.capture3(esbuild_path, runtime_source_path, "--format=esm", "--outfile=#{output_path}")
          raise "failed to build WebGPU runtime:\n#{stdout}#{stderr}" unless status.success?

          File.read(output_path)
        end
      end

      def runtime_source_path
        File.expand_path("../../runtime/js/webgpu_runtime.ts", __dir__)
      end

      def esbuild_path
        native = Dir.glob(File.expand_path("../../node_modules/@esbuild/*/bin/esbuild", __dir__)).find do |candidate|
          File.executable?(candidate)
        end
        return native if native

        path = File.expand_path("../../node_modules/.bin/esbuild", __dir__)
        return path if File.executable?(path)

        "esbuild"
      end

      def escape_html(text)
        text.to_s.gsub("&", "&amp;").gsub("<", "&lt;").gsub(">", "&gt;")
      end
    end
  end
end
