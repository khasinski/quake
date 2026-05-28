# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_water"

class GLWaterTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_render_keeps_glquake_liquid_surfaces_unculled
    water = Quake::Renderer::GLWater.allocate
    texture_manager = FakeTextureManager.new
    water.instance_variable_set(:@texture_manager, texture_manager)
    water.instance_variable_set(:@time, 0.0)
    water.instance_variable_set(:@turbsin, Array.new(256, 0.0))
    water.instance_variable_set(
      :@water_surfaces,
      [
        {
          miptex_index: 3,
          faces: [
            {
              verts: [
                Vec3.new(0.0, 0.0, 0.0),
                Vec3.new(64.0, 0.0, 0.0),
                Vec3.new(64.0, 64.0, 0.0)
              ],
              texcoords: [[0.0, 0.0], [64.0, 0.0], [64.0, 64.0]]
            }
          ]
        }
      ]
    )
    calls = []

    stub_gl_methods(
      Enable: ->(cap) { calls << [:enable, cap] },
      TexEnvi: ->(_target, _name, param) { calls << [:texenv, param] },
      Begin: ->(mode) { calls << [:begin, mode] },
      TexCoord2f: ->(s, t) { calls << [:texcoord, s, t] },
      Vertex3f: ->(x, y, z) { calls << [:vertex, x, y, z] },
      End: -> { calls << :end },
      Disable: ->(cap) { calls << [:disable, cap] },
      CullFace: ->(face) { calls << [:cull_face, face] }
    ) do
      water.render
    end

    assert_equal [3], texture_manager.bound
    refute_includes calls, [:enable, GL::CULL_FACE]
    refute calls.any? { |call| call.is_a?(Array) && call.first == :cull_face }
    refute_includes calls, [:disable, GL::CULL_FACE]
    assert_includes calls, [:begin, GL::TRIANGLE_FAN]
    assert_includes calls, [:texenv, GL::REPLACE]
    assert_includes calls, [:texcoord, 1.0, 1.0]
  end

  def test_subdivide_polygon_uses_glquake_default_size
    water = Quake::Renderer::GLWater.allocate
    polys = water.send(:subdivide_polygon, [
                         Vec3.new(0.0, 0.0, 0.0),
                         Vec3.new(256.0, 0.0, 0.0),
                         Vec3.new(256.0, 64.0, 0.0),
                         Vec3.new(0.0, 64.0, 0.0)
                       ])

    assert_equal 2, polys.size
    assert polys.all? { |poly| poly.map(&:x).max - poly.map(&:x).min == 128.0 }
  end

  def test_subdivide_polygon_skips_thin_quake_margin
    water = Quake::Renderer::GLWater.allocate
    polys = water.send(:subdivide_polygon, [
                         Vec3.new(0.0, 0.0, 0.0),
                         Vec3.new(134.0, 0.0, 0.0),
                         Vec3.new(134.0, 64.0, 0.0),
                         Vec3.new(0.0, 64.0, 0.0)
                       ])

    assert_equal 1, polys.size
  end

  class FakeTextureManager
    attr_reader :bound

    def initialize
      @bound = []
    end

    def bind(index)
      @bound << index
    end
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
