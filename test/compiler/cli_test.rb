# SPDX-License-Identifier: MIT

require "stringio"
require "tmpdir"
require_relative "../test_helper"
require "main"

class CLITest < Minitest::Test
  def test_usage_lists_supported_options
    stdout = StringIO.new

    status = Spwgl::CLI.new(["--help"], stdout: stdout, stderr: StringIO.new).run

    assert_equal 0, status
    assert_includes stdout.string, "spwgl build [--out-dir dist] <app.rb>"
    assert_includes stdout.string, "spwgl parse [--shaders] <app.rb>"
    assert_includes stdout.string, "spwgl serve [--watch]"
  end

  def test_build_supports_out_dir_and_writes_dependency_metadata
    Dir.mktmpdir do |dir|
      app = File.join(dir, "app.rb")
      dep = File.join(dir, "dep.rb")
      dist = File.join(dir, "dist")
      File.write(dep, <<~RUBY)
        class Demo < Spwgl::App
        end
      RUBY
      File.write(app, <<~RUBY)
        require_relative "dep"
        Spwgl.run(Demo, title: "Demo")
      RUBY
      stdout = StringIO.new
      stderr = StringIO.new

      without_emcc do
        status = Spwgl::CLI.new(["build", app, "--out-dir", dist], stdout: stdout, stderr: stderr).run

        assert_equal 0, status, stderr.string
      end
      metadata = JSON.parse(File.read(File.join(dist, "spwgl-build.json")))
      assert_equal File.expand_path(app), metadata.fetch("source")
      assert_includes metadata.fetch("dependencies"), File.expand_path(dep)
      assert_equal File.join(dist, "shaders.wgsl"), metadata.fetch("shader")
      assert_equal File.join(dist, "shader_manifest.json"), metadata.fetch("shader_manifest")
      assert_equal File.join(dist, "app.js"), metadata.fetch("app_js")
      assert_nil metadata.fetch("app_wasm")
      assert_equal [], metadata.fetch("wasm_exports")
      assert_kind_of Array, metadata.fetch("warnings")
      assert_equal metadata.fetch("warnings").length, metadata.fetch("warning_count")
      assert_equal 0, metadata.fetch("error_count")
      assert_path_exists File.join(dist, "shader_manifest.json")
      assert_includes stdout.string, "#{metadata.fetch("warning_count")} warnings"
      assert_includes stdout.string, "0 errors"
    end
  end

  def test_build_suppresses_type_cascade_after_ssl_errors
    Dir.mktmpdir do |dir|
      shader = File.join(dir, "shader.rb")
      dist = File.join(dir, "dist")
      File.write(shader, <<~RUBY)
        class BadFS < Spwgl::FragmentShader
          fs_out :color, Color

          def main
            values = [1.0]
            color = Vec2.new(0.0, 0.0)
          end
        end
      RUBY
      stdout = StringIO.new
      stderr = StringIO.new

      status = Spwgl::CLI.new(["build", shader, "--out-dir", dist], stdout: stdout, stderr: stderr).run

      assert_equal 1, status
      assert_includes stderr.string, "arrays are not representable in SSL"
      refute_includes stderr.string, "cannot assign Vec2 to color"
      assert_equal "0 warnings, 1 errors", stderr.string.lines.last.chomp
      refute_path_exists dist
    end
  end

  def test_build_parse_errors_include_location_and_summary
    Dir.mktmpdir do |dir|
      app = File.join(dir, "bad.rb")
      dist = File.join(dir, "dist")
      File.write(app, "class Bad\n")
      stdout = StringIO.new
      stderr = StringIO.new

      status = Spwgl::CLI.new(["build", app, "--out-dir", dist], stdout: stdout, stderr: stderr).run

      assert_equal 1, status
      assert_empty stdout.string
      assert_match(/#{Regexp.escape(app)}:1:\d+:/, stderr.string)
      assert_equal "0 warnings, 1 errors", stderr.string.lines.last.chomp
      refute_match(/from .*main\.rb/, stderr.string)
      refute_path_exists dist
    end
  end

  def test_parse_shaders_outputs_shader_debug_json
    Dir.mktmpdir do |dir|
      shader = File.join(dir, "shader.rb")
      File.write(shader, <<~RUBY)
        class DemoFS < Spwgl::FragmentShader
          fs_in :uv, Vec2
          fs_out :color, Color

          def main
            color = Color.rgba(uv.x, uv.y, 0.0, 1.0)
          end
        end
      RUBY
      stdout = StringIO.new
      stderr = StringIO.new

      status = Spwgl::CLI.new(["parse", "--shaders", shader], stdout: stdout, stderr: stderr).run
      payload = JSON.parse(stdout.string)
      shader_payload = payload.fetch("shaders").first

      assert_equal 0, status, stderr.string
      assert_equal "DemoFS", shader_payload.fetch("class_name")
      assert_equal "fragment", shader_payload.fetch("stage")
      assert_equal [{ "name" => "uv", "type" => "Vec2", "method" => "fs_in" }], shader_payload.fetch("inputs")
      assert_equal [{ "name" => "color", "type" => "Color", "method" => "fs_out" }], shader_payload.fetch("outputs")
      assert_equal ["main"], shader_payload.fetch("methods")
      assert_empty shader_payload.fetch("errors")
    end
  end

  private

  def without_emcc
    previous_path = ENV["PATH"]
    ENV["PATH"] = "/usr/bin:/bin"
    yield
  ensure
    ENV["PATH"] = previous_path
  end
end
