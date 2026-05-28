# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/mdl/types"
require_relative "../../lib/quake/mdl/reader"

class MdlReaderTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")
  IDPOLYHEADER = 0x4F504449

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
    @pak = Quake::Pak::Reader.new(PAK_PATH)
  end

  def teardown
    @pak&.close
  end

  def test_loads_soldier_model
    data = @pak.read("progs/soldier.mdl")
    model = Quake::Mdl::Reader.new(data).parse

    assert_kind_of Quake::Mdl::Model, model
    assert model.skin_width > 0
    assert model.skin_height > 0
    refute_empty model.skins
    refute_empty model.stverts
    refute_empty model.triangles
    refute_empty model.frames
  end

  def test_loads_armor_model
    data = @pak.read("progs/armor.mdl")
    model = Quake::Mdl::Reader.new(data).parse

    assert model.triangles.size > 0
    assert model.frames.size >= 1
  end

  def test_vertex_decompression
    data = @pak.read("progs/soldier.mdl")
    model = Quake::Mdl::Reader.new(data).parse

    frame = model.frames.first
    frame = frame.frames.first if frame.is_a?(Quake::Mdl::FrameGroup)

    v = frame.vertices.first
    # Decompress: world = v * scale + scale_origin
    world_x = v.x * model.scale.x + model.scale_origin.x
    world_y = v.y * model.scale.y + model.scale_origin.y
    world_z = v.z * model.scale.z + model.scale_origin.z

    # Should produce reasonable world coordinates (not infinity or NaN)
    refute world_x.nan?
    refute world_y.nan?
    refute world_z.nan?
    assert world_x.abs < 10000
  end

  def test_frame_names
    data = @pak.read("progs/soldier.mdl")
    model = Quake::Mdl::Reader.new(data).parse

    frame = model.frames.first
    frame = frame.frames.first if frame.is_a?(Quake::Mdl::FrameGroup)

    refute_empty frame.name
  end

  def test_triangle_indices_valid
    data = @pak.read("progs/soldier.mdl")
    model = Quake::Mdl::Reader.new(data).parse

    model.triangles.each do |tri|
      tri.vertex_indices.each do |idx|
        assert idx >= 0
        assert idx < model.stverts.size, "vertex index #{idx} out of range"
      end
    end
  end

  def test_skin_data_size
    data = @pak.read("progs/soldier.mdl")
    model = Quake::Mdl::Reader.new(data).parse

    expected_size = model.skin_width * model.skin_height
    model.skins.each do |variants|
      variants.each do |pixels|
        assert_equal expected_size, pixels.bytesize
      end
    end
  end

  def test_rejects_alias_skinwidth_not_multiple_of_four_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(skinwidth: 3)).parse
    end

    assert_match(/skinwidth not multiple of 4/, error.message)
  end

  def test_rejects_wrong_alias_version_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(version: 7)).parse
    end

    assert_match(/wrong version number \(7 should be 6\)/, error.message)
  end

  def test_rejects_alias_model_without_vertices_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(numverts: 0)).parse
    end

    assert_match(/no vertices/, error.message)
  end

  def test_rejects_alias_model_without_skins_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(numskins: 0)).parse
    end

    assert_match(/Invalid # of skins: 0/, error.message)
  end

  def test_rejects_alias_skin_taller_than_quake_lbm_height
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(skinheight: 481)).parse
    end

    assert_match(/skin taller than 480/, error.message)
  end

  def test_rejects_alias_model_with_too_many_vertices_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(numverts: 2001)).parse
    end

    assert_match(/too many vertices/, error.message)
  end

  def test_rejects_alias_model_without_triangles_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(numtris: 0)).parse
    end

    assert_match(/no triangles/, error.message)
  end

  def test_rejects_alias_model_without_frames_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_header(numframes: 0)).parse
    end

    assert_match(/Invalid # of frames: 0/, error.message)
  end

  def test_rejects_alias_skin_group_with_nonpositive_interval_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_with_skin_group_interval(0.0)).parse
    end

    assert_match(/Mod_LoadAliasSkinGroup: interval<=0/, error.message)
  end

  def test_rejects_alias_frame_group_with_nonpositive_interval_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Mdl::Reader.new(mdl_with_frame_group_interval(0.0)).parse
    end

    assert_match(/Mod_LoadAliasGroup: interval<=0/, error.message)
  end

  def test_preserves_alias_skin_group_intervals_like_quake
    model = Quake::Mdl::Reader.new(mdl_with_skin_group_intervals([0.1, 0.2, 0.3])).parse

    assert_equal ["\x00\x01\x01\x01", "\x00\x02\x02\x02", "\x00\x03\x03\x03"], model.skins.first
    assert_equal [0.1, 0.2, 0.3], model.skin_intervals.first.map { |interval| interval.round(6) }
  end

  def test_flood_fills_alias_skin_background_like_quake
    model = Quake::Mdl::Reader.new(
      mdl_header(skinwidth: 4, skinheight: 1) +
      [0].pack("V") +
      "\x09\x07\x07\x07".b +
      minimal_geometry_and_single_frame
    ).parse

    assert_equal "\x07\x07\x07\x07".b, model.skins.first.first
  end

  def test_leaves_alias_skin_when_fill_color_is_quake_visited_marker
    model = Quake::Mdl::Reader.new(
      mdl_header(skinwidth: 4, skinheight: 1) +
      [0].pack("V") +
      "\xff\x07\x07\x07".b +
      minimal_geometry_and_single_frame
    ).parse

    assert_equal "\xff\x07\x07\x07".b, model.skins.first.first
  end

  def test_scales_alias_model_size_like_quake
    model = Quake::Mdl::Reader.new(mdl_model(size: 22.0)).parse

    assert_in_delta 2.0, model.size
  end

  def test_sets_alias_model_bounds_like_quake
    model = Quake::Mdl::Reader.new(mdl_model(size: 1.0)).parse

    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -16.0), model.mins
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 16.0), model.maxs
  end

  private

  def mdl_header(
    version: 6,
    numskins: 1,
    skinwidth: 4,
    skinheight: 1,
    numverts: 1,
    numtris: 1,
    numframes: 1,
    size: 1.0
  )
    [
      IDPOLYHEADER, version,
      1.0, 1.0, 1.0,
      0.0, 0.0, 0.0,
      1.0,
      0.0, 0.0, 0.0,
      numskins, skinwidth, skinheight,
      numverts, numtris, numframes,
      0, 0,
      size
    ].pack("VVeeeeeeeeeeVVVVVVVVe")
  end

  def mdl_with_skin_group_interval(interval)
    mdl_header +
      [1, 1, interval].pack("VVe") +
      ("\x01" * 4) +
      minimal_geometry_and_single_frame
  end

  def mdl_with_skin_group_intervals(intervals)
    pixels = intervals.each_index.map { |i| "\x00".b + ((i + 1).chr.b * 3) }.join
    mdl_header + [1, intervals.size].pack("VV") + intervals.pack("e*") + pixels + minimal_geometry_and_single_frame
  end

  def mdl_with_frame_group_interval(interval)
    mdl_header +
      single_skin +
      minimal_stverts_and_triangles +
      [1, 1].pack("VV") +
      trivertx +
      trivertx(1, 1, 1) +
      [interval].pack("e") +
      single_frame
  end

  def mdl_model(size:)
    mdl_header(size: size) + single_skin + minimal_geometry_and_single_frame
  end

  def minimal_geometry_and_single_frame
    single_stvert + single_triangle + [0].pack("V") + single_frame
  end

  def minimal_stverts_and_triangles
    single_stvert + single_triangle
  end

  def single_skin
    [0].pack("V") + ("\x01" * 4)
  end

  def single_stvert
    [0, 0, 0].pack("l<3")
  end

  def single_triangle
    [0, 0, 0, 0].pack("l<4")
  end

  def single_frame
    trivertx + trivertx(1, 1, 1) + "frame0".ljust(16, "\0") + trivertx
  end

  def trivertx(x = 0, y = 0, z = 0, normal_index = 0)
    [x, y, z, normal_index].pack("C4")
  end
end
