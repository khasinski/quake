# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_textured"

class GLTexturedTest < Minitest::Test
  def test_render_uses_glquake_default_opaque_water_alpha
    renderer = Quake::Renderer::GLTextured.allocate
    water = FakeWater.new
    renderer.instance_variable_set(:@water, water)
    renderer.instance_variable_set(:@sky, nil)
    renderer.instance_variable_set(:@lightmap, nil)

    renderer.define_singleton_method(:visible_surfaces) { |_camera| {} }

    stub_gl_methods(
      Clear: ->(_mask) {},
      Enable: ->(_cap) {},
      Disable: ->(_cap) {},
      Color3f: ->(_r, _g, _b) {}
    ) do
      renderer.render(FakeCamera.new, 1.0)
    end

    assert_equal [1.0], water.alphas
  end

  def test_lightmap_pass_matches_quake_depth_state
    renderer = Quake::Renderer::GLTextured.allocate
    lightmap = FakeLightmap.new
    level = FakeLevel.new([FakeTexinfo.new(id: nil)])
    renderer.instance_variable_set(:@lightmap, lightmap)
    renderer.instance_variable_set(:@level, level)
    renderer.instance_variable_set(:@texture_manager, FakeTextureManager.new)
    surfaces = {
      0 => [
        {
          face_index: 0,
          texinfo_index: 0,
          vertices: [
            Quake::Math::Vec3.new(0.0, 0.0, 0.0),
            Quake::Math::Vec3.new(1.0, 0.0, 0.0),
            Quake::Math::Vec3.new(0.0, 1.0, 0.0)
          ],
          texcoords: [[0.0, 0.0], [1.0, 0.0], [0.0, 1.0]]
        }
      ]
    }
    calls = []

    stub_gl_methods(
      TexEnvi: ->(_target, _name, param) { calls << [:texenv, param] },
      Color3f: ->(_r, _g, _b) {},
      Begin: ->(_mode) {},
      TexCoord2f: ->(_s, _t) {},
      Vertex3f: ->(_x, _y, _z) {},
      End: -> {},
      Enable: ->(cap) { calls << [:enable, cap] },
      BlendFunc: ->(src, dst) { calls << [:blend_func, src, dst] },
      DepthMask: ->(flag) { calls << [:depth_mask, flag] },
      DepthFunc: ->(func) { calls << [:depth_func, func] },
      BindTexture: ->(_target, texture) { calls << [:bind_texture, texture] },
      Disable: ->(cap) { calls << [:disable, cap] }
    ) do
      renderer.send(:render_with_lightmaps, surfaces)
    end

    assert_includes calls, [:blend_func, GL::ZERO, GL::SRC_COLOR]
    assert_includes calls, [:depth_mask, GL::FALSE]
    assert_includes calls, [:depth_func, GL::LEQUAL]
    assert_includes calls, [:bind_texture, 99]
    assert_includes calls, [:depth_mask, GL::TRUE]
    assert_includes calls, [:depth_func, GL::LESS]
  end

  class FakeCamera
    def apply_projection_gl(_aspect); end
    def apply_gl; end
  end

  class FakeWater
    attr_reader :alphas

    def initialize
      @alphas = []
    end

    def render(alpha:)
      @alphas << alpha
    end
  end

  FakeLightmapInfo = Data.define(:gl_texture)
  FakeTexinfo = Data.define(:id)
  FakeLevel = Data.define(:texinfo)

  class FakeTextureManager
    def bind(_miptex_index); end
  end

  class FakeLightmap
    def face_lightmaps
      { 0 => FakeLightmapInfo.new(gl_texture: 99) }
    end

    def lightmap_texcoords(_face_idx, vertex, _texinfo)
      [vertex.x, vertex.y]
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
