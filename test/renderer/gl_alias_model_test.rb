# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/mdl/types"
require_relative "../../lib/quake/renderer/gl_alias_model"

class GLAliasModelTest < Minitest::Test
  def test_alias_texcoord_matches_quake_front_seam
    stvert = Quake::Mdl::STVert.new(on_seam: Quake::Mdl::ALIAS_ONSEAM, s: 8, t: 4)
    tri = Quake::Mdl::Triangle.new(faces_front: 1, vertex_indices: [0, 1, 2])

    s, t = Quake::Renderer::GLAliasModel.alias_texcoord(stvert, tri, skin_width: 64, skin_height: 32)

    assert_in_delta 8.5 / 64.0, s
    assert_in_delta 4.5 / 32.0, t
  end

  def test_alias_texcoord_matches_quake_back_seam
    stvert = Quake::Mdl::STVert.new(on_seam: Quake::Mdl::ALIAS_ONSEAM, s: 8, t: 4)
    tri = Quake::Mdl::Triangle.new(faces_front: 0, vertex_indices: [0, 1, 2])

    s, t = Quake::Renderer::GLAliasModel.alias_texcoord(stvert, tri, skin_width: 64, skin_height: 32)

    assert_in_delta 40.5 / 64.0, s
    assert_in_delta 4.5 / 32.0, t
  end

  def test_alias_texcoord_matches_quake_back_non_seam
    stvert = Quake::Mdl::STVert.new(on_seam: 0, s: 8, t: 4)
    tri = Quake::Mdl::Triangle.new(faces_front: 0, vertex_indices: [0, 1, 2])

    s, = Quake::Renderer::GLAliasModel.alias_texcoord(stvert, tri, skin_width: 64, skin_height: 32)

    assert_in_delta 8.5 / 64.0, s
  end

  def test_resolves_alias_frame_group_pose_like_glquake
    frames = %w[pose0 pose1 pose2].map do |name|
      Quake::Mdl::Frame.new(name: name, vertices: [], bbox_min: nil, bbox_max: nil)
    end
    group = Quake::Mdl::FrameGroup.new(frames: frames, intervals: [0.1, 0.2, 0.3])

    assert_equal "pose0", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.09).name
    assert_equal "pose1", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.10).name
    assert_equal "pose2", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.29).name
    assert_equal "pose0", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.31).name
  end

  def test_resolves_alias_skin_group_variant_like_quake
    intervals = [0.1, 0.2, 0.3]

    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(intervals, time: 0.09)
    assert_equal 1, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(intervals, time: 0.10)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(intervals, time: 0.29)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(intervals, time: 0.31)
  end

  def test_single_alias_skin_uses_first_variant
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(nil, time: 12.0)
  end

  def test_resolves_invalid_alias_skin_index_like_quake
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_index(3, -1)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_index(3, 3)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_index(3, 2)
  end
end
