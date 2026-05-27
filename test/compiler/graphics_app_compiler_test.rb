# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "codegen/graphics_app_compiler"

class GraphicsAppCompilerTest < Minitest::Test
  def test_extracts_run_config_and_draw_commands_from_ast
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          clear(Color.hex("#112233"))
          Canvas2D.draw_rect(10, 20, 30, 40, color: Color.blue)
          Canvas2D.draw_rect(50.5, 60.0, 70, 80, color: Color.white)
          Canvas2D.draw_circle(100, 110, 12, color: Color.green)
          Canvas2D.draw_line(Vec2.new(1, 2), Vec2.new(20, 30), width: 3, color: Color.red)
        end
      end

      Spwgl.run(Demo, width: 320, height: 240, title: "Demo")
    RUBY

    assert_equal "Demo", plan.title
    assert_equal 320, plan.width
    assert_equal 240, plan.height
    assert_equal "#112233", plan.clear
    assert_equal "quad", plan.kind
    assert_equal 2, plan.rects.length
    assert_equal [[0.0, 0.2, 1.0, 1.0], [1.0, 1.0, 1.0, 1.0]], plan.rects.map(&:color)
    assert_equal 1, plan.circles.length
    assert_equal [0.0, 1.0, 0.0, 1.0], plan.circles.first.color
    assert_equal 1, plan.lines.length
    assert_equal [1, 2, 20, 30, 3], [plan.lines.first.x1, plan.lines.first.y1, plan.lines.first.x2, plan.lines.first.y2, plan.lines.first.width]
    assert_empty plan.diagnostics
  end

  def test_detects_cube_and_phong_from_setup_body
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          @cube = Mesh.cube
          @material = Material.new(vertex: PhongVS, fragment: PhongFS)
          tint = Color.rgb(0.2, 0.4, 0.6)
          @material[:time] = 1.0
          @material[:tint] = tint
        end
      end

      Spwgl.run(Demo, width: 800, height: 600, title: "Phong")
    RUBY

    assert_equal "phong", plan.kind
    assert_equal 1, plan.meshes.length
    assert_equal "cube", plan.meshes.first.kind
    assert_equal 24, plan.meshes.first.positions.length
    assert_equal 36, plan.meshes.first.indices.length
    assert_equal 24, plan.meshes.first.normals.length
    assert_equal 24, plan.meshes.first.uvs.length
    assert_match %r{/app\.rb\z}, plan.meshes.first.source_path
    assert_equal 1, plan.materials.length
    assert_equal "PhongVS", plan.materials.first.vertex
    assert_equal "PhongFS", plan.materials.first.fragment
    assert_nil plan.materials.first.fragment_raw
    assert_equal 1.0, plan.materials.first.uniforms.fetch(:time)
    assert_equal [0.2, 0.4, 0.6, 1.0], plan.materials.first.uniforms.fetch(:tint)
    assert_match %r{/app\.rb\z}, plan.materials.first.source_path
  end

  def test_records_static_mesh_from_vertices
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          positions = [Vec3.new(0, 0, 0), Vec3.new(1, 0, 0), Vec3.new(0, 1, 0)]
          normals = [Vec3.new(0, 0, 1), Vec3.new(0, 0, 1), Vec3.new(0, 0, 1)]
          uvs = [Vec2.new(0, 0), Vec2.new(1, 0), Vec2.new(0, 1)]
          @mesh = Mesh.from_vertices(positions: positions, indices: [0, 1, 2], normals: normals, uvs: uvs)
        end
      end

      Spwgl.run(Demo)
    RUBY

    mesh = plan.meshes.first
    assert_equal "custom", mesh.kind
    assert_equal [[0, 0, 0], [1, 0, 0], [0, 1, 0]], mesh.positions
    assert_equal [0, 1, 2], mesh.indices
    assert_equal [[0, 0, 1], [0, 0, 1], [0, 0, 1]], mesh.normals
    assert_equal [[0, 0], [1, 0], [0, 1]], mesh.uvs
    assert_equal "cube", plan.kind
    assert_empty plan.diagnostics
  end

  def test_reports_unsupported_mesh_from_vertices_arguments
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          @mesh = Mesh.from_vertices(positions: points, indices: [0, 1, 2])
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_empty plan.meshes
    assert_includes plan.diagnostics.map(&:message), "unsupported Mesh.from_vertices arguments"
  end

  def test_records_raw_fragment_materials
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          @material = Material.new(vertex: RawVS, fragment_raw: "fn fs_main() {}")
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal "RawVS", plan.materials.first.vertex
    assert_equal "fn fs_main() {}", plan.materials.first.fragment_raw
  end

  def test_reports_material_shader_stage_mismatches
    plan = compile(<<~RUBY)
      class WrongVertex < Spwgl::FragmentShader
        fs_out :color, Color

        def main
          color = Color.rgba(1.0, 1.0, 1.0, 1.0)
        end
      end

      class WrongFragment < Spwgl::VertexShader
        vs_in :position, Vec3

        def main
          gl_position = Vec4.new(position, 1.0)
        end
      end

      class Demo < Spwgl::App
        def setup
          @material = Material.new(vertex: WrongVertex, fragment: WrongFragment)
        end
      end

      Spwgl.run(Demo)
    RUBY

    messages = plan.diagnostics.map(&:message)
    assert_includes messages, "Material vertex shader must reference a vertex shader"
    assert_includes messages, "Material fragment shader must reference a fragment shader"
    refute messages.any? { |message| message.start_with?("Material fragment input") }
  end

  def test_reports_material_shader_linkage_mismatches
    plan = compile(<<~RUBY)
      class BadVS < Spwgl::VertexShader
        vs_out :normal, Vec3

        def main
          normal = Vec3.new(0.0, 0.0, 1.0)
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end

      class GoodVS < Spwgl::VertexShader
        vs_out :uv, Vec2

        def main
          uv = Vec2.new(0.0, 0.0)
          gl_position = Vec4.new(0.0, 0.0, 0.0, 1.0)
        end
      end

      class DemoFS < Spwgl::FragmentShader
        fs_in :uv, Vec2
        fs_out :color, Color

        def main
          color = Color.rgba(uv.x, uv.y, 0.0, 1.0)
        end
      end

      class Demo < Spwgl::App
        def setup
          @material = Material.new(vertex: BadVS, fragment: DemoFS)
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_includes(
      plan.diagnostics.map(&:message),
      "Material fragment input uv:Vec2 does not match vertex output normal:Vec3 at location 0"
    )
  end

  def test_reports_material_uniforms_not_declared_by_shaders
    plan = compile(<<~RUBY)
      class DemoVS < Spwgl::VertexShader
        uniform :mvp, Mat4
        vs_in :position, Vec3

        def main
          gl_position = mvp * Vec4.new(position, 1.0)
        end
      end

      class DemoFS < Spwgl::FragmentShader
        uniform :tint, Color
        fs_out :color, Color

        def main
          color = tint
        end
      end

      class Demo < Spwgl::App
        def setup
          @material = Material.new(vertex: DemoVS, fragment: DemoFS)
          @material[:tint] = Color.white
          @material[:missing] = 1.0
        end
      end

      Spwgl.run(Demo)
    RUBY

    messages = plan.diagnostics.map(&:message)
    assert_equal [1.0, 1.0, 1.0, 1.0], plan.materials.first.uniforms.fetch(:tint)
    assert_equal 1.0, plan.materials.first.uniforms.fetch(:missing)
    assert_includes messages, "Material uniform missing is not declared by its shaders"
    refute_includes messages, "Material uniform tint is not declared by its shaders"
  end

  def test_reports_unsupported_material_uniforms
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          @material = Material.new(vertex: PhongVS, fragment: PhongFS)
          @material[name] = dynamic
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_empty plan.materials.first.uniforms
    assert_includes plan.diagnostics.map(&:message), "unsupported Material uniform name"
  end

  def test_finds_app_class_in_required_file
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "demo.rb"), <<~RUBY)
        class Demo < Spwgl::App
          def draw
            Canvas2D.draw_rect(1, 2, 3, 4, color: Color.green)
          end
        end
      RUBY
      File.write(File.join(dir, "app.rb"), <<~RUBY)
        require_relative "demo"
        Spwgl.run(Demo, width: 320, height: 200, title: "Required Demo")
      RUBY

      plan = Spwgl::Codegen::GraphicsAppCompiler.compile(File.join(dir, "app.rb"))

      assert_equal "Required Demo", plan.title
      assert_equal 1, plan.rects.length
      assert_equal [0.0, 1.0, 0.0, 1.0], plan.rects.first.color
    end
  end

  def test_diagnostics_include_required_file_source_path
    Dir.mktmpdir do |dir|
      demo = File.join(dir, "demo.rb")
      File.write(demo, <<~RUBY)
        class Demo < Spwgl::App
          def draw
            Canvas2D.draw_triangle(1, 2, 3, 4, 5, 6, color: Color.blue)
          end
        end
      RUBY
      File.write(File.join(dir, "app.rb"), <<~RUBY)
        require_relative "demo"
        Spwgl.run(Demo)
      RUBY

      plan = Spwgl::Codegen::GraphicsAppCompiler.compile(File.join(dir, "app.rb"))

      diagnostic = plan.diagnostics.find { |item| item.message == "unsupported Canvas2D.draw_triangle command" }
      assert_equal demo, diagnostic.source_path
    end
  end

  def test_finds_run_call_in_required_file
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "run.rb"), <<~RUBY)
        Spwgl.run(Demo, width: 400, height: 300, title: "Required Run")
      RUBY
      File.write(File.join(dir, "app.rb"), <<~RUBY)
        require_relative "run"

        class Demo < Spwgl::App
          def draw
            Canvas2D.draw_circle(10, 11, 12, color: Color.blue)
          end
        end
      RUBY

      plan = Spwgl::Codegen::GraphicsAppCompiler.compile(File.join(dir, "app.rb"))

      assert_equal "Required Run", plan.title
      assert_equal 400, plan.width
      assert_equal 1, plan.circles.length
    end
  end

  def test_reports_non_literal_run_config
    plan = compile(<<~RUBY)
      WIDTH = 320
      KIND = "sprites"

      class Demo < Spwgl::App
      end

      MSAA = true

      Spwgl.run(Demo, width: WIDTH, height: 240, title: "Demo", kind: KIND, msaa: MSAA)
    RUBY

    assert_equal 800, plan.width
    assert_includes plan.diagnostics.map(&:message), "Spwgl.run width must be a literal integer"
    assert_includes plan.diagnostics.map(&:message), "Spwgl.run kind must be a literal string"
    assert_includes plan.diagnostics.map(&:message), "Spwgl.run msaa must be a literal boolean or integer"
  end

  def test_explicit_run_kind_sets_runtime_kind
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
      end

      Spwgl.run(Demo, kind: "sprites")
    RUBY

    assert_equal "sprites", plan.kind
  end

  def test_post_kind_adds_texture_pass_ir
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
      end

      Spwgl.run(Demo, kind: "post")
    RUBY

    pass = plan.post_passes.first
    assert_equal "post", plan.kind
    assert_equal "post_composite", pass.name
    assert_equal "fullscreen_texture", pass.pipeline
    assert_equal "scene_color", pass.source
    assert_equal "screen", pass.target
    assert_equal "scanlines", pass.effect
  end

  def test_voxel_kind_adds_instanced_mesh_ir
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
      end

      Spwgl.run(Demo, kind: "voxels")
    RUBY

    set = plan.instance_sets.first
    assert_equal "voxels", plan.kind
    assert_equal "voxel_chunks", set.name
    assert_equal "cube", set.mesh
    assert_equal "voxel_instances", set.pipeline
    assert_equal 280, set.instances.length
    assert_equal [0, 0, 0], set.instances.first.position
    assert_equal 0.92, set.instances.first.scale
    assert_equal [1.0, 1.0, 1.0, 1.0], set.instances.first.color
  end

  def test_extracts_optional_msaa_config
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
      end

      Spwgl.run(Demo, msaa: true)
    RUBY

    assert_equal true, plan.msaa
  end

  def test_class_name_and_path_do_not_select_runtime_kind
    Dir.mktmpdir do |dir|
      path_dir = File.join(dir, "03_2d_pong")
      Dir.mkdir(path_dir)
      app = File.join(path_dir, "app.rb")
      File.write(app, <<~RUBY)
        class SpritePong < Spwgl::App
        end

        Spwgl.run(SpritePong)
      RUBY

      plan = Spwgl::Codegen::GraphicsAppCompiler.compile(app)

      assert_equal "quad", plan.kind
    end
  end

  def test_reports_unknown_run_kind_and_uses_fallback
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
      end

      Spwgl.run(Demo, kind: "unknown")
    RUBY

    assert_equal "quad", plan.kind
    assert_includes plan.diagnostics.map(&:message), "Spwgl.run kind must be one of quad, cube, phong, pong, sprites, particles, post, voxels"
  end

  def test_reports_unsupported_draw_command_arguments
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          Canvas2D.draw_rect(10, dynamic_x, 30, 40, color: Color.blue)
          Canvas2D.draw_circle(10, 20)
          Canvas2D.draw_line(Vec2.new(0, 0))
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_empty plan.rects
    assert_empty plan.circles
    assert_empty plan.lines
    assert_includes plan.diagnostics.map(&:message), "unsupported Canvas2D.draw_rect arguments"
    assert_includes plan.diagnostics.map(&:message), "unsupported Canvas2D.draw_circle arguments"
    assert_includes plan.diagnostics.map(&:message), "unsupported Canvas2D.draw_line arguments"
  end

  def test_reports_unsupported_canvas_command
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          Canvas2D.draw_triangle(1, 2, 3, 4, 5, 6, color: Color.blue)
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_includes plan.diagnostics.map(&:message), "unsupported Canvas2D.draw_triangle command"
  end

  def test_extracts_draw_commands_from_local_values_and_expressions
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          x = 10
          y = x + 15
          size = 4 * 5
          start = Vec2.new(x, y)
          finish = Vec2.new(x + size, y + size)
          Canvas2D.draw_rect(x, y, size, size / 2, color: Color.blue)
          Canvas2D.draw_line(start, finish, width: size - 17, color: Color.white)
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal [10, 25, 20, 10], [plan.rects.first.x, plan.rects.first.y, plan.rects.first.w, plan.rects.first.h]
    assert_equal [10, 25, 30, 45, 3], [plan.lines.first.x1, plan.lines.first.y1, plan.lines.first.x2, plan.lines.first.y2, plan.lines.first.width]
    assert_empty plan.diagnostics
  end

  def test_extracts_state_updates_and_dynamic_draw_expressions
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          @x = 10
          @speed = 20.5
        end

        def update(dt)
          dx = @speed * dt
          @x += dx
        end

        def draw
          Canvas2D.draw_rect(@x, 20, @x + 5, 10, color: Color.blue)
          Canvas2D.draw_line(Vec2.new(@x, 0), Vec2.new(@x + 10, 10), width: @speed)
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal [["x", 10], ["speed", 20.5]], plan.states.map { |state| [state.name, state.initial] }
    assert_equal [["x", "(state.x + (state.speed * dt))"]], plan.updates.map { |update| [update.name, update.expression.js] }
    assert_equal "state.x", plan.rects.first.x.js
    assert_equal "(state.x + 5)", plan.rects.first.w.js
    assert_equal "state.x", plan.lines.first.x1.js
    assert_equal "(state.x + 10)", plan.lines.first.x2.js
    assert_equal "state.speed", plan.lines.first.width.js
    assert_empty plan.diagnostics
  end

  def test_unrolls_literal_times_loops_in_draw_commands
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          3.times do |i|
            x = i * 10
            Canvas2D.draw_rect(x, 20, 5, 6, color: Color.green)
          end
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal [0, 10, 20], plan.rects.map(&:x)
    assert_equal [20, 20, 20], plan.rects.map(&:y)
    assert_equal [[0.0, 1.0, 0.0, 1.0]], plan.rects.map(&:color).uniq
    assert_empty plan.diagnostics
  end

  def test_reports_update_state_without_setup_initial_value
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def update(dt)
          @x += dt
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_empty plan.states
    assert_empty plan.updates
    assert_includes plan.diagnostics.map(&:message), "update state @x must be initialized in setup"
  end

  def test_extracts_rgba_draw_colors
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          alpha = 0.5
          fill = Color.rgb(0.2, 0.4, 0.6)
          Canvas2D.draw_rect(1, 2, 3, 4, color: Color.hex("#ff0080"))
          Canvas2D.draw_circle(5, 6, 7, color: fill)
          Canvas2D.draw_line(Vec2.new(0, 0), Vec2.new(1, 1), color: Color.rgba(0.4, 0.5, 0.6, alpha))
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal [1.0, 0.0, 128.0 / 255.0, 1.0], plan.rects.first.color
    assert_equal [0.2, 0.4, 0.6, 1.0], plan.circles.first.color
    assert_equal [0.4, 0.5, 0.6, 0.5], plan.lines.first.color
  end

  def test_extracts_clear_from_rgb_and_rgba
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          alpha = 0.75
          background = Color.rgba(0.1, 0.2, 0.3, alpha)
          clear(background)
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal [0.1, 0.2, 0.3, 0.75], plan.clear
  end

  def test_reports_unsupported_clear_and_draw_colors
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def draw
          clear(Color.rgb(0.1, 0.2))
          Canvas2D.draw_rect(1, 2, 3, 4, color: Color.rgba(0.1, 0.2, 0.3))
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal Spwgl::Codegen::GraphicsAppCompiler::DEFAULT_CLEAR, plan.clear
    assert_equal [1.0, 0.0, 0.0, 1.0], plan.rects.first.color
    assert_includes plan.diagnostics.map(&:message), "unsupported clear color"
    assert_includes plan.diagnostics.map(&:message), "unsupported Canvas2D.draw_rect color"
  end

  def test_clear_detection_ignores_receiver_calls
    plan = compile(<<~RUBY)
      class Other
        def self.clear(_color)
        end
      end

      class Demo < Spwgl::App
        def draw
          Other.clear(Color.hex("#ffffff"))
        end
      end

      Spwgl.run(Demo)
    RUBY

    assert_equal Spwgl::Codegen::GraphicsAppCompiler::DEFAULT_CLEAR, plan.clear
  end

  def test_rejects_non_graphics_program
    assert_raises(Spwgl::Codegen::GraphicsAppCompiler::NotGraphicsApp) do
      compile('puts "hi"')
    end
  end

  private

  def compile(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "app.rb")
      File.write(path, source)
      return Spwgl::Codegen::GraphicsAppCompiler.compile(path)
    end
  end
end
