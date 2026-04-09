# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/mdl/types"
require_relative "../../lib/quake/mdl/reader"

class MdlReaderTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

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
end
