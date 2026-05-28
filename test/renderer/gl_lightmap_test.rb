# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_lightmap"

class GLLightmapTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_lightstyle_animation_matches_quake_scale_values
    lightmap = Quake::Renderer::GLLightmap.new(lightmap_level([0, 255, 255, 255]), nil)

    values = lightmap.animate_lightstyles(0.2)

    assert_equal 264, values[0]
    assert_equal 286, values[1]
    assert_equal 0, values[63]
    assert_equal 256, values[32]
  end

  def test_default_lightstyles_match_quake_worldspawn_table
    lightstyles = Quake::Renderer::GLLightmap.default_lightstyles
    expected = {
      0 => "m",
      1 => "mmnmmommommnonmmonqnmmo",
      2 => "abcdefghijklmnopqrstuvwxyzyxwvutsrqponmlkjihgfedcba",
      3 => "mmmmmaaaaammmmmaaaaaabcdefgabcdefg",
      4 => "mamamamamama",
      5 => "jklmnopqrstuvwxyzyxwvutsrqponmlkj",
      6 => "nmonqnmomnmomomno",
      7 => "mmmaaaabcdefgmmmmaaaammmaamm",
      8 => "mmmaaammmaaammmabcdefaaaammmmabcdefmmmaaaa",
      9 => "aaaaaaaazzzzzzzz",
      10 => "mmamammmmammamamaaamammma",
      11 => "abcdefghijklmnopqrrqponmlkjihgfedcba",
      63 => "a"
    }

    assert_equal Quake::Renderer::GLLightmap::MAX_LIGHTSTYLES, lightstyles.length
    expected.each { |style, map| assert_equal map, lightstyles[style] }
    ((12..31).to_a + (32..62).to_a).each { |style| assert_nil lightstyles[style] }
  end

  def test_build_face_lightmap_uses_quake_default_lightstyle_values
    level = lightmap_level([0, 1, 255, 255], lighting: ([10] * 4 + [20] * 4).pack("C*"))
    lightmap = Quake::Renderer::GLLightmap.new(level, nil)

    lightmap.send(:allocate_block)
    lightmap.send(:build_face_lightmap, level.faces.first, 0)

    pixels = lightmap.instance_variable_get(:@block_pixels).first
    assert_equal 0, pixels.getbyte(0)
    assert_equal 0, pixels.getbyte(1)
    assert_equal 0, pixels.getbyte(2)
    assert_equal 194, pixels.getbyte(3)
  end

  def test_build_face_lightmap_uses_supplied_quake_lightstyle_maps
    level = lightmap_level([32, 255, 255, 255], lighting: ([10] * 4).pack("C*"))
    lightmap = Quake::Renderer::GLLightmap.new(level, nil, lightstyles: supplied_lightstyle(32, "a"))

    lightmap.send(:allocate_block)
    lightmap.send(:build_face_lightmap, level.faces.first, 0)

    pixels = lightmap.instance_variable_get(:@block_pixels).first
    assert_equal 255, pixels.getbyte(3)
  end

  def test_update_rebuilds_lightmap_when_quake_style_animation_changes
    level = lightmap_level([1, 255, 255, 255], lighting: ([10] * 4).pack("C*"))
    lightmap = Quake::Renderer::GLLightmap.new(level, nil)
    lightmap.send(:allocate_block)
    lightmap.send(:build_face_lightmap, level.faces.first, 0)
    pixels = lightmap.instance_variable_get(:@block_pixels).first
    assert_equal 235, pixels.getbyte(3)

    assert lightmap.update(0.2)

    assert_equal 233, pixels.getbyte(3)
  end

  def test_update_applies_changed_toggle_lightstyle_maps
    level = lightmap_level([32, 255, 255, 255], lighting: ([10] * 4).pack("C*"))
    lightmap = Quake::Renderer::GLLightmap.new(level, nil, lightstyles: supplied_lightstyle(32, "a"))
    lightmap.send(:allocate_block)
    lightmap.send(:build_face_lightmap, level.faces.first, 0)
    pixels = lightmap.instance_variable_get(:@block_pixels).first
    assert_equal 255, pixels.getbyte(3)

    assert lightmap.update(0.0, lightstyles: supplied_lightstyle(32, "m"))

    assert_equal 235, pixels.getbyte(3)
  end

  def test_build_face_lightmap_inverts_rgba_values_like_glquake_blend_path
    level = lightmap_level([32, 255, 255, 255], lighting: [128, 64, 32, 0].pack("C*"))
    lightmap = Quake::Renderer::GLLightmap.new(level, nil)

    lightmap.send(:allocate_block)
    lightmap.send(:build_face_lightmap, level.faces.first, 0)

    pixels = lightmap.instance_variable_get(:@block_pixels).first
    assert_equal [0, 127, 191, 255], [
      pixels.getbyte(3),
      pixels.getbyte(7),
      pixels.getbyte(515),
      pixels.getbyte(519)
    ]
  end

  def test_update_skips_rebuild_when_quake_lightstyle_values_do_not_change
    level = lightmap_level([0, 255, 255, 255], lighting: ([10] * 4).pack("C*"))
    lightmap = Quake::Renderer::GLLightmap.new(level, nil)
    lightmap.send(:allocate_block)
    lightmap.send(:build_face_lightmap, level.faces.first, 0)

    refute lightmap.update(0.0)
  end

  private

  def supplied_lightstyle(style, map)
    Array.new(Quake::Renderer::GLLightmap::MAX_LIGHTSTYLES).tap { |styles| styles[style] = map }
  end

  def lightmap_level(styles, lighting: ([10] * 4).pack("C*"))
    vertices = [
      Vec3.new(0.0, 0.0, 0.0),
      Vec3.new(16.0, 0.0, 0.0),
      Vec3.new(16.0, 16.0, 0.0),
      Vec3.new(0.0, 16.0, 0.0)
    ]
    Quake::Bsp::Level.new(
      vertices: vertices,
      edges: [
        Quake::Bsp::Edge.new(v0: 0, v1: 1),
        Quake::Bsp::Edge.new(v0: 1, v1: 2),
        Quake::Bsp::Edge.new(v0: 2, v1: 3),
        Quake::Bsp::Edge.new(v0: 3, v1: 0)
      ],
      faces: [
        Quake::Bsp::Face.new(
          plane_index: 0,
          side: 0,
          first_edge: 0,
          num_edges: 4,
          texinfo_index: 0,
          styles: styles,
          light_offset: 0,
          flags: 0,
          texture_mins: nil,
          extents: nil
        )
      ],
      surfedges: [0, 1, 2, 3],
      planes: [],
      nodes: [],
      leafs: [],
      clipnodes: [],
      texinfo: [
        Quake::Bsp::TexInfo.new(
          s_vec: Vec3.new(1.0, 0.0, 0.0),
          s_offset: 0.0,
          t_vec: Vec3.new(0.0, 1.0, 0.0),
          t_offset: 0.0,
          miptex_index: 0,
          flags: 0
        )
      ],
      models: [],
      marksurfaces: [],
      entities: "",
      visibility: "",
      lighting: lighting,
      textures: []
    )
  end
end
