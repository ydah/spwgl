# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "codegen/wasm_backend"

class WasmBackendTest < Minitest::Test
  NoToolchainBackend = Class.new(Spwgl::Codegen::WasmBackend) do
    private

    def real_toolchain_available?
      false
    end

    def emcc_path
      nil
    end
  end

  BrokenEmccBackend = Class.new(Spwgl::Codegen::WasmBackend) do
    attr_writer :fake_emcc

    private

    def emcc_path
      @fake_emcc
    end
  end

  SuppliedMetadataBackend = Class.new(NoToolchainBackend) do
    private

    def graphics_metadata(_input_path)
      raise "graphics metadata should be supplied by the caller"
    end
  end

  def test_non_graphics_program_uses_console_js_fallback
    Dir.mktmpdir do |dir|
      input = File.join(dir, "hello.rb")
      dist = File.join(dir, "dist")
      File.write(input, 'puts "hi"')

      artifact = NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_equal :js_fallback, artifact.mode
      assert_nil artifact.app_wasm
      assert_equal [], artifact.wasm_exports
      assert_includes app_js, 'console.log("hi");'
      assert_includes app_js, 'kind":"console"'
    end
  end

  def test_build_removes_stale_wasm_when_falling_back
    Dir.mktmpdir do |dir|
      input = File.join(dir, "hello.rb")
      dist = File.join(dir, "dist")
      FileUtils.mkdir_p(dist)
      File.write(input, 'puts "hi"')
      File.write(File.join(dist, "app.c"), "stale")
      File.write(File.join(dist, "app.js"), "stale")
      File.write(File.join(dist, "app.wasm"), "stale")

      NoToolchainBackend.new(root: dir).build(input, dist)

      refute_equal "stale", File.read(File.join(dist, "app.js"))
      refute_path_exists File.join(dist, "app.c")
      refute_path_exists File.join(dist, "app.wasm")
    end
  end

  def test_graphics_js_fallback_uses_rgba_color_arrays
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
          def draw
            Canvas2D.draw_rect(1, 2, 3, 4, color: Color.hex("#ff0080"))
          end
        end

        Spwgl.run(Demo)
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, "runtime.drawRect(1, 2, 3, 4, [1.0,0.0,0.5019607843137255,1.0]);"
      assert_includes app_js, "runtime.setupKind(appConfig.kind);"
      assert_includes app_js, "runtime.drawKind(appConfig.kind, dt);"
      refute_includes app_js, 'if (appConfig.kind === "pong")'
    end
  end

  def test_graphics_js_fallback_uses_rgba_clear_arrays
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
          def draw
            alpha = 0.75
            clear(Color.rgba(0.1, 0.2, 0.3, alpha))
          end
        end

        Spwgl.run(Demo)
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, "runtime.beginFrame([0.1,0.2,0.3,0.75]);"
    end
  end

  def test_graphics_js_fallback_updates_compiled_state
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
          def setup
            @x = 10
            @speed = 30
          end

          def update(dt)
            @x += @speed * dt
          end

          def draw
            Canvas2D.draw_rect(@x, 2, 3, 4, color: Color.blue)
          end
        end

        Spwgl.run(Demo)
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, 'const initialState = {"x":10,"speed":30};'
      assert_includes app_js, "Object.assign(state, initialState);"
      assert_includes app_js, "state.x = (state.x + (state.speed * dt));"
      assert_includes app_js, "runtime.drawRect(state.x, 2, 3, 4"
    end
  end

  def test_graphics_js_fallback_exports_material_config
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
          def setup
            @cube = Mesh.cube
            @material = Material.new(vertex: PhongVS, fragment: PhongFS)
            @material[:time] = 1.0
          end
        end

        Spwgl.run(Demo)
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, '"meshes":[{"kind":"cube","positions":'
      assert_includes app_js, '"indices":[0,1,2,0,2,3'
      assert_includes app_js, '"materials":[{"vertex":"PhongVS","fragment":"PhongFS","uniforms":{"time":1.0}}]'
    end
  end

  def test_graphics_js_fallback_exports_msaa_config
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
        end

        Spwgl.run(Demo, msaa: true)
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, '"msaa":true'
    end
  end

  def test_graphics_js_fallback_exports_post_pass_config
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
        end

        Spwgl.run(Demo, kind: "post")
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, '"post_passes":[{"name":"post_composite","pipeline":"fullscreen_texture","source":"scene_color","target":"screen","effect":"scanlines"}]'
    end
  end

  def test_graphics_js_fallback_exports_voxel_instance_set_config
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
        end

        Spwgl.run(Demo, kind: "voxels")
      RUBY

      NoToolchainBackend.new(root: dir).build(input, dist)
      app_js = File.read(File.join(dist, "app.js"))

      assert_includes app_js, '"instance_sets":[{"name":"voxel_chunks","mesh":"cube","pipeline":"voxel_instances","instances":[{"position":[0,0,0],"scale":0.92,"color":[1.0,1.0,1.0,1.0]}'
    end
  end

  def test_build_accepts_precompiled_graphics_metadata
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
          def draw
            Canvas2D.draw_rect(1, 2, 3, 4, color: Color.blue)
          end
        end

        Spwgl.run(Demo)
      RUBY
      metadata = Spwgl::Codegen::GraphicsAppCompiler.compile(input)

      artifact = SuppliedMetadataBackend.new(root: dir).build(input, dist, graphics_metadata: metadata)

      assert_equal :js_fallback, artifact.mode
      assert_path_exists File.join(dist, "app.js")
    end
  end

  def test_graphics_diagnostics_include_source_path
    Dir.mktmpdir do |dir|
      demo = File.join(dir, "demo.rb")
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(demo, <<~RUBY)
        class Demo < Spwgl::App
          def draw
            Canvas2D.draw_triangle(1, 2, 3, 4, 5, 6, color: Color.blue)
          end
        end
      RUBY
      File.write(input, <<~RUBY)
        require_relative "demo"
        Spwgl.run(Demo)
      RUBY

      artifact = NoToolchainBackend.new(root: dir).build(input, dist)

      assert artifact.diagnostics.any? { |message| message.include?("graphics warning: #{demo}:3:") }
    end
  end

  def test_graphics_build_falls_back_when_emcc_is_not_executable
    Dir.mktmpdir do |dir|
      fake_emcc = File.join(dir, "emcc")
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(fake_emcc, "#!/bin/sh\nexit 1\n")
      FileUtils.chmod(0755, fake_emcc)
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
        end

        Spwgl.run(Demo)
      RUBY

      backend = BrokenEmccBackend.new(root: dir)
      backend.fake_emcc = fake_emcc
      artifact = backend.build(input, dist)

      assert_equal :js_fallback, artifact.mode
      assert_equal [], artifact.wasm_exports
      assert_includes artifact.diagnostics.first, "emcc unavailable for graphics app"
      assert_path_exists File.join(dist, "app.js")
      refute_path_exists File.join(dist, "app.wasm")
    end
  end

  def test_graphics_build_falls_back_when_emcc_link_fails
    Dir.mktmpdir do |dir|
      fake_emcc = File.join(dir, "emcc")
      input = File.join(dir, "app.rb")
      dist = File.join(dir, "dist")
      File.write(fake_emcc, <<~SH)
        #!/bin/sh
        if [ "$1" = "--version" ]; then
          exit 0
        fi
        echo "link failed" >&2
        exit 1
      SH
      FileUtils.chmod(0755, fake_emcc)
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
        end

        Spwgl.run(Demo)
      RUBY

      backend = BrokenEmccBackend.new(root: dir)
      backend.fake_emcc = fake_emcc
      artifact = backend.build(input, dist)

      assert_equal :js_fallback, artifact.mode
      assert_equal [], artifact.wasm_exports
      assert_includes artifact.diagnostics.first, "emcc failed for graphics app"
      assert_path_exists File.join(dist, "app.js")
      refute_path_exists File.join(dist, "app.wasm")
    end
  end

  def test_graphics_c_uses_named_kind_constants
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
        end

        Spwgl.run(Demo, kind: "pong")
      RUBY

      metadata = Spwgl::Codegen::GraphicsAppCompiler.compile(input)
      c_source = NoToolchainBackend.new(root: dir).send(:graphics_c, metadata)

      assert_includes c_source, "#define SPWGL_KIND_PONG 3"
      assert_includes c_source, "runtime.setupKindById(kind);"
      assert_includes c_source, "runtime.drawKindById(kind, dt);"
      assert_includes c_source, "msaa: null"
      assert_includes c_source, "spwgl_kind_setup(SPWGL_KIND_PONG);"
      assert_includes c_source, "globalThis.__spwglBridge && globalThis.__spwglBridge.runtime"
      refute_includes c_source, "__spwglRuntime"
      refute_includes c_source, "if (kind === 3)"
      refute_includes c_source, "if (kind === SPWGL_KIND_PONG)"
    end
  end

  def test_graphics_c_updates_compiled_state
    Dir.mktmpdir do |dir|
      input = File.join(dir, "app.rb")
      File.write(input, <<~RUBY)
        class Demo < Spwgl::App
          def setup
            @x = 10
            @speed = 30
          end

          def update(dt)
            @x += @speed * dt
          end

          def draw
            Canvas2D.draw_rect(@x, 2, 3, 4, color: Color.blue)
          end
        end

        Spwgl.run(Demo)
      RUBY

      metadata = Spwgl::Codegen::GraphicsAppCompiler.compile(input)
      c_source = NoToolchainBackend.new(root: dir).send(:graphics_c, metadata)

      assert_includes c_source, "static double spwgl_state_x = 10;"
      assert_includes c_source, "static double spwgl_state_speed = 30;"
      assert_includes c_source, "spwgl_state_x = (spwgl_state_x + (spwgl_state_speed * dt));"
      assert_includes c_source, "spwgl_update(dt);"
      assert_includes c_source, "spwgl_draw_rect(spwgl_state_x, 2, 3, 4"
    end
  end
end
