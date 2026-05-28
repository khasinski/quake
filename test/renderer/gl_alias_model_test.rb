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

  def test_resolves_invalid_alias_frame_index_like_glquake
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_frame_index(3, -1)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_frame_index(3, 3)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_frame_index(3, 2)
  end

  def test_resolves_alias_skin_group_variant_like_glquake
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(3, time: 0.09)
    assert_equal 1, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(3, time: 0.10)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(3, time: 0.20)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(3, time: 0.30)
  end

  def test_single_alias_skin_uses_first_variant
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(1, time: 12.0)
  end

  def test_resolves_more_than_four_alias_skin_variants_like_glquake_slots
    assert_equal 4, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.0)
    assert_equal 1, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.1)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.2)
    assert_equal 3, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.3)
  end

  def test_resolves_invalid_alias_skin_index_like_quake
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_index(3, -1)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_index(3, 3)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_index(3, 2)
  end

  def test_alias_transform_matches_glquake_rotation_order
    calls = []
    stub_gl_methods(
      translatef: ->(x, y, z) { calls << [:translate, x, y, z] },
      rotatef: ->(angle, x, y, z) { calls << [:rotate, angle, x, y, z] }
    ) do
      Quake::Renderer::GLAliasModel.apply_alias_transform(
        position: Quake::Math::Vec3.new(1.0, 2.0, 3.0),
        yaw: 90.0,
        pitch: -18.0,
        roll: 45.0
      )
    end

    assert_equal [
      [:translate, 1.0, 2.0, 3.0],
      [:rotate, 90.0, 0.0, 0.0, 1.0],
      [:rotate, -18.0, 0.0, 1.0, 0.0],
      [:rotate, 45.0, 1.0, 0.0, 0.0]
    ], calls
  end

  def stub_gl_methods(translatef:, rotatef:)
    gl_singleton = GL.singleton_class
    original_translate = GL.method(:Translatef) if GL.respond_to?(:Translatef)
    original_rotate = GL.method(:Rotatef) if GL.respond_to?(:Rotatef)
    gl_singleton.define_method(:Translatef, &translatef)
    gl_singleton.define_method(:Rotatef, &rotatef)
    yield
  ensure
    if original_translate
      gl_singleton.define_method(:Translatef) { |*args| original_translate.call(*args) }
    else
      gl_singleton.remove_method(:Translatef)
    end
    if original_rotate
      gl_singleton.define_method(:Rotatef) { |*args| original_rotate.call(*args) }
    else
      gl_singleton.remove_method(:Rotatef)
    end
  end
end
