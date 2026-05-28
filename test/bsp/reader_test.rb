# frozen_string_literal: true

require_relative "../test_helper"

class BspReaderTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
    pak = Quake::Pak::Reader.new(PAK_PATH)
    data = pak.read("maps/e1m1.bsp")
    pak.close
    @level = Quake::Bsp::Reader.new(data).parse
  end

  def test_parses_vertices
    refute_empty @level.vertices
    assert_kind_of Quake::Math::Vec3, @level.vertices.first
  end

  def test_parses_faces
    refute_empty @level.faces
    face = @level.faces.first
    assert_kind_of Quake::Bsp::Face, face
    assert face.num_edges > 0
  end

  def test_parses_planes
    refute_empty @level.planes
    plane = @level.planes.first
    assert_kind_of Quake::Bsp::Plane, plane
    assert_kind_of Quake::Math::Vec3, plane.normal
  end

  def test_parses_nodes
    refute_empty @level.nodes
    node = @level.nodes.first
    assert_equal 2, node.children.size
  end

  def test_parses_leafs
    refute_empty @level.leafs
    leaf = @level.leafs.first
    assert_kind_of Quake::Bsp::Leaf, leaf
  end

  def test_parses_textures
    textures = @level.textures.compact
    refute_empty textures
    tex = textures.first
    assert_kind_of Quake::Bsp::MipTex, tex
    assert tex.width > 0
    assert tex.height > 0
    refute_nil tex.pixels
  end

  def test_parses_entities
    refute_empty @level.entities
    assert_includes @level.entities, "info_player_start"
  end

  def test_has_visibility_data
    refute_empty @level.visibility
  end

  def test_has_lighting_data
    refute_empty @level.lighting
  end

  def test_parses_clipnodes
    refute_empty @level.clipnodes
    cn = @level.clipnodes.first
    assert_kind_of Quake::Bsp::ClipNode, cn
    assert_equal 2, cn.children.size
  end

  def test_exposes_quake_clip_hull_bounds
    hull1 = @level.hulls[1]
    hull2 = @level.hulls[2]

    assert_equal 0, hull1.first_clipnode
    assert_equal @level.clipnodes.size - 1, hull1.last_clipnode
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), hull1.clip_mins
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), hull1.clip_maxs

    assert_equal 0, hull2.first_clipnode
    assert_equal @level.clipnodes.size - 1, hull2.last_clipnode
    assert_equal Quake::Math::Vec3.new(-32.0, -32.0, -24.0), hull2.clip_mins
    assert_equal Quake::Math::Vec3.new(32.0, 32.0, 64.0), hull2.clip_maxs
  end

  def test_parses_models
    refute_empty @level.models
    model = @level.models.first
    assert_kind_of Quake::Bsp::Model, model
    assert model.num_faces > 0
  end

  def test_parses_marksurfaces
    refute_empty @level.marksurfaces
  end

  def test_parses_texinfo
    refute_empty @level.texinfo
    ti = @level.texinfo.first
    assert_kind_of Quake::Bsp::TexInfo, ti
    assert_kind_of Quake::Math::Vec3, ti.s_vec
  end
end

