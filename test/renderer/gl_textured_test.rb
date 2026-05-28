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
