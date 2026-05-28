# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_sky"

class GLSkyTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_precompute_sky_surfaces_uses_quake_warp_subdivision
    sky = Quake::Renderer::GLSky.allocate
    sky.instance_variable_set(:@level, sky_level)
    sky.instance_variable_set(:@sky_surfaces, [])

    sky.send(:precompute_sky_surfaces)

    surfaces = sky.instance_variable_get(:@sky_surfaces)
    assert_equal 2, surfaces.size
    assert surfaces.all? { |surf| surf[:vertices].map(&:x).max - surf[:vertices].map(&:x).min == 128.0 }
    assert_equal [0], surfaces.map { |surf| surf[:face_index] }.uniq
  end

  private

  def sky_level
    texture = Quake::Bsp::MipTex.new(
      name: "sky4",
      width: 256,
      height: 128,
      offsets: [0, 0, 0, 0],
      pixels: nil,
      anim_total: 0,
      anim_min: 0,
      anim_max: 0,
      anim_next: nil,
      alternate_anims: nil
    )
    texinfo = Quake::Bsp::TexInfo.new(
      s_vec: Vec3.new(1.0, 0.0, 0.0),
      s_offset: 0.0,
      t_vec: Vec3.new(0.0, 1.0, 0.0),
      t_offset: 0.0,
      miptex_index: 0,
      flags: 0
    )
    face = Quake::Bsp::Face.new(
      plane_index: 0,
      side: 0,
      first_edge: 0,
      num_edges: 4,
      texinfo_index: 0,
      styles: [0, 255, 255, 255],
      light_offset: -1,
      flags: 0,
      texture_mins: nil,
      extents: nil
    )

    Quake::Bsp::Level.new(
      vertices: [
        Vec3.new(0.0, 0.0, 0.0),
        Vec3.new(256.0, 0.0, 0.0),
        Vec3.new(256.0, 64.0, 0.0),
        Vec3.new(0.0, 64.0, 0.0)
      ],
      edges: [
        Quake::Bsp::Edge.new(v0: 0, v1: 1),
        Quake::Bsp::Edge.new(v0: 1, v1: 2),
        Quake::Bsp::Edge.new(v0: 2, v1: 3),
        Quake::Bsp::Edge.new(v0: 3, v1: 0)
      ],
      faces: [face],
      surfedges: [0, 1, 2, 3],
      planes: [],
      nodes: [],
      leafs: [],
      clipnodes: [],
      texinfo: [texinfo],
      models: [],
      marksurfaces: [],
      entities: [],
      visibility: nil,
      lighting: nil,
      textures: [texture]
    )
  end
end
