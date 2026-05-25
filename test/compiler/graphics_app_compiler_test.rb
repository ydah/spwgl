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
    assert_equal ["blue", "white"], plan.rects.map(&:color)
    assert_equal 1, plan.circles.length
    assert_equal "green", plan.circles.first.color
    assert_equal 1, plan.lines.length
    assert_equal [1, 2, 20, 30, 3], [plan.lines.first.x1, plan.lines.first.y1, plan.lines.first.x2, plan.lines.first.y2, plan.lines.first.width]
  end

  def test_detects_cube_and_phong_from_setup_body
    plan = compile(<<~RUBY)
      class Demo < Spwgl::App
        def setup
          @cube = Mesh.cube
          @material = Material.new(vertex: PhongVS, fragment: PhongFS)
        end
      end

      Spwgl.run(Demo, width: 800, height: 600, title: "Phong")
    RUBY

    assert_equal "phong", plan.kind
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
      assert_equal "green", plan.rects.first.color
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
