# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/camera"
require_relative "../../lib/quake/physics/player"
require_relative "../../lib/quake/game/player_state"
require_relative "../../lib/quake/game/engine"

class WeaponDamageTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_shotgun_pellets_accumulate_damage_before_applying
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "8"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_bullets, fire_event(pellets: 2, spread_x: 0.0, spread_y: 0.0))

    assert_equal 0.0, target.health
    assert target.removed?
  end

  def test_world_trace_blocks_entity_damage
    engine = build_engine(level: blocked_level)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "8"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_bullets, fire_event(pellets: 2, spread_x: 0.0, spread_y: 0.0))

    assert_equal 8.0, target.health
    refute target.removed?
  end

  def test_non_damageable_entities_are_ignored
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "misc_fire",
      "origin" => "100 0 0"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_bullets, fire_event(pellets: 2, spread_x: 0.0, spread_y: 0.0))

    assert_equal 0.0, target.health
    refute target.removed?
  end

  private

  def build_engine(level: open_level)
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@level, level)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Vec3::ORIGIN, yaw: 0.0))
    engine.instance_variable_set(:@particles, nil)
    engine
  end

  def fire_event(pellets:, spread_x:, spread_y:)
    Quake::Game::PlayerState::FireResult.new(
      weapon: :shotgun,
      sound: "weapons/guncock.wav",
      pellets: pellets,
      range: 2048.0,
      spread_x: spread_x,
      spread_y: spread_y,
      damage: 4,
      kick: :small,
      animation_frames: 1..6
    )
  end

  def open_level
    plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 10_000.0, type: 0)
    clipnode = Quake::Bsp::ClipNode.new(plane_index: 0, children: [-1, -1])
    level_with(planes: [plane], clipnodes: [clipnode])
  end

  def blocked_level
    plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 50.0, type: 0)
    clipnode = Quake::Bsp::ClipNode.new(plane_index: 0, children: [-2, -1])
    level_with(planes: [plane], clipnodes: [clipnode])
  end

  def level_with(planes:, clipnodes:)
    model = Quake::Bsp::Model.new(
      mins: Vec3::ORIGIN,
      maxs: Vec3::ORIGIN,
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
      planes: planes,
      nodes: [],
      leafs: [],
      clipnodes: clipnodes,
      texinfo: [],
      models: [model],
      marksurfaces: [],
      entities: "",
      visibility: "",
      lighting: "",
      textures: []
    )
  end
end