class BspReaderValidationTest < Minitest::Test
  LUMP_FACES = Quake::Bsp::Reader::LUMP_FACES
  LUMP_TEXINFO = Quake::Bsp::Reader::LUMP_TEXINFO
  LUMP_TEXTURES = Quake::Bsp::Reader::LUMP_TEXTURES
  LUMP_VERTICES = Quake::Bsp::Reader::LUMP_VERTICES
  LUMP_EDGES = Quake::Bsp::Reader::LUMP_EDGES
  LUMP_SURFEDGES = Quake::Bsp::Reader::LUMP_SURFEDGES
  LUMP_MODELS = Quake::Bsp::Reader::LUMP_MODELS
  LUMP_MARKSURFACES = Quake::Bsp::Reader::LUMP_MARKSURFACES
  LUMP_ENTITIES = Quake::Bsp::Reader::LUMP_ENTITIES
  LUMP_VISIBILITY = Quake::Bsp::Reader::LUMP_VISIBILITY
  LUMP_LIGHTING = Quake::Bsp::Reader::LUMP_LIGHTING
  LUMP_PLANES = Quake::Bsp::Reader::LUMP_PLANES

  def test_rejects_wrong_bsp_version_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(bsp_header(version: 30)).parse
    end

    assert_match(/wrong version number \(30 should be 29\)/, error.message)
  end

  def test_rejects_fractional_vertex_lump_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(bsp_with_lump(LUMP_VERTICES, "\0")).parse
    end

    assert_match(/funny lump size/, error.message)
  end

  def test_rejects_fractional_marksurface_lump_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(bsp_with_lump(LUMP_MARKSURFACES, "\0")).parse
    end

    assert_match(/funny lump size/, error.message)
  end

  def test_plane_signbits_match_quake_negative_normal_bits
    level = Quake::Bsp::Reader.new(
      bsp_with_lump(LUMP_PLANES, bsp_plane(normal: [-1.0, 2.0, -3.0]))
    ).parse

    assert_equal 0b101, level.planes.first.signbits
  end

  def test_spreads_submodel_bounds_by_one_unit_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lump(
        LUMP_MODELS,
        bsp_model(mins: [10.0, 20.0, 30.0], maxs: [40.0, 50.0, 60.0])
      )
    ).parse

    assert_equal Quake::Math::Vec3.new(9.0, 19.0, 29.0), level.models.first.mins
    assert_equal Quake::Math::Vec3.new(41.0, 51.0, 61.0), level.models.first.maxs
  end

  def test_rejects_non_16_aligned_texture_dimensions_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lump(LUMP_TEXTURES, texture_lump(width: 15, height: 16))
      ).parse
    end

    assert_match(/not 16 aligned/, error.message)
  end

  def test_rejects_bad_animating_texture_name_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lump(
          LUMP_TEXTURES,
          texture_lump(width: 16, height: 16, name: "+Kbad")
        )
      ).parse
    end

    assert_equal "Bad animating texture +Kbad", error.message
  end

  def test_rejects_later_bad_animating_texture_name_with_base_name_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lump(
          LUMP_TEXTURES,
          texture_lump(
            textures: [
              { name: "+0slime", width: 16, height: 16 },
              { name: "+Kslime", width: 16, height: 16 }
            ]
          )
        )
      ).parse
    end

    assert_equal "Bad animating texture +0slime", error.message
  end

  def test_rejects_missing_animating_texture_frame_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lump(
          LUMP_TEXTURES,
          texture_lump(
            textures: [
              { name: "+0slime", width: 16, height: 16 },
              { name: "+2slime", width: 16, height: 16 }
            ]
          )
        )
      ).parse
    end

    assert_equal "Missing frame 1 of +0slime", error.message
  end

  def test_sequences_animating_texture_frames_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lump(
        LUMP_TEXTURES,
        texture_lump(
          textures: [
            { name: "+0slime", width: 16, height: 16 },
            { name: "+1slime", width: 16, height: 16 }
          ]
        )
      )
    ).parse

    first, second = level.textures
    assert_equal [4, 0, 2, 1, nil],
                 [first.anim_total, first.anim_min, first.anim_max,
                  first.anim_next, first.alternate_anims]
    assert_equal [4, 2, 4, 0, nil],
                 [second.anim_total, second.anim_min, second.anim_max,
                  second.anim_next, second.alternate_anims]
  end

  def test_sequences_alternate_animating_texture_frames_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lump(
        LUMP_TEXTURES,
        texture_lump(
          textures: [
            { name: "+0lava", width: 16, height: 16 },
            { name: "+1lava", width: 16, height: 16 },
            { name: "+Alava", width: 16, height: 16 },
            { name: "+Blava", width: 16, height: 16 }
          ]
        )
      )
    ).parse

    normal0, normal1, alternate0, alternate1 = level.textures
    assert_equal [4, 0, 2, 1, 2],
                 [normal0.anim_total, normal0.anim_min, normal0.anim_max,
                  normal0.anim_next, normal0.alternate_anims]
    assert_equal [4, 2, 4, 0, 2],
                 [normal1.anim_total, normal1.anim_min, normal1.anim_max,
                  normal1.anim_next, normal1.alternate_anims]
    assert_equal [4, 0, 2, 3, 0],
                 [alternate0.anim_total, alternate0.anim_min,
                  alternate0.anim_max, alternate0.anim_next,
                  alternate0.alternate_anims]
    assert_equal [4, 2, 4, 2, 0],
                 [alternate1.anim_total, alternate1.anim_min,
                  alternate1.anim_max, alternate1.anim_next,
                  alternate1.alternate_anims]
  end

  def test_rejects_marksurface_index_past_loaded_faces_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lumps(
          LUMP_FACES => "\0" * 20,
          LUMP_MARKSURFACES => [1].pack("v")
        )
      ).parse
    end

    assert_match(/bad surface number/, error.message)
  end

  def test_rejects_non_special_surface_extents_over_256_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lumps(face_extent_lumps(texinfo_flags: 0, max_s: 272.0))
      ).parse
    end

    assert_equal "Bad surface extents", error.message
  end

  def test_allows_special_surface_extents_over_256_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lumps(face_extent_lumps(texinfo_flags: 1, max_s: 272.0))
    ).parse

    assert_equal 1, level.faces.size
  end

  def test_calculates_surface_extents_and_planeback_flag_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lumps(face_extent_lumps(texinfo_flags: 0, max_s: 128.0, side: 1))
    ).parse

    face = level.faces.first
    assert_equal Quake::Bsp::Face::SURF_PLANEBACK, face.flags
    assert_equal [0, 0], face.texture_mins
    assert_equal [128, 0], face.extents
  end

  def test_sets_sky_surface_flags_by_texture_name_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lumps(
        face_extent_lumps(texinfo_flags: 1, max_s: 128.0, texture_name: "sky4")
      )
    ).parse

    assert_equal(
      Quake::Bsp::Face::SURF_DRAWSKY | Quake::Bsp::Face::SURF_DRAWTILED,
      level.faces.first.flags
    )
  end

  def test_sets_turbulent_surface_flags_and_extents_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lumps(
        face_extent_lumps(texinfo_flags: 1, max_s: 128.0, texture_name: "*water")
      )
    ).parse

    face = level.faces.first
    assert_equal(
      Quake::Bsp::Face::SURF_DRAWTURB | Quake::Bsp::Face::SURF_DRAWTILED,
      face.flags
    )
    assert_equal [-8192, -8192], face.texture_mins
    assert_equal [16384, 16384], face.extents
  end

  def test_rejects_texinfo_miptex_index_past_loaded_textures_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Bsp::Reader.new(
        bsp_with_lumps(
          LUMP_TEXTURES => texture_lump(width: 16, height: 16),
          LUMP_TEXINFO => texinfo(miptex_index: 1)
        )
      ).parse
    end

    assert_match(/miptex >= loadmodel->numtextures/, error.message)
  end

  def test_clears_texinfo_flags_without_texture_lump_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lump(LUMP_TEXINFO, texinfo(miptex_index: 0, flags: 1))
    ).parse

    assert_equal 0, level.texinfo.first.flags
  end

  def test_clears_texinfo_flags_for_missing_texture_slot_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lumps(
        LUMP_TEXTURES => missing_texture_lump,
        LUMP_TEXINFO => texinfo(miptex_index: 0, flags: 1)
      )
    ).parse

    assert_equal 0, level.texinfo.first.flags
  end

  def test_texinfo_mipadjust_matches_quake_scale_thresholds
    level = Quake::Bsp::Reader.new(
      bsp_with_lump(
        LUMP_TEXINFO,
        [
          texinfo(miptex_index: 0, s_vec: [0.25, 0.0, 0.0],
                  t_vec: [0.25, 0.0, 0.0]),
          texinfo(miptex_index: 0, s_vec: [0.4, 0.0, 0.0],
                  t_vec: [0.4, 0.0, 0.0]),
          texinfo(miptex_index: 0, s_vec: [0.75, 0.0, 0.0],
                  t_vec: [0.75, 0.0, 0.0]),
          texinfo(miptex_index: 0, s_vec: [1.0, 0.0, 0.0],
                  t_vec: [1.0, 0.0, 0.0])
        ].join
      )
    ).parse

    assert_equal [4, 3, 2, 1], level.texinfo.map(&:mipadjust)
  end

  def test_preserves_entity_lump_nul_terminator_like_quake
    entity_lump = "{ \"classname\" \"worldspawn\" }\0{ \"classname\" \"info_player_start\" }"
    level = Quake::Bsp::Reader.new(bsp_with_lump(LUMP_ENTITIES, entity_lump)).parse

    assert_equal entity_lump, level.entities
    entities = Quake::EntityParser.parse(level.entities)
    assert_equal 1, entities.size
    assert_equal "worldspawn", entities.first.classname
  end

  def test_empty_visibility_and_lighting_lumps_are_nil_like_quake
    level = Quake::Bsp::Reader.new(
      bsp_with_lumps(
        LUMP_VISIBILITY => "",
        LUMP_LIGHTING => ""
      )
    ).parse

    assert_nil level.visibility
    assert_nil level.lighting
  end

  def test_empty_entity_lump_is_nil_like_quake
    level = Quake::Bsp::Reader.new(bsp_with_lump(LUMP_ENTITIES, "")).parse

    assert_nil level.entities
    assert_empty Quake::EntityParser.parse(level.entities)
  end

  private

  def bsp_with_lump(index, bytes)
    bsp_with_lumps(index => bytes)
  end

  def bsp_header(version: Quake::Bsp::Reader::BSP_VERSION)
    [version].pack("l<") + ([0, 0] * Quake::Bsp::Reader::NUM_LUMPS).pack("l<*")
  end

  def bsp_with_lumps(lump_bytes)
    lumps = Array.new(Quake::Bsp::Reader::NUM_LUMPS) { [0, 0] }
    offset = 4 + Quake::Bsp::Reader::NUM_LUMPS * 8
    body = +""

    lump_bytes.sort.each do |index, bytes|
      lumps[index] = [offset + body.bytesize, bytes.bytesize]
      body << bytes
    end

    [Quake::Bsp::Reader::BSP_VERSION].pack("l<") +
      lumps.flatten.pack("l<*") +
      body
  end

  def bsp_model(mins:, maxs:)
    [
      *mins,
      *maxs,
      0.0, 0.0, 0.0,
      0, 0, 0, 0,
      0, 0, 0
    ].pack("e9l<7")
  end

  def bsp_plane(normal:, dist: 0.0, type: 0)
    [*normal, dist, type].pack("e4l<")
  end

  def face_extent_lumps(texinfo_flags:, max_s:, side: 0, texture_name: "badtex")
    {
      LUMP_TEXTURES => texture_lump(width: 16, height: 16, name: texture_name),
      LUMP_TEXINFO => texinfo(miptex_index: 0, flags: texinfo_flags),
      LUMP_VERTICES => [0.0, 0.0, 0.0, max_s, 0.0, 0.0].pack("e6"),
      LUMP_EDGES => [0, 1, 1, 0].pack("v4"),
      LUMP_SURFEDGES => [0, 1].pack("l<2"),
      LUMP_FACES => bsp_face(first_edge: 0, num_edges: 2, texinfo_index: 0,
                             side: side)
    }
  end

  def bsp_face(first_edge:, num_edges:, texinfo_index:, plane_index: 0, side: 0)
    [
      plane_index, side, first_edge, num_edges, texinfo_index,
      255, 255, 255, 255, -1
    ].pack("s<2l<s<2C4l<")
  end

  def texture_lump(width: 16, height: 16, name: "badtex", textures: nil)
    textures ||= [{ name: name, width: width, height: height }]
    directory_size = 4 + textures.size * 4
    body = +""
    offsets = textures.map do |texture|
      texture_offset = directory_size + body.bytesize
      body << mip_texture(**texture)
      texture_offset
    end

    [textures.size, *offsets].pack("l<*") + body
  end

  def mip_texture(name:, width:, height:)
    mip_offsets = [40, 40 + width * height, 40, 40]
    [
      name,
      width,
      height,
      *mip_offsets
    ].pack("a16V6") + ("\0" * (width * height))
  end

  def missing_texture_lump
    [1, -1].pack("l<2")
  end

  def texinfo(miptex_index:, flags: 0, s_vec: [1.0, 0.0, 0.0],
              t_vec: [0.0, 1.0, 0.0])
    [
      *s_vec, 0.0,
      *t_vec, 0.0,
      miptex_index, flags
    ].pack("e8l<2")
  end
end
