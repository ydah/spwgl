# SPDX-License-Identifier: MIT

require "fileutils"
require "json"
require_relative "frontend/parser"
require_relative "frontend/shader_extractor"
require_relative "analyzer/ssl_validator"
require_relative "analyzer/type_inference"
require_relative "codegen/wasm_backend"
require_relative "codegen/wgsl_backend"
require_relative "bundler/html_packager"

module Spwgl
  class CLI
    def initialize(argv, stdout: $stdout, stderr: $stderr)
      @argv = argv
      @stdout = stdout
      @stderr = stderr
      @root = File.expand_path("..", __dir__)
    end

    def run
      command = @argv.shift
      case command
      when "build"
        build(@argv)
      when "serve"
        serve(@argv)
      when "parse"
        parse(@argv)
      when nil, "-h", "--help"
        usage
      else
        @stderr.puts "unknown command: #{command}"
        usage
        1
      end
    end

    private

    def build(args)
      input = args.first || "app.rb"
      dist_dir = File.join(@root, "dist")
      programs = parse_graph(input)
      program = programs.first
      extractions = programs.map { |parsed| Frontend::ShaderExtractor.extract(parsed) }
      shaders = extractions.flat_map(&:shaders)

      failures = validate_shaders(shaders)
      return 1 unless failures.empty?

      FileUtils.mkdir_p(dist_dir)
      File.write(File.join(dist_dir, "shaders.wgsl"), Codegen::WGSLBackend.generate(shaders))
      artifact = Codegen::WasmBackend.new(root: @root).build(input, dist_dir)
      Bundler::HTMLPackager.new(root: @root).package(dist_dir: dist_dir, title: title_from(program.source))
      write_build_metadata(dist_dir, input)

      @stdout.puts "built #{input} -> dist/ (#{artifact.mode})"
      artifact.diagnostics.each { |message| @stdout.puts "note: #{message}" }
      0
    end

    def validate_shaders(shaders)
      errors = []
      shaders.each do |shader|
        errors.concat(Analyzer::SSLValidator.validate(shader))
        type_result = Analyzer::TypeInference.infer_shader(shader)
        errors.concat(type_result.errors)
      end
      errors.each { |error| @stderr.puts error.to_s }
      errors
    end

    def serve(args)
      dist_dir = File.join(@root, "dist")
      unless Dir.exist?(dist_dir)
        @stderr.puts "dist/ does not exist. Run bin/spwgl build <app.rb> first."
        return 1
      end

      exec(File.join(@root, "bin", "spwgl-serve"), *args)
    end

    def parse(args)
      input = args.first || "app.rb"
      program = Frontend::Parser.parse(input)
      @stdout.puts program.prism.inspect
      0
    end

    def title_from(source)
      source[/title:\s*["']([^"']+)["']/, 1] || "spwgl"
    end

    def parse_graph(input)
      seen = {}
      queue = [File.expand_path(input)]
      programs = []
      until queue.empty?
        path = queue.shift
        next if seen[path]

        seen[path] = true
        program = Frontend::Parser.parse(path)
        programs << program
        queue.concat(program.required_paths.reject { |required| seen[required] })
      end
      programs
    end

    def write_build_metadata(dist_dir, input)
      metadata = {
        source: File.expand_path(input),
        built_at: Time.now.to_f
      }
      File.write(File.join(dist_dir, "spwgl-build.json"), JSON.pretty_generate(metadata))
    end

    def usage
      @stdout.puts <<~TEXT
        usage:
          spwgl build <app.rb>
          spwgl parse <app.rb>
          spwgl serve [--watch]
      TEXT
      0
    end
  end
end

exit Spwgl::CLI.new(ARGV).run if $PROGRAM_NAME == __FILE__
