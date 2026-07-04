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

  def test_render_matches_glquake_viewmodel_depth_range_without_depth_func_change
    renderer = FakeAliasRenderer.new
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => renderer })
    viewmodel.instance_variable_set(:@bob, 0.0)
    viewmodel.instance_variable_set(:@animation_frames, [])
    viewmodel.instance_variable_set(:@animation_time, 0.0)
    calls = []

    stub_gl_methods(
      DepthRange: ->(*args) { calls << [:depth_range, args] },
      DepthFunc: ->(*args) { calls << [:depth_func, args] },
      Enable: ->(*args) { calls << [:enable, args] }
    ) do
      viewmodel.render(Quake::Camera.new, 1.6)
    end

    assert_equal [
      [:depth_range, [0.0, 0.3]],
      [:enable, [GL::TEXTURE_2D]],
      [:depth_range, [0.0, 1.0]]
    ], calls
    assert_equal 1, renderer.calls.size
  end

  def test_render_applies_quake_default_viewsize_weapon_z_fudge
    renderer = FakeAliasRenderer.new
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => renderer })
    viewmodel.instance_variable_set(:@bob, 0.0)
    viewmodel.instance_variable_set(:@animation_frames, [])
    viewmodel.instance_variable_set(:@animation_time, 0.0)
    camera = Quake::Camera.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))

    stub_gl_methods(
      DepthRange: ->(*args) {},
      Enable: ->(*args) {}
    ) do
      viewmodel.render(camera, 1.6)
    end

    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 32.0), renderer.calls.fetch(0).fetch(:position)
  end

  def test_render_places_weapon_with_quake_bob_forward_push
    renderer = FakeAliasRenderer.new
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => renderer })
    viewmodel.instance_variable_set(:@bob, 4.0)
    viewmodel.instance_variable_set(:@animation_frames, [])
    viewmodel.instance_variable_set(:@animation_time, 0.0)
    camera = Quake::Camera.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0), yaw: 0.0)

    stub_gl_methods(
      DepthRange: ->(*args) {},
      Enable: ->(*args) {}
    ) do
      viewmodel.render(camera, 1.6)
    end

    # forward*bob*0.4 on x, plus the viewsize-100 fudge on z; the camera
    # position already carries the vertical bob (V_CalcRefdef)
    assert_equal Quake::Math::Vec3.new(11.6, 20.0, 32.0), renderer.calls.fetch(0).fetch(:position)
  end

  def test_render_matches_quake_viewmodel_angle_signs
    renderer = FakeAliasRenderer.new
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => renderer })
    viewmodel.instance_variable_set(:@bob, 0.0)
    viewmodel.instance_variable_set(:@animation_frames, [])
    viewmodel.instance_variable_set(:@animation_time, 0.0)
    camera = Quake::Camera.new(yaw: 90.0, pitch: 12.0)
    camera.roll = 3.0

    stub_gl_methods(
      DepthRange: ->(*args) {},
      Enable: ->(*args) {}
    ) do
      viewmodel.render(camera, 1.6)
    end

    call = renderer.calls.fetch(0)
    assert_equal 90.0, call.fetch(:yaw)
    # CalcGunAngle: viewent pitch = -viewpitch, negated again by
    # R_RotateForEntity -- the renderer receives +viewpitch
    assert_equal(12.0, call.fetch(:pitch))
    assert_equal 3.0, call.fetch(:roll)
  end

  def test_render_marks_alias_as_quake_viewmodel_for_lighting
    renderer = FakeAliasRenderer.new
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => renderer })
    viewmodel.instance_variable_set(:@bob, 0.0)
    viewmodel.instance_variable_set(:@animation_frames, [])
    viewmodel.instance_variable_set(:@animation_time, 0.0)

    stub_gl_methods(
      DepthRange: ->(*args) {},
      Enable: ->(*args) {}
    ) do
      viewmodel.render(Quake::Camera.new, 1.6)
    end

    assert_equal true, renderer.calls.fetch(0).fetch(:view_model)
  end

  def test_render_passes_quake_viewmodel_lighting_to_alias_renderer
    renderer = FakeAliasRenderer.new
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_shot.mdl" => renderer })
    viewmodel.instance_variable_set(:@bob, 0.0)
    viewmodel.instance_variable_set(:@animation_frames, [])
    viewmodel.instance_variable_set(:@animation_time, 0.0)

    stub_gl_methods(
      DepthRange: ->(*args) {},
      Enable: ->(*args) {}
    ) do
      viewmodel.render(Quake::Camera.new, 1.6, ambient_light: 48.0, shade_light: 96.0)
    end

    call = renderer.calls.fetch(0)
    assert_equal 48.0, call.fetch(:ambient_light)
    assert_equal 96.0, call.fetch(:shade_light)
  end

  def test_set_weapon_resets_quake_weaponframe_animation
    viewmodel = Quake::Renderer::GLViewmodel.allocate
    viewmodel.instance_variable_set(:@current_model_path, "progs/v_shot.mdl")
    viewmodel.instance_variable_set(:@weapon_renderers, { "progs/v_axe.mdl" => FakeAliasRenderer.new })
    viewmodel.instance_variable_set(:@animation_frames, [1, 2, 3])
    viewmodel.instance_variable_set(:@animation_time, 0.2)

    viewmodel.set_weapon("progs/v_axe.mdl")

    assert_empty viewmodel.instance_variable_get(:@animation_frames)
    assert_equal 0.0, viewmodel.instance_variable_get(:@animation_time)
  end

  def test_update_applies_quake_bob_formula_to_sub_unit_speed
    viewmodel = Quake::Renderer::GLViewmodel.new(nil, nil)

    viewmodel.update(0.15, 0.5)

    assert_in_delta 0.01, viewmodel.bob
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
