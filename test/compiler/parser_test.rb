# SPDX-License-Identifier: MIT

require "tmpdir"
require_relative "../test_helper"
require "frontend/parser"

class ParserTest < Minitest::Test
  def test_parse_graph_resolves_required_files_once_in_stable_order
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "b.rb"), "class B; end\n")
      File.write(File.join(dir, "a.rb"), "require_relative './b'\nclass A; end\n")
      File.write(File.join(dir, "entry.rb"), <<~RUBY)
        require_relative "./b"
        require_relative "a"
      RUBY

      paths = Spwgl::Frontend::Parser.parse_graph(File.join(dir, "entry.rb")).map(&:path)

      assert_equal [
        File.join(dir, "entry.rb"),
        File.join(dir, "a.rb"),
        File.join(dir, "b.rb")
      ], paths
    end
  end

  def test_parse_error_includes_source_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.rb")
      File.write(path, "class Bad\n")

      error = assert_raises(Spwgl::Frontend::Parser::ParseError) do
        Spwgl::Frontend::Parser.parse(path)
      end

      assert_includes error.message, path
    end
  end

  def test_parse_graph_reports_require_cycles
    Dir.mktmpdir do |dir|
      a = File.join(dir, "a.rb")
      b = File.join(dir, "b.rb")
      File.write(a, 'require_relative "b"')
      File.write(b, 'require_relative "a"')

      error = assert_raises(Spwgl::Frontend::Parser::LoadError) do
        Spwgl::Frontend::Parser.parse_graph(a)
      end

      assert_includes error.message, "require_relative cycle detected"
      assert_includes error.message, a
      assert_includes error.message, b
    end
  end
end
