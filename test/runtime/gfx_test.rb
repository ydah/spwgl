# SPDX-License-Identifier: MIT

require "open3"
require_relative "../test_helper"
require "spwgl"

class GfxTest < Minitest::Test
  def test_mesh_cube_includes_face_normals_and_uvs
    cube = Mesh.cube

    assert_equal 24, cube.positions.length
    assert_equal 36, cube.indices.length
    assert_equal cube.positions.length, cube.normals.length
    assert_equal cube.positions.length, cube.uvs.length
  end

  def test_mesh_from_vertices_validates_index_and_attribute_lengths
    positions = [Vec3.new(0, 0, 0), Vec3.new(1, 0, 0), Vec3.new(0, 1, 0)]

    assert_raises(ArgumentError) do
      Mesh.from_vertices(positions: positions, indices: [0, 1])
    end

    assert_raises(ArgumentError) do
      Mesh.from_vertices(positions: positions, indices: [0, 1, 3])
    end

    assert_raises(ArgumentError) do
      Mesh.from_vertices(positions: positions, indices: [0, 1, 2], normals: [Vec3.new(0, 0, 1)])
    end
  end

  def test_mesh_from_vertices_validates_input_shapes
    positions = [Vec3.new(0, 0, 0), Vec3.new(1, 0, 0), Vec3.new(0, 1, 0)]

    assert_equal "positions must be an Array", assert_raises(ArgumentError) {
      Mesh.from_vertices(positions: nil, indices: [0, 1, 2])
    }.message
    assert_equal "indices must be an Array", assert_raises(ArgumentError) {
      Mesh.from_vertices(positions: positions, indices: nil)
    }.message
    assert_equal "indices must contain integers", assert_raises(ArgumentError) {
      Mesh.from_vertices(positions: positions, indices: [0, 1, 2.0])
    }.message
  end

  def test_app_frame_resets_canvas_commands_each_frame
    app_class = Class.new(Spwgl::App) do
      def draw
        clear(Color.black)
        Canvas2D.draw_rect(1, 2, 3, 4, color: Color.white)
      end
    end

    app = app_class.new

    assert_equal 2, app.frame(0.016).length
    assert_equal 2, app.frame(0.016).length
  ensure
    Canvas2D.reset
  end

  def test_run_records_optional_kind_config
    Spwgl.run(Class.new(Spwgl::App), width: 320, height: 240, title: "Demo", kind: "sprites", msaa: 4)

    assert_equal({ width: 320, height: 240, title: "Demo", kind: "sprites", msaa: 4 }, Spwgl.config)
  end

  def test_material_fragment_raw_is_explicit
    material = Material.new(vertex: Object, fragment_raw: "fn fs_main() {}")
    material[:time] = 1.0

    assert material.raw_fragment?
    assert_equal "fn fs_main() {}", material.fragment_raw
    assert_nil material.fragment
    assert_equal 1.0, material[:time]
  end

  def test_material_rejects_fragment_and_raw_fragment_together
    error = assert_raises(ArgumentError) do
      Material.new(vertex: Object, fragment: Object, fragment_raw: "fn fs_main() {}")
    end

    assert_equal "Material accepts either fragment or fragment_raw, not both", error.message
  end

  def test_scene_add_returns_entry_handle
    scene = Scene.new
    node = Mesh.cube
    material = Material.new(vertex: Object)

    entry = scene.add(node, material: material)

    assert_instance_of Spwgl::Scene::Entry, entry
    assert_same node, entry.node
    assert_same material, entry.material
    assert_equal [entry], scene.nodes
  end

  def test_global_aliases_can_be_disabled
    script = <<~RUBY
      require "spwgl"
      raise "Vec2 alias installed" if Object.const_defined?(:Vec2)
      raise "Spwgl::Vec2 missing" unless Spwgl.const_defined?(:Vec2)
    RUBY

    _stdout, stderr, status = Open3.capture3(
      { "SPWGL_GLOBAL_ALIASES" => "0" },
      "ruby",
      "-I#{File.expand_path('../../runtime/ruby', __dir__)}",
      "-e",
      script
    )

    assert status.success?, stderr
  end
end
