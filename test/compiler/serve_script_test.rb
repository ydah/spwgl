# SPDX-License-Identifier: MIT

require "open3"
require_relative "../test_helper"

class ServeScriptTest < Minitest::Test
  def test_serve_script_is_valid_ruby
    _stdout, stderr, status = Open3.capture3("ruby", "-c", script_path)

    assert status.success?, stderr
  end

  def test_serve_script_sets_web_asset_mime_types
    script = File.read(script_path)

    assert_includes script, 'DefaultMimeTypes["wasm"] = "application/wasm"'
    assert_includes script, 'DefaultMimeTypes["wgsl"] = "text/plain; charset=utf-8"'
    assert_includes script, 'DefaultMimeTypes["js"] = "text/javascript; charset=utf-8"'
  end

  def test_serve_script_prints_startup_context
    script = File.read(script_path)

    assert_includes script, 'puts "spwgl serving http://127.0.0.1:#{port}"'
    assert_includes script, 'puts "source: #{metadata[\'source\']}"'
    assert_includes script, 'puts "dist: #{dist}"'
    assert_includes script, 'puts "watch: #{watch ? \'enabled\' : \'disabled\'}"'
  end

  def test_watch_rebuild_is_debounced
    script = File.read(script_path)

    assert_includes script, "DEBOUNCE_SECONDS = 0.2"
    assert_operator script.index("sleep DEBOUNCE_SECONDS"), :<, script.index('system(File.join(root, "bin", "spwgl"), "build", source)')
  end

  def test_watch_rebuild_error_is_reported_to_dev_endpoint
    script = File.read(script_path)

    assert_includes script, 'build_error_path = File.join(dist, "spwgl-build-error.txt")'
    assert_includes script, "error = File.exist?(build_error_path) ? File.read(build_error_path) : nil"
    assert_includes script, "JSON.generate({ mtime: timestamp, watch: watch, error: error })"
    assert_includes script, "File.write(build_error_path, message)"
    assert_includes script, "FileUtils.rm_f(build_error_path)"
  end

  private

  def script_path
    File.expand_path("../../bin/spwgl-serve", __dir__)
  end
end
