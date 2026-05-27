# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/game/brush_entities"

class BrushEntitiesTest < Minitest::Test
  Vec3 = Quake::Math::Vec3
  Model = Quake::Bsp::Model

  def test_button_uses_quakec_default_wait_lip_and_move_distance
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "0"
    )

    Quake::Game::BrushEntities.new([button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal 40.0, button.speed
    assert_equal 1.0, button.wait
    assert_equal 4.0, button.lip
    assert_vec3 Vec3.new(60.0, 0.0, 0.0), button.instance_variable_get(:@open_pos)
  end

  def test_door_uses_quakec_default_wait_lip_and_move_distance
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angle" => "0"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal 100.0, door.speed
    assert_equal 3.0, door.wait
    assert_equal 8.0, door.lip
    assert_vec3 Vec3.new(56.0, 0.0, 0.0), door.instance_variable_get(:@open_pos)
  end

  def test_untargeted_platform_starts_at_bottom_using_model_height_minus_lip
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128"
    )

    Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_equal 150.0, plat.speed
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position
    assert_vec3 Vec3.new(0.0, 0.0, 128.0), plat.instance_variable_get(:@open_pos)
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.instance_variable_get(:@closed_pos)
  end

  def test_platform_height_key_overrides_implicit_model_height
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "height" => "80"
    )

    Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_vec3 Vec3.new(0.0, 0.0, 48.0), plat.position
    assert_vec3 Vec3.new(0.0, 0.0, 48.0), plat.instance_variable_get(:@closed_pos)
  end

  def test_targeted_platform_starts_at_authored_top_position
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "targetname" => "lower_me"
    )

    Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_vec3 Vec3.new(0.0, 0.0, 128.0), plat.position
    assert_vec3 Vec3.new(0.0, 0.0, 128.0), plat.instance_variable_get(:@closed_pos)
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.instance_variable_get(:@open_pos)
  end

  private

  def entity(properties)
    Quake::Entity.new(properties)
  end

  def level_with_model(size:)
    mins = Vec3.new(0.0, 0.0, 0.0)
    maxs = size
    model = Model.new(
      mins: mins,
      maxs: maxs,
      origin: Vec3::ORIGIN,
      head_nodes: [0, 0, 0, 0],
      vis_leafs: 0,
      first_face: 0,
      num_faces: 0
    )
    Quake::Bsp::Level.new(
      vertices: [],
      edges: [],
      faces: [],
      surfedges: [],
      planes: [],
      nodes: [],
      leafs: [],
      clipnodes: [],
      texinfo: [],
      models: [nil, model],
      marksurfaces: [],
      entities: "",
      visibility: "",
      lighting: "",
      textures: []
    )
  end

  def assert_vec3(expected, actual)
    assert_in_delta expected.x, actual.x
    assert_in_delta expected.y, actual.y
    assert_in_delta expected.z, actual.z
  end
end
