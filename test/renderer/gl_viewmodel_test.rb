# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/camera"
require_relative "../../lib/quake/renderer/gl_viewmodel"

class GLViewmodelTest < Minitest::Test
  def test_render_skips_glquake_viewmodel_when_not_visible
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => FakeAliasRenderer.new })
    viewmodel.instance_variable_set(:@bob, 0.0)
    calls = []

    stub_gl_methods(
      DepthRange: ->(*args) { calls << [:depth_range, args] },
      DepthFunc: ->(*args) { calls << [:depth_func, args] },
      Enable: ->(*args) { calls << [:enable, args] }
    ) do
      viewmodel.render(Quake::Camera.new, 1.6, visible: false)
    end

    assert_empty calls
    assert_empty viewmodel.instance_variable_get(:@weapon_renderers)["progs/v_shot.mdl"].calls
  end

  class FakeAliasRenderer
    attr_reader :calls

    def initialize
      @calls = []
    end

    def render(**kwargs)
      @calls << kwargs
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
