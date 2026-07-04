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

  def test_resolves_alias_frame_group_with_cumulative_intervals_like_mod_findinterval
    frames = %w[pose0 pose1 pose2].map do |name|
      Quake::Mdl::Frame.new(name: name, vertices: [], bbox_min: nil, bbox_max: nil)
    end
    group = Quake::Mdl::FrameGroup.new(frames: frames, intervals: [0.1, 0.5, 9.0])

    # Non-uniform poses: pose0 holds 0.1s, pose1 holds until 0.5s
    assert_equal "pose0", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.09).name
    assert_equal "pose1", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.29).name
    assert_equal "pose2", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 0.51).name
    assert_equal "pose0", Quake::Renderer::GLAliasModel.resolve_frame_entry(group, time: 9.05).name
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

  def test_resolves_more_than_four_alias_skin_variants_without_intervals
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.0)
    assert_equal 1, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.1)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.2)
    assert_equal 3, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(5, time: 0.3)
  end

  def test_resolves_skin_variant_with_intervals_like_mod_findinterval
    intervals = [0.2, 1.0]

    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(2, time: 0.1, intervals: intervals)
    assert_equal 1, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(2, time: 0.5, intervals: intervals)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_variant_index(2, time: 1.1, intervals: intervals)
  end

  def test_resolves_invalid_alias_skin_index_like_quake
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_index(3, -1)
    assert_equal 0, Quake::Renderer::GLAliasModel.resolve_skin_index(3, 3)
    assert_equal 2, Quake::Renderer::GLAliasModel.resolve_skin_index(3, 2)
  end

  def test_translates_player_skin_ranges_like_glquake
    translated = Quake::Renderer::GLAliasModel.translate_player_skin(
      [15, 16, 31, 96, 111, 112].pack("C*"),
      colors: 0xe3
    )

    assert_equal [15, 239, 224, 48, 63, 112], translated.bytes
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

  def test_alias_vertex_position_applies_quake_scale_and_origin
    model = alias_position_model(
      scale: Quake::Math::Vec3.new(2.0, 3.0, 4.0),
      scale_origin: Quake::Math::Vec3.new(10.0, 20.0, 30.0)
    )
    vertex = Quake::Mdl::Vertex.new(x: 1, y: 2, z: 3, normal_index: 0)

    x, y, z = Quake::Renderer::GLAliasModel.alias_vertex_position(model, vertex, model_name: "progs/player.mdl")

    assert_equal [12.0, 26.0, 42.0], [x, y, z]
  end

  def test_alias_vertex_position_doubles_eyes_like_glquake_default
    model = alias_position_model(
      scale: Quake::Math::Vec3.new(2.0, 3.0, 4.0),
      scale_origin: Quake::Math::Vec3.new(10.0, 20.0, 30.0)
    )
    vertex = Quake::Mdl::Vertex.new(x: 1, y: 2, z: 3, normal_index: 0)

    x, y, z = Quake::Renderer::GLAliasModel.alias_vertex_position(model, vertex, model_name: "progs/eyes.mdl")

    assert_equal [14.0, 32.0, 24.0], [x, y, z]
  end

  def test_quake_alias_lighting_clamps_overbright_like_glquake
    ambient, shade_scale = Quake::Renderer::GLAliasModel.quake_alias_lighting(
      ambient_light: 160.0,
      shade_light: 100.0,
      model_name: "progs/player.mdl"
    )

    assert_equal 128.0, ambient
    assert_in_delta 0.32, shade_scale
  end

  def test_quake_alias_lighting_keeps_viewmodel_and_players_visible_like_glquake
    view_ambient, view_shade = Quake::Renderer::GLAliasModel.quake_alias_lighting(
      ambient_light: 2.0,
      shade_light: 2.0,
      view_model: true
    )
    player_ambient, player_shade = Quake::Renderer::GLAliasModel.quake_alias_lighting(
      ambient_light: 2.0,
      shade_light: 2.0,
      client_index: 1
    )

    assert_equal 24.0, view_ambient
    assert_in_delta 0.12, view_shade
    assert_equal 8.0, player_ambient
    assert_in_delta 0.04, player_shade
  end

  def test_quake_alias_lighting_fullbrights_flame_models_like_glquake
    ambient, shade_scale = Quake::Renderer::GLAliasModel.quake_alias_lighting(
      ambient_light: 16.0,
      shade_light: 16.0,
      model_name: "progs/flame.mdl"
    )

    assert_equal 256.0, ambient
    assert_in_delta 1.28, shade_scale
  end

  def test_alias_shade_color_matches_glquake_per_vertex_scale
    vertex = Quake::Mdl::Vertex.new(x: 0, y: 0, z: 0, normal_index: 0)

    assert_equal [0.5, 0.5, 0.5], Quake::Renderer::GLAliasModel.alias_shade_color(
      vertex,
      shade_scale: 0.25,
      shadedot: 2.0
    )
  end

  def test_alias_shadedot_matches_glquake_yaw_quantized_normal_table
    shadedot = Quake::Renderer::GLAliasModel.alias_shadedot(yaw: 0.0, normal_index: 0)
    next_yaw_shadedot = Quake::Renderer::GLAliasModel.alias_shadedot(yaw: 22.5, normal_index: 0)

    assert_in_delta 1.23, shadedot, 0.005
    assert_in_delta 1.26, next_yaw_shadedot, 0.005
    assert_equal 1.0, Quake::Renderer::GLAliasModel.alias_shadedot(yaw: 0.0, normal_index: 162)
  end

  def test_alias_render_uses_glquake_shading_and_texture_env
    renderer = Quake::Renderer::GLAliasModel.allocate
    frame = Quake::Mdl::Frame.new(
      name: "stand",
      vertices: [
        Quake::Mdl::Vertex.new(x: 0, y: 0, z: 0, normal_index: 0),
        Quake::Mdl::Vertex.new(x: 1, y: 0, z: 0, normal_index: 0),
        Quake::Mdl::Vertex.new(x: 0, y: 1, z: 0, normal_index: 0)
      ],
      bbox_min: nil,
      bbox_max: nil
    )
    model = Quake::Mdl::Model.new(
      scale: Quake::Math::Vec3.new(1.0, 1.0, 1.0),
      scale_origin: Quake::Math::Vec3::ORIGIN,
      bounding_radius: 0.0,
      eye_position: Quake::Math::Vec3::ORIGIN,
      skin_width: 64,
      skin_height: 64,
      skins: [],
      skin_intervals: [],
      stverts: [
        Quake::Mdl::STVert.new(on_seam: 0, s: 0, t: 0),
        Quake::Mdl::STVert.new(on_seam: 0, s: 1, t: 0),
        Quake::Mdl::STVert.new(on_seam: 0, s: 0, t: 1)
      ],
      triangles: [Quake::Mdl::Triangle.new(faces_front: 1, vertex_indices: [0, 1, 2])],
      frames: [frame],
      flags: 0,
      sync_type: 0,
      size: 0.0,
      mins: Quake::Math::Vec3::ORIGIN,
      maxs: Quake::Math::Vec3::ORIGIN
    )
    renderer.instance_variable_set(:@model, model)
    renderer.instance_variable_set(:@skin_textures, [[7]])
    calls = []

    stub_gl_methods(
      PushMatrix: -> { calls << :push },
      Translatef: ->(_x, _y, _z) {},
      Rotatef: ->(_angle, _x, _y, _z) {},
      Enable: ->(_cap) {},
      BindTexture: ->(_target, _texture) {},
      ShadeModel: ->(mode) { calls << [:shade, mode] },
      TexEnvi: ->(_target, _name, param) { calls << [:texenv, param] },
      Begin: ->(_mode) { calls << :begin },
      TexCoord2f: ->(_s, _t) {},
      Color3f: ->(r, g, b) { calls << [:color, r, g, b] },
      Vertex3f: ->(_x, _y, _z) {},
      End: -> { calls << :end },
      PopMatrix: -> { calls << :pop }
    ) do
      renderer.render(frame_index: 0, ambient_light: 128.0, shade_light: 64.0)
    end
    expected_light = Quake::Renderer::GLAliasModel.alias_shadedot(yaw: 0.0, normal_index: 0) * 0.32

    assert_equal [
      :push,
      [:shade, GL::SMOOTH],
      [:texenv, GL::MODULATE],
      :begin,
      [:color, expected_light, expected_light, expected_light],
      [:color, expected_light, expected_light, expected_light],
      [:color, expected_light, expected_light, expected_light],
      :end,
      [:texenv, GL::REPLACE],
      [:shade, GL::FLAT],
      :pop
    ], calls
  end

  def test_alias_skin_upload_uses_glquake_default_mipmap_filter
    model = alias_position_model(
      scale: Quake::Math::Vec3.new(1.0, 1.0, 1.0),
      scale_origin: Quake::Math::Vec3::ORIGIN
    ).with(
      skins: [["\x01\x02\x03\x04".b]],
      skin_width: 2,
      skin_height: 2
    )
    params = []

    stub_gl_methods(
      GenTextures: ->(_count, buf) { buf.replace([77].pack("V")) },
      BindTexture: ->(_target, _texture) {},
      TexImage2D: ->(*_args) {},
      TexParameteri: ->(_target, param, value) { params << [param, value] },
      GenerateMipmap: ->(_target) {}
    ) do
      renderer = Quake::Renderer::GLAliasModel.new(model, FakePalette.new)

      assert_equal [[77]], renderer.instance_variable_get(:@skin_textures)
    end

    assert_includes params, [GL::TEXTURE_MIN_FILTER, GL::LINEAR_MIPMAP_NEAREST]
    assert_includes params, [GL::TEXTURE_MAG_FILTER, GL::LINEAR]
  end

  def test_alias_skin_upload_keeps_palette_index_255_opaque_like_glquake_alpha_false
    model = alias_position_model(
      scale: Quake::Math::Vec3.new(1.0, 1.0, 1.0),
      scale_origin: Quake::Math::Vec3::ORIGIN
    ).with(
      skins: [["\xfc\xfd\xfe\xff".b]],
      skin_width: 2,
      skin_height: 2
    )
    palette = RecordingPalette.new

    stub_gl_methods(
      GenTextures: ->(_count, buf) { buf.replace([77].pack("V")) },
      BindTexture: ->(_target, _texture) {},
      TexImage2D: ->(*_args) {},
      TexParameteri: ->(_target, _param, _value) {},
      GenerateMipmap: ->(_target) {}
    ) do
      Quake::Renderer::GLAliasModel.new(model, palette)
    end

    assert_equal [nil], palette.transparent_indices
  end

  def test_render_uploads_and_binds_translated_player_skin_with_quake_filters
    model = alias_position_model(
      scale: Quake::Math::Vec3.new(1.0, 1.0, 1.0),
      scale_origin: Quake::Math::Vec3::ORIGIN
    ).with(
      skins: [["\x10\x11\x60\x61".b]],
      skin_width: 2,
      skin_height: 2
    )
    palette = RecordingPalette.new
    calls = []

    stub_gl_methods(
      GenTextures: ->(_count, buf) { buf.replace([77].pack("V")) },
      BindTexture: ->(_target, texture) { calls << [:bind, texture] },
      TexImage2D: ->(*args) { calls << [:tex_image, args[8].bytes] },
      TexParameteri: ->(_target, param, value) { calls << [:tex_parameter, param, value] },
      GenerateMipmap: ->(_target) {},
      PushMatrix: -> {},
      Translatef: ->(_x, _y, _z) {},
      Rotatef: ->(_angle, _x, _y, _z) {},
      Enable: ->(_cap) {},
      ShadeModel: ->(_mode) {},
      TexEnvi: ->(_target, _name, _param) {},
      Begin: ->(_mode) {},
      TexCoord2f: ->(_s, _t) {},
      Color3f: ->(_r, _g, _b) {},
      Vertex3f: ->(_x, _y, _z) {},
      End: -> {},
      PopMatrix: -> {}
    ) do
      renderer = Quake::Renderer::GLAliasModel.new(model, palette)
      calls.clear
      renderer.render(frame_index: 0, player_colors: 0xe3)
    end

    assert_includes calls, [:bind, 77]
    assert_includes calls, [:tex_image, [239, 239, 239, 255, 238, 238, 238, 255, 48, 48, 48, 255, 49, 49, 49, 255]]
    assert_includes calls, [:tex_parameter, GL::TEXTURE_MIN_FILTER, GL::LINEAR]
    assert_includes calls, [:tex_parameter, GL::TEXTURE_MAG_FILTER, GL::LINEAR]
    assert_equal [nil, nil], palette.transparent_indices
  end

  def stub_gl_methods(methods = nil, translatef: nil, rotatef: nil, **extra_methods)
    methods ||= {}
    methods[:Translatef] = translatef if translatef
    methods[:Rotatef] = rotatef if rotatef
    methods.merge!(extra_methods)
    gl_singleton = GL.singleton_class
    originals = {}
    methods.each do |name, replacement|
      originals[name] = GL.method(name) if GL.respond_to?(name)
      gl_singleton.define_method(name, &replacement)
    end
    yield
  ensure
    methods&.each_key do |name|
      if originals[name]
        original = originals[name]
        gl_singleton.define_method(name) { |*args| original.call(*args) }
      else
        gl_singleton.remove_method(name)
      end
    end
  end

  def alias_position_model(scale:, scale_origin:)
    Quake::Mdl::Model.new(
      scale: scale,
      scale_origin: scale_origin,
      bounding_radius: 0.0,
      eye_position: Quake::Math::Vec3::ORIGIN,
      skin_width: 64,
      skin_height: 64,
      skins: [],
      skin_intervals: [],
      stverts: [],
      triangles: [],
      frames: [],
      flags: 0,
      sync_type: 0,
      size: 0.0,
      mins: Quake::Math::Vec3::ORIGIN,
      maxs: Quake::Math::Vec3::ORIGIN
    )
  end

  class FakePalette
    def indexed_to_rgba(pixels, transparent_index: nil)
      pixels.each_byte.flat_map { |idx| [idx, idx, idx, 255] }.pack("C*")
    end
  end

  class RecordingPalette
    attr_reader :transparent_indices

    def initialize
      @transparent_indices = []
    end

    def indexed_to_rgba(pixels, transparent_index: nil)
      @transparent_indices << transparent_index
      pixels.each_byte.flat_map { |idx| [idx, idx, idx, 255] }.pack("C*")
    end
  end
end
