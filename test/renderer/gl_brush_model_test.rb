# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_brush_model"

class GLBrushModelTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_render_applies_quake_brush_model_rotation_order
    renderer = Quake::Renderer::GLBrushModel.allocate
    renderer.instance_variable_set(:@level, brush_level)
    renderer.instance_variable_set(:@texture_manager, FakeTextureManager.new)
    renderer.instance_variable_set(:@lightmap, nil)
    renderer.instance_variable_set(:@model_surfaces, { 1 => [surface(flags: 0)] })
    ent = FakeBrushEntity.new(
      model_index: 1,
      position: Vec3.new(1.0, 2.0, 3.0),
      angles: Vec3.new(10.0, 20.0, 30.0),
      frame: 0
    )
    calls = []

    stub_gl_methods(
      Enable: ->(_cap) {},
      Color3f: ->(_r, _g, _b) {},
      PushMatrix: -> { calls << :push },
      Translatef: ->(x, y, z) { calls << [:translate, x, y, z] },
      Rotatef: ->(angle, x, y, z) { calls << [:rotate, angle, x, y, z] },
      Begin: ->(_mode) {},
      TexCoord2f: ->(_s, _t) {},
      Vertex3f: ->(_x, _y, _z) {},
      End: -> {},
      PopMatrix: -> { calls << :pop }
    ) do
      renderer.render([ent], view_origin: Vec3.new(10.0, 2.0, 3.0))
    end

    assert_equal [
      :push,
      [:translate, 1.0, 2.0, 3.0],
      [:rotate, 20.0, 0.0, 0.0, 1.0],
      [:rotate, -10.0, 0.0, 1.0, 0.0],
      [:rotate, 30.0, 1.0, 0.0, 0.0],
      :pop
    ], calls
  end

  def test_render_backface_culls_brush_model_surfaces_like_quake
    texture_manager = FakeTextureManager.new
    renderer = Quake::Renderer::GLBrushModel.allocate
    renderer.instance_variable_set(:@level, brush_level)
    renderer.instance_variable_set(:@texture_manager, texture_manager)
    renderer.instance_variable_set(:@lightmap, nil)
    renderer.instance_variable_set(
      :@model_surfaces,
      {
        1 => [
          surface(miptex_index: 11, flags: 0),
          surface(miptex_index: 22, flags: Quake::Bsp::Face::SURF_PLANEBACK)
        ]
      }
    )
    ent = FakeBrushEntity.new(model_index: 1, position: Vec3::ORIGIN, angles: Vec3::ORIGIN, frame: 0)
    vertices = []

    stub_gl_methods(
      Enable: ->(_cap) {},
      Color3f: ->(_r, _g, _b) {},
      PushMatrix: -> {},
      Translatef: ->(_x, _y, _z) {},
      Begin: ->(_mode) {},
      TexCoord2f: ->(_s, _t) {},
      Vertex3f: ->(x, y, z) { vertices << [x, y, z] },
      End: -> {},
      PopMatrix: -> {}
    ) do
      renderer.render([ent], view_origin: Vec3.new(10.0, 0.0, 0.0))
    end

    assert_equal [{ miptex_index: 11, time: 0.0, alternate: false }], texture_manager.bound
    assert_equal 3, vertices.size
  end

  def test_render_uses_brush_entity_frame_for_alternate_texture_animation
    texture_manager = FakeTextureManager.new
    renderer = Quake::Renderer::GLBrushModel.allocate
    renderer.instance_variable_set(:@level, brush_level)
    renderer.instance_variable_set(:@texture_manager, texture_manager)
    renderer.instance_variable_set(:@lightmap, nil)
    renderer.instance_variable_set(:@model_surfaces, { 1 => [surface(miptex_index: 11, flags: 0)] })
    ent = FakeBrushEntity.new(
      model_index: 1,
      position: Vec3::ORIGIN,
      angles: Vec3::ORIGIN,
      frame: 1
    )

    stub_gl_methods(
      Enable: ->(_cap) {},
      Color3f: ->(_r, _g, _b) {},
      PushMatrix: -> {},
      Translatef: ->(_x, _y, _z) {},
      Begin: ->(_mode) {},
      TexCoord2f: ->(_s, _t) {},
      Vertex3f: ->(_x, _y, _z) {},
      End: -> {},
      PopMatrix: -> {}
    ) do
      renderer.render([ent], view_origin: Vec3.new(10.0, 0.0, 0.0), time: 1.25)
    end

    assert_equal [{ miptex_index: 11, time: 1.25, alternate: true }], texture_manager.bound
  end

  private

  def brush_level
    FakeLevel.new([Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 0.0, type: 0)])
  end

  def surface(miptex_index: 1, flags:)
    {
      vertices: [
        Vec3.new(1.0, 0.0, 0.0),
        Vec3.new(1.0, 1.0, 0.0),
        Vec3.new(1.0, 0.0, 1.0)
      ],
      texcoords: [[0.0, 0.0], [1.0, 0.0], [0.0, 1.0]],
      miptex_index: miptex_index,
      face_index: 0,
      texinfo_index: 0,
      plane_index: 0,
      flags: flags
    }
  end

  FakeLevel = Data.define(:planes)

  class FakeTextureManager
    attr_reader :bound

    def initialize
      @bound = []
    end

    def bind(miptex_index, time: 0.0, alternate: false)
      @bound << { miptex_index: miptex_index, time: time, alternate: alternate }
    end
  end

  FakeBrushEntity = Data.define(:model_index, :position, :angles, :frame) do
    def brush_entity? = true
    def removed? = false
  end

  def stub_gl_methods(methods)
    gl_singleton = GL.singleton_class
    originals = {}
    methods.each do |name, replacement|
      originals[name] = GL.method(name) if GL.respond_to?(name)
      gl_singleton.define_method(name, &replacement)
    end
    yield
  ensure
    methods.each_key do |name|
      if originals[name]
        original = originals[name]
        gl_singleton.define_method(name) { |*args| original.call(*args) }
      else
        gl_singleton.remove_method(name)
      end
    end
  end
end
