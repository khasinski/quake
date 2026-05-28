# frozen_string_literal: true

require_relative "../test_helper"
require "set"

class VisTest < Minitest::Test
  Vis = Quake::Bsp::Vis

  def test_decompress_all_visible_when_no_data
    result = Vis.decompress_pvs("", -1, 10)
    assert_equal Set.new(1..10), result
  end

  def test_decompress_all_visible_when_nil
    result = Vis.decompress_pvs(nil, 0, 8)
    assert_equal Set.new(1..8), result
  end

  def test_decompress_simple_pvs
    # 1 byte: 0xFF = all 8 leaves visible
    vis_data = "\xFF".b
    result = Vis.decompress_pvs(vis_data, 0, 8)
    assert_equal Set.new(1..8), result
  end

  def test_decompress_partial_visibility
    # 0b00001111 = leaves 1-4 visible, 5-8 not visible
    vis_data = "\x0F".b
    result = Vis.decompress_pvs(vis_data, 0, 8)
    assert_equal Set.new(1..4), result
  end

  def test_decompress_rle_zeros
    # 0xFF then RLE: 0x00, 0x02 = 2 zero bytes, then 0xFF
    # Byte 0: 0xFF (leaves 1-8 visible)
    # Bytes 1-2: zeros (leaves 9-24 not visible)
    # Byte 3: 0xFF (leaves 25-32 visible)
    vis_data = "\xFF\x00\x02\xFF".b
    result = Vis.decompress_pvs(vis_data, 0, 32)

    (1..8).each { |i| assert_includes result, i, "leaf #{i} should be visible" }
    (9..24).each { |i| refute_includes result, i, "leaf #{i} should not be visible" }
    (25..32).each { |i| assert_includes result, i, "leaf #{i} should be visible" }
  end

  def test_point_in_leaf_with_real_data
    level = load_level
    skip "pak0.pak not found" unless level

    # Player start should be in a valid leaf (not leaf 0 which is solid outside)
    start_pos = find_player_start(level)
    leaf_idx = Vis.point_in_leaf(level, start_pos)
    assert leaf_idx > 0, "player start should be in a non-zero leaf"
    assert leaf_idx < level.leafs.size
  end

  def test_visible_faces_returns_faces
    level = load_level
    skip "pak0.pak not found" unless level

    start_pos = find_player_start(level)
    leaf_idx = Vis.point_in_leaf(level, start_pos)
    faces = Vis.visible_faces(level, leaf_idx)

    refute_empty faces
    # Should be a subset of all faces
    assert faces.size <= level.faces.size
    # Should be significantly less than all faces (VIS culling works)
    assert faces.size < level.faces.size, "VIS should cull some faces"
  end

  def test_visible_faces_uses_quake_leaf_pvs_without_current_leaf_or_liquid_expansion
    level = Quake::Bsp::Level.new(
      vertices: [], edges: [], faces: [], surfedges: [], planes: [], nodes: [], clipnodes: [],
      texinfo: [], models: [], entities: "", lighting: "", textures: [],
      visibility: "\x02".b,
      marksurfaces: [10, 20, 30],
      leafs: [
        Quake::Bsp::Leaf.new(
          contents: Quake::Physics::CONTENTS_SOLID,
          vis_offset: 0,
          mins: nil, maxs: nil,
          first_marksurface: 0, num_marksurfaces: 1,
          ambient_levels: []
        ),
        Quake::Bsp::Leaf.new(
          contents: Quake::Physics::CONTENTS_EMPTY,
          vis_offset: 0,
          mins: nil, maxs: nil,
          first_marksurface: 1, num_marksurfaces: 1,
          ambient_levels: []
        ),
        Quake::Bsp::Leaf.new(
          contents: Quake::Physics::CONTENTS_EMPTY,
          vis_offset: 0,
          mins: nil, maxs: nil,
          first_marksurface: 2, num_marksurfaces: 1,
          ambient_levels: []
        )
      ]
    )

    assert_equal Set[30], Vis.visible_faces(level, 1)
  end

  private

  def load_level
    pak_path = File.join(__dir__, "../../data/id1/pak0.pak")
    return nil unless File.exist?(pak_path)

    pak = Quake::Pak::Reader.new(pak_path)
    data = pak.read("maps/e1m1.bsp")
    pak.close
    Quake::Bsp::Reader.new(data).parse
  end

  def find_player_start(level)
    if level.entities =~ /"classname"\s+"info_player_start".*?"origin"\s+"([^"]+)"/m
      coords = $1.split.map(&:to_f)
      Quake::Math::Vec3.new(coords[0], coords[1], coords[2])
    else
      Quake::Math::Vec3.new(0.0, 0.0, 0.0)
    end
  end
end
