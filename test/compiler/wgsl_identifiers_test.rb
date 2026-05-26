# SPDX-License-Identifier: MIT

require_relative "../test_helper"
require "codegen/wgsl_identifiers"

class WGSLIdentifiersTest < Minitest::Test
  def test_namespace_separator_avoids_flat_class_name_collisions
    namespaced = Spwgl::Codegen::WGSLIdentifiers.entry_name("Foo::Bar")
    flat = Spwgl::Codegen::WGSLIdentifiers.entry_name("FooBar")

    assert_equal "foo_ns_bar_main", namespaced
    assert_equal "foo_bar_main", flat
    refute_equal namespaced, flat
  end
end
