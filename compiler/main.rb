# SPDX-License-Identifier: MIT

require "fileutils"
require "json"
require_relative "frontend/parser"
require_relative "frontend/shader_extractor"
require_relative "analyzer/ssl_validator"
require_relative "analyzer/type_inference"
require_relative "analyzer/shader_linker"
require_relative "codegen/wasm_backend"
require_relative "codegen/wgsl_backend"
require_relative "codegen/shader_manifest"
require_relative "bundler/html_packager"

module Spwgl
  ShaderValidation = Struct.new(:errors, :type_results, keyword_init: true)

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
    rescue ArgumentError, Frontend::Parser::LoadError, Frontend::Parser::ParseError => error
      @stderr.puts error.message
      @stderr.puts "0 warnings, 1 errors" if command == "build"
      1
    end

    private

    def build(args)
      input, dist_dir = build_options(args)
      programs = parse_graph(input)
      extractions = programs.map { |parsed| Frontend::ShaderExtractor.extract(parsed) }
      shaders = extractions.flat_map(&:shaders)

      validation = validate_shaders(shaders)
      return 1 unless validation.errors.empty?

      FileUtils.mkdir_p(dist_dir)
      shader_path = File.join(dist_dir, "shaders.wgsl")
      File.write(shader_path, Codegen::WGSLBackend.generate(shaders, type_results: validation.type_results))
      shader_manifest_path = write_shader_manifest(dist_dir, shaders)
      graphics_metadata = compile_graphics_metadata(input)
      artifact = Codegen::WasmBackend.new(root: @root).build(input, dist_dir, graphics_metadata: graphics_metadata)
      annotate_artifact(artifact, shader_path, shader_manifest_path)
      Bundler::HTMLPackager.new(root: @root).package(dist_dir: dist_dir, title: graphics_metadata&.title || title_from(programs))
      write_build_metadata(dist_dir, input, programs, artifact, shader_manifest_path, graphics_metadata)

      @stdout.puts "built #{input} -> #{dist_dir}/ (#{artifact.mode})"
      artifact.diagnostics.each { |message| @stdout.puts "note: #{message}" }
      @stdout.puts "#{shaders.length} shaders, #{artifact.diagnostics.length} warnings, 0 errors"
      0
    end

    def build_options(args)
      input = nil
      dist_dir = File.join(@root, "dist")
      index = 0
      while index < args.length
        case args[index]
        when "--out-dir"
          index += 1
          raise ArgumentError, "--out-dir requires a path" unless args[index]

          dist_dir = File.expand_path(args[index])
        else
          input ||= args[index]
        end
        index += 1
      end
      [input || "app.rb", dist_dir]
    end

    def validate_shaders(shaders)
      errors = []
      type_results = {}
      shaders.each do |shader|
        shader_errors = Analyzer::SSLValidator.validate(shader)
        errors.concat(shader_errors)
        next unless shader_errors.empty?

        type_result = Analyzer::TypeInference.infer_shader(shader)
        type_results[shader] = type_result
        errors.concat(type_result.errors)
      end
      errors.concat(Analyzer::ShaderLinker.validate(shaders)) if errors.empty?
      errors.each { |error| @stderr.puts error.to_s }
      @stderr.puts "0 warnings, #{errors.length} errors" unless errors.empty?
      ShaderValidation.new(errors: errors, type_results: type_results)
    end

    def annotate_artifact(artifact, shader_path, shader_manifest_path)
      artifact.shader_path = shader_path
      artifact.shader_manifest_path = shader_manifest_path
      artifact.warnings = artifact.diagnostics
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
      return parse_shaders(args[1] || "app.rb") if args.first == "--shaders"

      input = args.first || "app.rb"
      program = Frontend::Parser.parse(input)
      @stdout.puts program.prism.inspect
      0
    end

    def parse_shaders(input)
      programs = parse_graph(input)
      shaders = programs.flat_map { |parsed| Frontend::ShaderExtractor.extract(parsed).shaders }
      @stdout.puts JSON.pretty_generate({ shaders: shaders.map { |shader| shader_debug_payload(shader) } })
      0
    end

    def shader_debug_payload(shader)
      ssl_errors = Analyzer::SSLValidator.validate(shader)
      type_result = ssl_errors.empty? ? Analyzer::TypeInference.infer_shader(shader) : nil
      errors = [*ssl_errors, *(type_result&.errors || [])]
      {
        class_name: shader.class_name,
        stage: shader.stage,
        source: shader.source_path,
        inputs: shader.inputs.map { |decl| declaration_payload(decl) },
        outputs: shader.outputs.map { |decl| declaration_payload(decl) },
        uniforms: shader.uniforms.map { |decl| declaration_payload(decl) },
        methods: shader.methods.map { |method| method.name.to_s },
        errors: errors.map(&:message)
      }
    end

    def declaration_payload(decl)
      {
        name: decl.name&.to_s,
        type: decl.type,
        method: decl.method_name.to_s
      }
    end

    def title_from(programs)
      programs.each do |program|
        call = find_run_call(program.prism)
        next unless call

        title = keyword_value(call, :title)
        return title.unescaped if title.is_a?(Prism::StringNode)
      end
      "spwgl"
    end

    def compile_graphics_metadata(input)
      Codegen::GraphicsAppCompiler.compile(input)
    rescue Frontend::Parser::ParseError, Frontend::Parser::LoadError, Codegen::GraphicsAppCompiler::NotGraphicsApp
      nil
    end

    def parse_graph(input)
      Frontend::Parser.parse_graph(input)
    end

    def write_shader_manifest(dist_dir, shaders)
      path = File.join(dist_dir, "shader_manifest.json")
      File.write(path, JSON.pretty_generate(Codegen::ShaderManifest.build(shaders)))
      path
    end

    def write_build_metadata(dist_dir, input, programs, artifact, shader_manifest_path, graphics_metadata)
      metadata = {
        source: File.expand_path(input),
        dependencies: programs.map(&:path),
        shader: artifact.shader_path,
        shader_manifest: artifact.shader_manifest_path || shader_manifest_path,
        app_js: artifact.app_js,
        app_wasm: artifact.app_wasm,
        wasm_exports: artifact.wasm_exports || [],
        mode: artifact.mode,
        msaa: graphics_metadata&.msaa,
        warnings: artifact.warnings || artifact.diagnostics,
        warning_count: (artifact.warnings || artifact.diagnostics).length,
        error_count: 0,
        built_at: Time.now.to_f
      }
      File.write(File.join(dist_dir, "spwgl-build.json"), JSON.pretty_generate(metadata))
    end

    def find_run_call(root)
      find_node(root) do |node|
        next false unless node.is_a?(Prism::CallNode)
        next false unless node.name == :run

        const_path(node.receiver) == "Spwgl"
      end
    end

    def keyword_value(node, key)
      args = node&.arguments&.arguments || []
      keyword_hash = args.find { |arg| arg.is_a?(Prism::KeywordHashNode) }
      return nil unless keyword_hash

      assoc = keyword_hash.elements.find { |element| element.key.is_a?(Prism::SymbolNode) && element.key.unescaped.to_sym == key }
      assoc&.value
    end

    def const_path(node)
      case node
      when Prism::ConstantReadNode
        node.name.to_s
      when Prism::ConstantPathNode
        parent = const_path(node.parent)
        parent.empty? ? node.name.to_s : "#{parent}::#{node.name}"
      else
        node&.slice.to_s
      end
    end

    def find_node(root, &block)
      found = nil
      walk(root) do |node|
        next if found

        found = node if block.call(node)
      end
      found
    end

    def walk(node, &block)
      return unless node

      yield node
      return unless node.respond_to?(:child_nodes)

      node.child_nodes.compact.each { |child| walk(child, &block) }
    end

    def usage
      @stdout.puts <<~TEXT
        usage:
          spwgl build [--out-dir dist] <app.rb>
          spwgl parse [--shaders] <app.rb>
          spwgl serve [--watch]
      TEXT
      0
    end
  end
end

exit Spwgl::CLI.new(ARGV).run if $PROGRAM_NAME == __FILE__
