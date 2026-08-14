# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/camera"
require_relative "../../lib/quake/physics/player"
require_relative "../../lib/quake/game/player_state"
require_relative "../../lib/quake/game/brush_entities"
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

  def test_shotgun_multi_damage_flushes_when_pellets_switch_targets_like_quake
    engine = build_engine
    first = Quake::Entity.new("classname" => "monster_army", "origin" => "100 0 0", "health" => "20")
    second = Quake::Entity.new("classname" => "monster_dog", "origin" => "120 0 0", "health" => "20")
    engine.instance_variable_set(:@entities, [first, second])
    hits = [
      nil,
      [first, Vec3.new(80.0, 0.0, 15.2)],
      [second, Vec3.new(100.0, 0.0, 15.2)],
      [first, Vec3.new(80.0, 0.0, 15.2)]
    ]
    damage_calls = []

    engine.stub(:trace_bullet_touch_entity, proc { hits.shift }) do
      engine.stub(:damage_entity, proc { |ent, amount, **| damage_calls << [ent, amount] }) do
        engine.send(:fire_bullets, fire_event(pellets: 3, spread_x: 0.0, spread_y: 0.0))
      end
    end

    assert_equal [[first, 4.0], [second, 4.0], [first, 4.0]], damage_calls
    assert_empty hits
  end

  def test_shotgun_blood_effect_matches_quake_multi_finish_count_and_position
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "20"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_bullets, fire_event(pellets: 2, spread_x: 0.0, spread_y: 0.0))

    assert_equal 1, particles.bloods.size
    assert_equal 2, particles.bloods.first.fetch(:count)
    assert_vec3_in_delta Vec3.new(80.0, 0.0, 15.2), particles.bloods.first.fetch(:position)
  end

  def test_shotgun_wall_puff_effect_matches_quake_multi_finish_count_and_position
    engine = build_engine(level: blocked_level)
    particles = FakeParticles.new
    engine.instance_variable_set(:@particles, particles)

    engine.send(:fire_bullets, fire_event(pellets: 2, spread_x: 0.0, spread_y: 0.0))

    assert_equal 1, particles.gunshots.size
    assert_equal 2, particles.gunshots.first.fetch(:count)
    assert_vec3_in_delta Vec3.new(46.0, 0.0, 15.2), particles.gunshots.first.fetch(:position), 0.05
  end

  def test_shotgun_spread_uses_quake_unnormalized_pellet_direction
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "20"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])
    pellet_dirs = []
    hits = [
      nil,
      [target, Vec3.new(100.0, 14.0, 23.2)]
    ]

    engine.stub(:trace_bullet_touch_entity, proc { |_src, dir, _max_dist|
      pellet_dirs << dir
      hits.shift
    }) do
      with_rand_sequence(engine, 1.0, 1.0) do
        engine.send(:fire_bullets, fire_event(pellets: 1, spread_x: 0.14, spread_y: 0.08))
      end
    end

    assert_vec3_in_delta Vec3.new(1.0, -0.14, 0.08), pellet_dirs.fetch(1)
    assert_equal 1, particles.bloods.size
    assert_vec3_in_delta Vec3.new(96.0, 14.56, 22.88), particles.bloods.first.fetch(:position)
  end

  def test_shotgun_puffs_on_solid_non_damageable_entity_like_quake
    engine = build_engine
    particles = FakeParticles.new
    blocker = Quake::Entity.new(
      "classname" => "func_illusionary",
      "origin" => "48 0 0"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_bullets, fire_event(pellets: 2, spread_x: 0.0, spread_y: 0.0))

    assert_empty particles.bloods
    assert_equal 1, particles.gunshots.size
    assert_equal 2, particles.gunshots.first.fetch(:count)
    assert_vec3_in_delta Vec3.new(28.0, 0.0, 15.2), particles.gunshots.first.fetch(:position)
    refute blocker.removed?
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

  def test_explobox_death_applies_quake_radius_damage
    engine = build_engine
    box = Quake::Entity.new(
      "classname" => "misc_explobox",
      "origin" => "80 -16 -16"
    )
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "120 0 0",
      "health" => "200"
    )
    engine.instance_variable_set(:@entities, [box, target])

    engine.send(:fire_bullets, fire_event(pellets: 5, spread_x: 0.0, spread_y: 0.0))

    assert box.removed?
    assert_equal "explo_box", box.classname
    assert_equal 0, box.instance_variable_get(:@takedamage)
    assert target.health < 200.0
  end

  def test_explobox_death_plays_quake_temp_explosion_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    box = Quake::Entity.new(
      "classname" => "misc_explobox",
      "origin" => "0 0 0"
    )
    engine.instance_variable_set(:@entities, [box])
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:damage_entity, box, 20.0)

    assert_equal ["weapons/r_exp3.wav"], sound_events.weapon_sounds
  end

  def test_explobox_radius_damage_does_not_apply_player_attacker_half_damage
    engine = build_engine
    box = Quake::Entity.new(
      "classname" => "misc_explobox",
      "origin" => "0 0 0"
    )
    engine.instance_variable_set(:@entities, [box])

    engine.send(:damage_entity, box, 20.0)

    assert_equal(-58, engine.player_state.health)
  end

  def test_radius_damage_adds_quake_momentum_to_player
    engine = build_engine

    engine.send(
      :apply_radius_damage,
      Vec3.new(80.0, 0.0, 0.0),
      120.0,
      attacker: engine.player_state,
      attacker_player: true,
      inflictor: Vec3.new(80.0, 0.0, 0.0)
    )

    assert_equal 60, engine.player_state.health
    assert_in_delta(-319.8, engine.player.velocity.x, 0.1)
    assert_in_delta 0.0, engine.player.velocity.y
    assert_in_delta 0.0, engine.player.velocity.z
  end

  def test_radius_damage_halves_quake_damage_to_non_player_attacker
    engine = build_engine
    attacker = Quake::Entity.new(
      "classname" => "monster_ogre",
      "origin" => "80 0 0",
      "health" => "100"
    )
    engine.instance_variable_set(:@entities, [attacker])

    engine.send(
      :apply_radius_damage,
      attacker.position,
      120.0,
      attacker: attacker,
      attacker_player: false,
      inflictor: attacker
    )

    assert_equal 41.0, attacker.health
    refute attacker.removed?
  end

  def test_explobox_radius_damage_does_not_inherit_player_quad_damage
    engine = build_engine
    engine.player_state.add_powerup(:quad, game_time: 0.0)
    box = Quake::Entity.new(
      "classname" => "misc_explobox",
      "origin" => "0 0 0"
    )
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "200"
    )
    engine.instance_variable_set(:@entities, [box, target])

    engine.send(:damage_entity, box, 80.0)

    assert_equal 80.0, target.health
    assert_same box, target.instance_variable_get(:@enemy)
  end

  def test_brush_damage_uses_quake_damage_attacker_as_activator
    engine = build_engine
    brush_game = FakeBrushGame.new
    button = Quake::Entity.new(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "4"
    )
    attacker = Quake::Entity.new("classname" => "monster_ogre")
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:damage_entity, button, 4.0, attacker: attacker)

    call = brush_game.damage_calls.first
    assert_same button, call.fetch(:entity)
    assert_equal 4.0, call.fetch(:amount)
    assert_same attacker, call.fetch(:activator)
  end

  def test_quake_takedamage_zero_entity_is_ignored_by_bullets
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "30"
    )
    target.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_bullets, fire_event(pellets: 1, spread_x: 0.0, spread_y: 0.0))

    assert_equal 30.0, target.health
  end

  def test_explobox_spawn_overrides_authored_health_like_quake
    engine = build_engine
    large = Quake::Entity.new("classname" => "misc_explobox", "health" => "120", "model" => "maps/stale.bsp")
    small = Quake::Entity.new("classname" => "misc_explobox2", "health" => "80", "model" => "maps/stale.bsp")
    engine.instance_variable_set(:@entities, [large, small])

    engine.send(:setup_misc_entities)
    engine.send(:setup_misc_entities)

    assert_equal "maps/b_explob.bsp", large["model"]
    assert_equal 20.0, large.health
    assert_equal Quake::Math::Vec3::ORIGIN, large.instance_variable_get(:@mins)
    assert_equal Vec3.new(32.0, 32.0, 64.0), large.instance_variable_get(:@maxs)
    assert_equal Vec3.new(0.0, 0.0, 2.0), large.position
    assert_equal "maps/b_exbox2.bsp", small["model"]
    assert_equal 20.0, small.health
    assert_equal Quake::Math::Vec3::ORIGIN, small.instance_variable_get(:@mins)
    assert_equal Vec3.new(32.0, 32.0, 32.0), small.instance_variable_get(:@maxs)
    assert_equal Vec3.new(0.0, 0.0, 2.0), small.position
    [large, small].each do |box|
      assert_equal 2, box.instance_variable_get(:@solid)
      assert_equal 0, box.instance_variable_get(:@movetype)
      assert_equal 2, box.instance_variable_get(:@takedamage)
      assert_equal :barrel_explode, box.instance_variable_get(:@th_die)
    end
  end

  def test_explobox_spawn_drops_to_floor_like_quake
    engine = build_engine
    box = Quake::Entity.new("classname" => "misc_explobox", "origin" => "10 20 64")
    engine.instance_variable_set(:@entities, [box])
    trace = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.25,
      end_pos: Vec3.new(10.0, 20.0, 12.0),
      plane_normal: nil,
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace) do
      engine.send(:setup_misc_entities)
    end

    # The stubbed trace endpoint is in hull space; the final position is
    # shifted back by the hull-alignment offset (clip_mins - ent mins),
    # (-16, -16, -24) for the explobox's 0-based bounds
    assert_equal Vec3.new(-6.0, 4.0, -12.0), box.position
    assert_equal Quake::Game::Engine::FL_ONGROUND, box.flags & Quake::Game::Engine::FL_ONGROUND
    refute box.removed?
  end

  def test_explobox_spawn_removes_when_quake_floor_drop_exceeds_limit
    engine = build_engine
    box = Quake::Entity.new("classname" => "misc_explobox", "origin" => "10 20 300")
    engine.instance_variable_set(:@entities, [box])
    trace = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.99,
      end_pos: Vec3.new(10.0, 20.0, 50.0),
      plane_normal: nil,
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace) do
      engine.send(:setup_misc_entities)
    end

    assert box.removed?
  end

  def test_radius_damage_uses_quake_bbox_center_for_explobox
    engine = build_engine
    box = Quake::Entity.new(
      "classname" => "misc_explobox",
      "origin" => "0 0 0",
      "health" => "120"
    )
    engine.instance_variable_set(:@entities, [box])

    engine.send(:apply_radius_damage, Vec3.new(16.0, 16.0, 32.0), 120.0)

    assert box.removed?
  end

  # combat.qc CanDamage accepts a trace that hits the bmodel target itself
  # (trace_ent == targ), so a shootable door's own solid model must not
  # shield it from radius damage
  def test_radius_damage_opens_shootable_door_despite_its_own_solid_model_like_quake
    engine = build_engine(level: open_level_with_solid_door_model)
    door = Quake::Entity.new(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "4",
      "angle" => "0"
    )
    entities = [door]
    engine.instance_variable_set(:@entities, entities)
    engine.instance_variable_set(:@brush_game, Quake::Game::BrushEntities.new(entities, engine.level, {}))

    engine.send(:apply_radius_damage, Vec3::ORIGIN, 120.0)

    assert_equal :opening, door.state
  end

  def test_bullets_kill_shootable_trigger_and_fire_targets_like_quake
    engine = build_engine(level: open_level_with_trigger_model)
    trigger = Quake::Entity.new(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "health" => "4"
    )
    door = Quake::Entity.new(
      "classname" => "func_door",
      "targetname" => "door1"
    )
    entities = [trigger, door]
    target_map = Quake::EntityParser.build_target_map(entities)
    engine.instance_variable_set(:@entities, entities)
    engine.instance_variable_set(:@brush_game, Quake::Game::BrushEntities.new(entities, engine.level, target_map))

    engine.send(:fire_bullets, fire_event(pellets: 1, spread_x: 0.0, spread_y: 0.0))

    assert_equal 0.0, trigger.health
    refute trigger.instance_variable_get(:@removed)
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
    assert_in_delta 0.1, trigger.think_time
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)

    engine.brush_game.update(0.1, Vec3::ORIGIN)

    assert trigger.instance_variable_get(:@removed)
  end

  def test_bullets_activate_shootable_button_after_it_reaches_pressed_position
    engine = build_engine(level: open_level_with_trigger_model)
    button = Quake::Entity.new(
      "classname" => "func_button",
      "model" => "*1",
      "target" => "door1",
      "health" => "4",
      "angle" => "0"
    )
    door = Quake::Entity.new(
      "classname" => "func_door",
      "targetname" => "door1"
    )
    entities = [button, door]
    target_map = Quake::EntityParser.build_target_map(entities)
    engine.instance_variable_set(:@entities, entities)
    engine.instance_variable_set(:@brush_game, Quake::Game::BrushEntities.new(entities, engine.level, target_map))

    engine.send(:fire_bullets, fire_event(pellets: 1, spread_x: 0.0, spread_y: 0.0))

    assert_equal 4.0, button.health
    assert_equal :opening, button.state
    refute button.removed?
    refute door.instance_variable_get(:@triggered)

    engine.brush_game.update(1.0, Vec3::ORIGIN)

    assert_equal :open, button.state
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
  end

  def test_bullets_open_shootable_door_without_removing_it
    engine = build_engine(level: open_level_with_trigger_model)
    door = Quake::Entity.new(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "4",
      "angle" => "0"
    )
    entities = [door]
    engine.instance_variable_set(:@entities, entities)
    engine.instance_variable_set(:@brush_game, Quake::Game::BrushEntities.new(entities, engine.level, {}))

    engine.send(:fire_bullets, fire_event(pellets: 1, spread_x: 0.0, spread_y: 0.0))

    assert_equal "door", door.classname
    assert_equal 4.0, door.health
    assert_equal :opening, door.state
    refute door.removed?

    engine.brush_game.update(1.0, Vec3::ORIGIN)

    assert_equal :open, door.state
  end

  def test_fall_damage_matches_quake_landing_threshold
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -651.0)
    engine.player.on_ground = true

    engine.send(:apply_fall_damage)

    assert_equal 95, engine.player_state.health
    assert_equal "falling", engine.player_state.deathtype
    assert_equal [:land_hurt], sound_events.player_events
    assert_equal 0.0, engine.instance_variable_get(:@jump_flag)
  end

  def test_fall_damage_ignores_water_landings_like_quake
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -700.0)
    engine.player.on_ground = true
    engine.player.water_type = Quake::Physics::CONTENTS_WATER

    engine.send(:apply_fall_damage)

    assert_equal 100, engine.player_state.health
    assert_equal [:water_land], sound_events.player_events
  end

  def test_fall_damage_ignores_quake_safe_landing_speed
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -650.0)
    engine.player.on_ground = true

    engine.send(:apply_fall_damage)

    assert_equal 100, engine.player_state.health
    assert_equal "", engine.player_state.deathtype
    assert_equal [:land], sound_events.player_events
  end

  def test_fall_damage_skips_dead_player_like_quake_postthink
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -700.0)
    engine.player.on_ground = true
    engine.player_state.health = 0

    engine.send(:apply_fall_damage)

    assert_equal 0, engine.player_state.health
    assert_empty sound_events.player_events
    assert_equal(-700.0, engine.instance_variable_get(:@jump_flag))
  end

  def test_axe_hits_damageable_entity_with_quake_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 10.0, target.health
    assert_equal 1, target.instance_variable_get(:@axhitme)
    refute target.removed?
  end

  def test_direct_player_weapon_damage_adds_quake_momentum_to_walk_entity
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 4",
      "health" => "30"
    )
    target.instance_variable_set(:@movetype, 3)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 10.0, target.health
    assert_vec3_in_delta Vec3.new(160.0, 0.0, 0.0), target.velocity
  end

  def test_quake_rj_adds_extra_momentum_for_same_player_netname
    engine = build_engine
    engine.rj = 2.0
    target = Quake::Entity.new(
      "classname" => "player",
      "netname" => "ranger",
      "takedamage" => "1",
      "origin" => "48 0 4",
      "health" => "100"
    )
    target.instance_variable_set(:@movetype, Quake::Game::Engine::MOVETYPE_WALK)
    attacker = Quake::Entity.new("classname" => "player", "netname" => "ranger")
    inflictor = Quake::Entity.new("classname" => "rocket", "origin" => "0 0 0")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 90.0, target.health
    assert_vec3_in_delta Vec3.new(100.0, 0.0, 0.0), target.velocity
  end

  def test_quake_rj_does_not_add_extra_momentum_for_different_player_netname
    engine = build_engine
    engine.rj = 2.0
    target = Quake::Entity.new(
      "classname" => "player",
      "netname" => "ranger",
      "takedamage" => "1",
      "origin" => "48 0 4",
      "health" => "100"
    )
    target.instance_variable_set(:@movetype, Quake::Game::Engine::MOVETYPE_WALK)
    attacker = Quake::Entity.new("classname" => "player", "netname" => "other")
    inflictor = Quake::Entity.new("classname" => "rocket", "origin" => "0 0 0")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 90.0, target.health
    assert_vec3_in_delta Vec3.new(80.0, 0.0, 0.0), target.velocity
  end

  # qw combat.qc T_Damage: the rj kick applies only when the attacker is the
  # player himself, not for world/monster inflicted damage
  def test_quake_rj_extra_player_momentum_requires_player_attacker
    engine = build_engine
    engine.rj = 2.0
    inflictor = Quake::Entity.new("classname" => "rocket", "origin" => "0 -10 -4")

    engine.send(:apply_player_damage_momentum, 10.0, inflictor)

    assert_vec3_in_delta Vec3.new(0.0, 80.0, 0.0), engine.player.velocity

    engine.player.velocity = Vec3::ORIGIN
    engine.send(:apply_player_damage_momentum, 10.0, inflictor, engine.player_state)

    assert_vec3_in_delta Vec3.new(0.0, 100.0, 0.0), engine.player.velocity
  end

  def test_player_direct_damage_sets_quake_monster_enemy
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_same engine.player_state, target.instance_variable_get(:@enemy)
    assert target.instance_variable_get(:@found_target)
  end

  def test_player_direct_damage_preserves_quake_old_player_enemy
    engine = build_engine
    old_enemy = Quake::Game::PlayerState.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "30"
    )
    target.instance_variable_set(:@enemy, old_enemy)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_same old_enemy, target.instance_variable_get(:@oldenemy)
    assert_same engine.player_state, target.instance_variable_get(:@enemy)
  end

  def test_quake_monster_damage_ignores_same_class_attacker_except_soldiers
    engine = build_engine
    ogre = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, ogre, 10.0, attacker: attacker)

    assert_nil ogre.instance_variable_get(:@enemy)
  end

  def test_quake_soldier_damage_can_target_same_class_attacker
    engine = build_engine
    soldier = Quake::Entity.new("classname" => "monster_army", "health" => "30")
    attacker = Quake::Entity.new("classname" => "monster_army", "health" => "30")

    engine.send(:damage_entity, soldier, 10.0, attacker: attacker)

    assert_same attacker, soldier.instance_variable_get(:@enemy)
  end

  def test_nonlethal_damage_calls_quake_th_pain_with_take_amount
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "30",
      "armortype" => "0.6",
      "armorvalue" => "10"
    )
    target.instance_variable_set(:@th_pain, :monster_pain)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 10.0, attacker: attacker)

    assert_equal :monster_pain, target.instance_variable_get(:@pain_function)
    assert_same attacker, target.instance_variable_get(:@pain_attacker)
    assert_equal 4.0, target.instance_variable_get(:@pain_damage)
  end

  def test_armor_only_damage_calls_quake_th_pain_with_zero_take
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "30",
      "armortype" => "1",
      "armorvalue" => "20"
    )
    target.instance_variable_set(:@th_pain, :monster_pain)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 10.0, attacker: attacker)

    assert_equal 30.0, target.health
    assert_equal 10.0, target.armorvalue
    assert_same attacker, target.instance_variable_get(:@enemy)
    assert_equal :monster_pain, target.instance_variable_get(:@pain_function)
    assert_same attacker, target.instance_variable_get(:@pain_attacker)
    assert_equal 0.0, target.instance_variable_get(:@pain_damage)
  end

  def test_invincible_damage_saves_quake_armor_without_pain
    engine = build_engine
    engine.game_time = 5.0
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "30",
      "armortype" => "1",
      "armorvalue" => "20",
      "invincible_finished" => "10"
    )
    target.instance_variable_set(:@th_pain, :monster_pain)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 10.0, attacker: attacker)

    assert_equal 30.0, target.health
    assert_equal 10.0, target.armorvalue
    assert_nil target.instance_variable_get(:@enemy)
    assert_nil target.instance_variable_get(:@pain_function)
  end

  def test_quake_client_damage_accumulates_take_save_and_inflictor
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "player",
      "flags" => Quake::Entity::FL_CLIENT.to_s,
      "takedamage" => "1",
      "health" => "30",
      "armortype" => "0.6",
      "armorvalue" => "10",
      "dmg_take" => "2",
      "dmg_save" => "3"
    )
    inflictor = Quake::Entity.new("classname" => "grenade")

    engine.send(:damage_entity, target, 10.0, inflictor: inflictor)

    assert_equal 26.0, target.health
    assert_equal 4.0, target.armorvalue
    assert_equal 6.0, target.dmg_take
    assert_equal 9.0, target.dmg_save
    assert_same inflictor, target.dmg_inflictor
  end

  def test_quake_client_damage_accumulates_before_invincibility_return
    engine = build_engine
    engine.game_time = 5.0
    target = Quake::Entity.new(
      "classname" => "player",
      "flags" => Quake::Entity::FL_CLIENT.to_s,
      "takedamage" => "1",
      "health" => "30",
      "armortype" => "0.5",
      "armorvalue" => "10",
      "invincible_finished" => "10"
    )
    inflictor = Quake::Entity.new("classname" => "rocket")

    engine.send(:damage_entity, target, 10.0, inflictor: inflictor)

    assert_equal 30.0, target.health
    assert_equal 5.0, target.armorvalue
    assert_equal 5.0, target.dmg_take
    assert_equal 5.0, target.dmg_save
    assert_same inflictor, target.dmg_inflictor
  end

  def test_quake_teamplay_one_same_team_damage_stops_before_health_and_pain
    engine = build_engine
    engine.teamplay = 1
    target = Quake::Entity.new(
      "classname" => "player",
      "flags" => Quake::Entity::FL_CLIENT.to_s,
      "takedamage" => "1",
      "team" => "red",
      "origin" => "48 0 4",
      "health" => "30",
      "armortype" => "0.5",
      "armorvalue" => "10"
    )
    target.instance_variable_set(:@movetype, Quake::Game::Engine::MOVETYPE_WALK)
    target.instance_variable_set(:@th_pain, :player_pain)
    attacker = Quake::Entity.new("classname" => "player", "team" => "red")
    inflictor = Quake::Entity.new("classname" => "rocket", "origin" => "0 0 0")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 30.0, target.health
    assert_equal 5.0, target.armorvalue
    assert_equal 5.0, target.dmg_take
    assert_equal 5.0, target.dmg_save
    assert_same inflictor, target.dmg_inflictor
    assert_vec3_in_delta Vec3.new(80.0, 0.0, 0.0), target.velocity
    assert_nil target.instance_variable_get(:@pain_function)
  end

  def test_quake_teamplay_three_allows_same_team_self_damage
    engine = build_engine
    engine.teamplay = 3
    target = Quake::Entity.new(
      "classname" => "player",
      "takedamage" => "1",
      "team" => "red",
      "health" => "30"
    )

    engine.send(:damage_entity, target, 10.0, attacker: target, inflictor: target)

    assert_equal 20.0, target.health
  end

  def test_quake_teamplay_same_team_door_damage_is_not_avoided
    engine = build_engine
    engine.teamplay = 1
    target = Quake::Entity.new(
      "classname" => "player",
      "takedamage" => "1",
      "team" => "red",
      "health" => "30"
    )
    attacker = Quake::Entity.new("classname" => "player", "team" => "red")
    inflictor = Quake::Entity.new("classname" => "door")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 20.0, target.health
  end

  def test_quake_armor_depletion_clears_only_armor_item_bits
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "player",
      "takedamage" => "1",
      "health" => "30",
      "armortype" => "0.6",
      "armorvalue" => "5",
      "items" => (8 | Quake::Entity::IT_ARMOR1 | Quake::Entity::IT_ARMOR2).to_s
    )

    engine.send(:damage_entity, target, 10.0)

    assert_equal 25.0, target.health
    assert_equal 0.0, target.armortype
    assert_equal 0.0, target.armorvalue
    assert_equal 8, target.items
  end

  def test_quake_entity_attacker_quad_multiplies_damage_by_four
    engine = build_engine
    engine.game_time = 5.0
    target = Quake::Entity.new("classname" => "monster_army", "health" => "100")
    attacker = Quake::Entity.new(
      "classname" => "player",
      "super_damage_finished" => "10"
    )
    inflictor = Quake::Entity.new("classname" => "rocket")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 60.0, target.health
  end

  def test_quake_entity_attacker_quad_multiplies_damage_by_eight_in_deathmatch_four
    engine = build_engine
    engine.game_time = 5.0
    engine.deathmatch = 4
    target = Quake::Entity.new("classname" => "monster_army", "health" => "100")
    attacker = Quake::Entity.new(
      "classname" => "player",
      "super_damage_finished" => "10"
    )
    inflictor = Quake::Entity.new("classname" => "rocket")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 20.0, target.health
  end

  def test_quake_entity_attacker_quad_does_not_multiply_door_inflictor_damage
    engine = build_engine
    engine.game_time = 5.0
    target = Quake::Entity.new("classname" => "monster_army", "health" => "100")
    attacker = Quake::Entity.new(
      "classname" => "player",
      "super_damage_finished" => "10"
    )
    inflictor = Quake::Entity.new("classname" => "door")

    engine.send(:damage_entity, target, 10.0, attacker: attacker, inflictor: inflictor)

    assert_equal 90.0, target.health
  end

  def test_quake_killed_entity_sets_enemy_to_attacker
    engine = build_engine
    target = Quake::Entity.new("classname" => "monster_army", "health" => "20")
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 25.0, attacker: attacker)

    assert target.removed?
    assert_same attacker, target.instance_variable_get(:@enemy)
  end

  def test_quake_killed_entity_calls_th_die
    engine = build_engine
    target = Quake::Entity.new("classname" => "monster_army", "health" => "20")
    target.instance_variable_set(:@th_die, :monster_die)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 25.0, attacker: attacker)

    assert target.removed?
    assert_equal :monster_die, target.instance_variable_get(:@die_function)
  end

  def test_quake_killed_entity_sets_enemy_before_th_die
    engine = build_engine
    target = Quake::Entity.new("classname" => "monster_army", "health" => "20")
    target.instance_variable_set(:@th_die, :monster_die)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 25.0, attacker: attacker)

    assert_same attacker, target.instance_variable_get(:@die_enemy)
  end

  def test_quake_killed_entity_calls_th_die_without_explicit_attacker
    engine = build_engine
    target = Quake::Entity.new("classname" => "monster_army", "health" => "20")
    target.instance_variable_set(:@th_die, :monster_die)

    engine.send(:damage_entity, target, 25.0)

    assert target.removed?
    assert_equal :monster_die, target.instance_variable_get(:@die_function)
    assert_nil target.instance_variable_get(:@enemy)
  end

  def test_quake_killed_entity_clears_runtime_state_before_th_die
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "20",
      "effects" => "128"
    )
    target.instance_variable_set(:@touch, :monster_touch)
    target.instance_variable_set(:@th_die, :monster_die)

    engine.send(:damage_entity, target, 25.0)

    assert target.removed?
    assert_equal 0, target.instance_variable_get(:@takedamage)
    assert_nil target.instance_variable_get(:@touch)
    assert_equal 0, target.effects
    assert_equal :monster_die, target.instance_variable_get(:@die_function)
  end

  def test_quake_killed_monster_increments_global_counter
    engine = build_engine
    target = Quake::Entity.new("classname" => "monster_army", "health" => "20")
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 25.0, attacker: attacker)

    assert_equal 1, engine.instance_variable_get(:@killed_monsters)
  end

  def test_quake_killed_monster_counter_does_not_require_attacker
    engine = build_engine
    target = Quake::Entity.new("classname" => "monster_army", "health" => "20")

    engine.send(:damage_entity, target, 25.0)

    assert_equal 1, engine.instance_variable_get(:@killed_monsters)
  end

  def test_quake_killed_movetype_none_entity_does_not_set_enemy
    engine = build_engine
    target = Quake::Entity.new("classname" => "misc_explobox", "health" => "20")
    target.instance_variable_set(:@movetype, 0)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 25.0, attacker: attacker)

    assert target.removed?
    assert_nil target.instance_variable_get(:@enemy)
  end

  def test_quake_killed_movetype_none_returns_before_runtime_cleanup
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "20",
      "effects" => "128"
    )
    target.instance_variable_set(:@takedamage, 2)
    target.instance_variable_set(:@touch, :custom_touch)
    target.instance_variable_set(:@movetype, 0)
    target.instance_variable_set(:@th_die, :custom_die)
    attacker = Quake::Entity.new("classname" => "monster_ogre", "health" => "200")

    engine.send(:damage_entity, target, 25.0, attacker: attacker)

    assert target.removed?
    assert_nil target.instance_variable_get(:@enemy)
    assert_equal 2, target.instance_variable_get(:@takedamage)
    assert_equal :custom_touch, target.instance_variable_get(:@touch)
    assert_equal 128, target.effects
    assert_equal :custom_die, target.instance_variable_get(:@die_function)
  end

  def test_axe_blood_effect_uses_quake_backed_off_trace_position
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 1, particles.bloods.size
    assert_vec3_in_delta Vec3.new(28.0, 0.0, 16.0), particles.bloods.first.fetch(:position)
    assert_equal 20, particles.bloods.first.fetch(:count)
  end

  def test_axe_damage_uses_quake_deathmatch_four_base_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "100"
    )
    engine.deathmatch = 4
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 25.0, target.health
  end

  def test_axe_damage_uses_quake_deathmatch_five_base_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "100"
    )
    engine.deathmatch = 5
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 25.0, target.health
  end

  def test_axe_viewmodel_uses_quake_primary_attack_frame_variants
    engine = build_engine
    viewmodel = FakeViewmodel.new
    engine.player_state.current_weapon = :axe
    engine.instance_variable_set(:@viewmodel, viewmodel)

    with_rand_sequence(engine, 0.1) { engine.send(:fire_weapon) }

    assert_equal [1, 2, 3, 4], viewmodel.attack_frames.first
  end

  def test_axe_viewmodel_uses_quake_secondary_attack_frame_variants
    engine = build_engine
    viewmodel = FakeViewmodel.new
    engine.player_state.current_weapon = :axe
    engine.instance_variable_set(:@viewmodel, viewmodel)

    with_rand_sequence(engine, 0.3) { engine.send(:fire_weapon) }

    assert_equal [5, 6, 7, 8], viewmodel.attack_frames.first
  end

  def test_quad_powerup_multiplies_player_damage_by_four
    engine = build_engine
    engine.instance_variable_get(:@player_state).add_powerup(:quad, game_time: 0.0)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "100"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 20.0, target.health
  end

  def test_quad_powerup_multiplies_player_damage_by_eight_in_deathmatch_four
    engine = build_engine
    engine.deathmatch = 4
    engine.instance_variable_get(:@player_state).add_powerup(:quad, game_time: 0.0)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "700"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 100.0, target.health
  end

  def test_expired_quad_powerup_does_not_multiply_damage
    engine = build_engine
    engine.instance_variable_get(:@player_state).add_powerup(:quad, game_time: -30.0)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "48 0 0",
      "health" => "100"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 80.0, target.health
  end

  def test_axe_range_is_limited_to_64_units
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_axe, axe_event)

    assert_equal 30.0, target.health
  end

  def test_axe_world_hit_plays_quake_wall_sound
    engine = build_engine(level: blocked_level)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_axe, axe_event)

    assert_equal [:axe_wall_hit], sound_events.player_events
  end

  def test_axe_hits_solid_non_damageable_entity_like_quake_wall
    engine = build_engine
    sound_events = FakeSoundEvents.new
    particles = FakeParticles.new
    blocker = Quake::Entity.new(
      "classname" => "func_illusionary",
      "origin" => "48 0 0"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_axe, axe_event)

    assert_equal [:axe_wall_hit], sound_events.player_events
    assert_empty particles.bloods
    assert_equal 1, particles.gunshots.size
    assert_vec3_in_delta Vec3.new(28.0, 0.0, 16.0), particles.gunshots.first.fetch(:position)
    refute blocker.removed?
  end

  def test_nailgun_spike_spawns_quake_projectile
    engine = build_engine

    engine.send(:fire_spike, spike_event(:nailgun))
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :spike, projectile.kind
    assert_vec3_in_delta Vec3.new(0.0, -4.0, 16.0), projectile.position
    assert_equal Vec3.new(1000.0, 0.0, 0.0), projectile.velocity
    assert_equal 9, projectile.damage
    assert_nil projectile.damage_variance
    assert_nil projectile.radius_damage
    assert_equal 6.0, projectile.explode_at
    assert_equal "progs/spike.mdl", projectile.model
    assert_equal 9, projectile.movetype
    assert_equal 2, projectile.solid
    assert_equal Vec3::ORIGIN, projectile.avelocity
    refute projectile.voided
    assert_same engine.player_state, projectile.owner
  end

  def test_nailgun_spike_projectile_damages_entity_with_quake_damage
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_equal 21.0, target.health
    assert_same engine.player_state, target.instance_variable_get(:@enemy)
    assert_equal "nail", target.instance_variable_get(:@deathtype)
    assert_equal 9, particles.bloods.first.fetch(:count)
    refute target.removed?
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_spike_projectile_uses_quake_takedamage_gate_without_positive_health
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "info_notnull",
      "origin" => "100 0 16",
      "health" => "0",
      "takedamage" => "1"
    )
    target.instance_variable_set(:@solid, 2)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_equal(-9.0, target.health)
    assert target.removed?
    assert_equal "nail", target.instance_variable_get(:@deathtype)
    assert_equal 9, particles.bloods.first.fetch(:count)
    assert_empty particles.gunshots
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_projectile_damage_adds_quake_momentum_to_walk_entity
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    target.instance_variable_set(:@movetype, 3)
    engine.instance_variable_set(:@entities, [target])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :spike,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(1000.0, 0.0, 0.0),
      damage: 9,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 6.0,
      model: "progs/spike.mdl",
      movetype: 9,
      solid: 2,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.1)

    assert_equal 21.0, target.health
    assert_vec3_in_delta Vec3.new(72.0, 0.0, 0.0), target.velocity
  end

  def test_super_nailgun_spike_spawns_quake_projectile
    engine = build_engine

    engine.send(:fire_spike, spike_event(:super_nailgun))
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :super_spike, projectile.kind
    assert_equal Vec3.new(0.0, 0.0, 16.0), projectile.position
    assert_equal Vec3.new(1000.0, 0.0, 0.0), projectile.velocity
    assert_equal 18, projectile.damage
    assert_equal 6.0, projectile.explode_at
    assert_equal "progs/s_spike.mdl", projectile.model
    assert_equal 9, projectile.movetype
    assert_equal 2, projectile.solid
    assert_same engine.player_state, projectile.owner
  end

  def test_super_nailgun_spike_projectile_damages_entity_with_quake_damage
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_spike, spike_event(:super_nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_equal 12.0, target.health
    assert_equal "supernail", target.instance_variable_get(:@deathtype)
    assert_equal 18, particles.bloods.first.fetch(:count)
    refute target.removed?
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_spike_projectile_world_trace_blocks_entity_damage
    engine = build_engine(level: blocked_level)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_equal 30.0, target.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_spike_projectile_world_impact_plays_quake_tink_sound
    engine = build_engine(level: blocked_level)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_spike, spike_event(:nailgun))
    with_rand_sequence(engine, 0.2) { engine.send(:update_projectiles, 0.1) }

    assert_equal ["weapons/tink1.wav"], sound_events.weapon_sounds
  end

  def test_spike_projectile_sky_impact_removes_without_quake_impact_effects
    engine = build_engine(level: sky_blocked_level)
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_empty engine.instance_variable_get(:@projectiles)
    assert_empty particles.gunshots
    assert_empty sound_events.weapon_sounds
  end

  def test_rocket_projectile_sky_impact_removes_without_quake_explosion_effects
    engine = build_engine(level: sky_blocked_level)
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_rocket, rocket_event)
    engine.send(:update_projectiles, 0.1)

    assert_empty engine.instance_variable_get(:@projectiles)
    assert_empty particles.explosions
    assert_empty sound_events.weapon_sounds
  end

  def test_laser_projectile_sky_impact_removes_without_quake_stop_sound_or_puff
    engine = build_engine(level: sky_blocked_level)
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "origin" => "0 0 16",
      "spawnflags" => "2"
    )
    shooter.instance_variable_set(:@triggered, true)
    engine.instance_variable_set(:@entities, [shooter])
    engine.send(:setup_misc_entities)

    engine.send(:update_triggered_misc_entities)
    engine.send(:update_projectiles, 0.1)

    assert_empty engine.instance_variable_get(:@projectiles)
    assert_empty particles.gunshots
    refute_includes sound_events.weapon_sounds, "enforcer/enfstop.wav"
  end

  def test_spike_projectile_impacts_solid_non_damageable_entity_like_quake
    engine = build_engine
    particles = FakeParticles.new
    blocker = Quake::Entity.new(
      "classname" => "func_illusionary",
      "origin" => "40 0 16"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_empty particles.bloods
    assert_equal 1, particles.gunshots.size
    assert_equal 10, particles.gunshots.first.fetch(:count)
    assert_empty engine.instance_variable_get(:@projectiles)
    refute blocker.removed?
  end

  def test_super_spike_projectile_non_damageable_impact_plays_quake_ricochet_sound
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    blocker = Quake::Entity.new(
      "classname" => "func_illusionary",
      "origin" => "40 0 16"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_spike, spike_event(:super_nailgun))
    with_rand_sequence(engine, 0.0, 0.5) { engine.send(:update_projectiles, 0.1) }

    assert_equal ["weapons/ric2.wav"], sound_events.weapon_sounds
    assert_equal 1, particles.gunshots.size
    assert_equal 20, particles.gunshots.first.fetch(:count)
  end

  def test_spike_projectile_ignores_quake_solid_trigger_entity
    engine = build_engine
    trigger = Quake::Entity.new(
      "classname" => "trigger_once",
      "origin" => "40 0 0",
      "health" => "10"
    )
    trigger.instance_variable_set(:@solid, 1)
    engine.instance_variable_set(:@entities, [trigger])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.01)

    assert_equal 10.0, trigger.health
    projectile = engine.instance_variable_get(:@projectiles).first
    assert_equal :spike, projectile.kind
    assert_in_delta 10.0, projectile.position.x
  end

  def test_spike_projectile_passes_through_quake_solid_trigger
    engine = build_engine
    trigger = Quake::Entity.new(
      "classname" => "trigger_once",
      "origin" => "40 0 0",
      "health" => "10"
    )
    trigger.instance_variable_set(:@solid, 1)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [trigger, target])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    # spike_touch returns on SOLID_TRIGGER; the nail keeps its trajectory
    # and hits whatever is behind the trigger field
    assert_equal 10.0, trigger.health
    assert_equal 21.0, target.health
  end

  def test_spike_projectile_ignores_solid_trigger_without_health_like_quake
    engine = build_engine
    trigger = Quake::Entity.new(
      "classname" => "trigger_once",
      "origin" => "40 0 0"
    )
    trigger.instance_variable_set(:@solid, 1)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [trigger, target])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.send(:update_projectiles, 0.1)

    assert_equal 21.0, target.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_spike_projectile_expires_after_quake_lifetime_without_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_spike, spike_event(:nailgun))
    engine.game_time = 6.0
    engine.send(:update_projectiles, 0.0)

    assert_equal 30.0, target.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_nailgun_spike_alternates_quake_lateral_offsets
    engine = build_engine

    assert_equal 4.0, engine.send(:spike_lateral_offset, :nailgun)
    assert_equal(-4.0, engine.send(:spike_lateral_offset, :nailgun))
    assert_equal 4.0, engine.send(:spike_lateral_offset, :nailgun)
  end

  def test_super_nailgun_spike_uses_center_origin
    engine = build_engine

    assert_equal 0.0, engine.send(:spike_lateral_offset, :super_nailgun)
  end

  def test_triggered_trap_spikeshooter_fires_quake_spike
    engine = build_engine
    sound_events = FakeSoundEvents.new
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "origin" => "10 20 30",
      "angle" => "90"
    )
    shooter.instance_variable_set(:@triggered, true)
    engine.instance_variable_set(:@entities, [shooter])
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.send(:setup_misc_entities)

    engine.send(:update_triggered_misc_entities)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :spike, projectile.kind
    assert_equal Vec3.new(10.0, 20.0, 30.0), projectile.position
    assert_in_delta 0.0, projectile.velocity.x
    assert_in_delta 500.0, projectile.velocity.y
    assert_equal 9, projectile.damage
    assert_same shooter, projectile.owner
    refute shooter.instance_variable_get(:@triggered)
    assert_equal ["weapons/spike2.wav"], sound_events.weapon_sounds
  end

  def test_trap_spikeshooter_sets_quake_movedir_use_and_clears_angles
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "angles" => "0 90 0"
    )
    engine.instance_variable_set(:@entities, [shooter])

    engine.send(:setup_misc_entities)

    assert_vec3_in_delta Vec3.new(0.0, 1.0, 0.0), shooter.move_dir
    assert_equal Vec3::ORIGIN, shooter.angles
    assert_equal :spikeshooter_use, shooter.instance_variable_get(:@use)
  end

  def test_trap_spikeshooter_uses_stored_quake_movedir_when_fired
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "angles" => "0 90 0"
    )
    engine.instance_variable_set(:@entities, [shooter])
    engine.send(:setup_misc_entities)
    shooter.angles = Vec3::ORIGIN
    shooter.angle = 0.0
    shooter.instance_variable_set(:@triggered, true)

    engine.send(:update_triggered_misc_entities)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_in_delta 0.0, projectile.velocity.x
    assert_in_delta 500.0, projectile.velocity.y
  end

  def test_triggered_trap_spikeshooter_superspike_uses_quake_damage
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "spawnflags" => "1"
    )
    shooter.instance_variable_set(:@triggered, true)
    engine.instance_variable_set(:@entities, [shooter])
    engine.send(:setup_misc_entities)

    engine.send(:update_triggered_misc_entities)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :super_spike, projectile.kind
    assert_equal 18, projectile.damage
    assert_equal "progs/spike.mdl", projectile.model
    assert_same shooter, projectile.owner
  end

  def test_triggered_trap_spikeshooter_laser_uses_quake_velocity_and_damage
    engine = build_engine
    sound_events = FakeSoundEvents.new
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "spawnflags" => "2",
      "angle" => "90"
    )
    shooter.instance_variable_set(:@triggered, true)
    engine.instance_variable_set(:@entities, [shooter])
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.send(:setup_misc_entities)

    engine.send(:update_triggered_misc_entities)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :laser, projectile.kind
    assert_in_delta 0.0, projectile.velocity.x
    assert_in_delta 600.0, projectile.velocity.y
    assert_equal 15, projectile.damage
    assert_equal 5.0, projectile.explode_at
    assert_equal "progs/laser.mdl", projectile.model
    assert_equal 5, projectile.movetype
    assert_equal 2, projectile.solid
    assert_equal 8, projectile.effects
    assert_same shooter, projectile.owner
    assert_equal ["enforcer/enfire.wav"], sound_events.weapon_sounds
  end

  def test_trap_projectile_ignores_owner_touch_like_quake
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_spikeshooter",
      "origin" => "40 0 0",
      "health" => "100"
    )
    shooter.instance_variable_set(:@solid, 2)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [shooter, target])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :spike,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(500.0, 0.0, 0.0),
      damage: 9,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 6.0,
      model: "progs/spike.mdl",
      movetype: 9,
      solid: 2,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: shooter
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.25)

    assert_equal 100.0, shooter.health
    assert_equal 41.0, target.health
    assert_same shooter, target.instance_variable_get(:@enemy)
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_laser_projectile_damages_entity_with_quake_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :laser,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 15,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/laser.mdl",
      movetype: 5,
      solid: 2,
      effects: 8,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.2)

    assert_equal 15.0, target.health
    assert_equal "laser", target.instance_variable_get(:@deathtype)
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_laser_projectile_blood_uses_quake_backed_off_impact_position
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :laser,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 15,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/laser.mdl",
      movetype: 5,
      solid: 2,
      effects: 8,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:update_projectiles, 0.2)

    assert_equal 1, particles.bloods.size
    assert_vec3_in_delta Vec3.new(76.0, 0.0, 0.0), particles.bloods.first.fetch(:position)
    assert_equal 15, particles.bloods.first.fetch(:count)
    assert_equal ["enforcer/enfstop.wav"], sound_events.weapon_sounds
  end

  def test_laser_projectile_bloods_negative_health_entity_like_quake
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "-10"
    )
    target.instance_variable_set(:@solid, 2)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :laser,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 15,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/laser.mdl",
      movetype: 5,
      solid: 2,
      effects: 8,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.2)

    assert_equal 1, particles.bloods.size
    assert_equal 15, particles.bloods.first.fetch(:count)
    assert_empty particles.gunshots
  end

  def test_laser_projectile_wall_puff_uses_quake_backed_off_position_and_count
    engine = build_engine(level: blocked_level)
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :laser,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 15,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/laser.mdl",
      movetype: 5,
      solid: 2,
      effects: 8,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.2)

    assert_equal 1, particles.gunshots.size
    assert_vec3_in_delta Vec3.new(42.0, 0.0, 0.0), particles.gunshots.first.fetch(:position), 0.05
    assert_equal 5, particles.gunshots.first.fetch(:count)
    assert_equal ["enforcer/enfstop.wav"], sound_events.weapon_sounds
  end

  def test_laser_projectile_passes_through_quake_solid_trigger
    engine = build_engine
    particles = FakeParticles.new
    trigger = Quake::Entity.new(
      "classname" => "trigger_once",
      "origin" => "40 0 0"
    )
    trigger.instance_variable_set(:@solid, 1)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [trigger])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :laser,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 15,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/laser.mdl",
      movetype: 5,
      solid: 2,
      effects: 8,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.1)

    # SOLID_TRIGGER entities never block missiles; the pickup/trigger's own
    # touch fires instead (and ignores non-players), so the laser flies on
    projectile = engine.instance_variable_get(:@projectiles).first
    refute_nil projectile
    assert_in_delta 60.0, projectile.position.x
    assert_empty particles.gunshots
  end

  def test_trap_shooter_fires_after_quake_wait_and_repeats
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_shooter",
      "angle" => "90",
      "wait" => "0.5",
      "nextthink" => "0.25"
    )
    engine.instance_variable_set(:@entities, [shooter])
    engine.send(:setup_misc_entities)

    assert_equal :spikeshooter_use, shooter.instance_variable_get(:@use)
    assert_equal :shooter_think, shooter.instance_variable_get(:@think)

    engine.game_time = 0.74
    engine.send(:update_triggered_misc_entities)
    assert_empty Array(engine.instance_variable_get(:@projectiles))

    engine.game_time = 0.75
    engine.send(:update_triggered_misc_entities)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :spike, projectile.kind
    assert_in_delta 500.0, projectile.velocity.y
    assert_in_delta 1.25, shooter.think_time
    assert_equal :shooter_think, shooter.instance_variable_get(:@think)

    engine.game_time = 1.25
    engine.send(:update_triggered_misc_entities)

    assert_equal 2, engine.instance_variable_get(:@projectiles).size
  end

  def test_trap_shooter_preserves_negative_quake_wait
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_shooter",
      "angle" => "90",
      "wait" => "-0.5"
    )
    engine.instance_variable_set(:@entities, [shooter])

    engine.send(:setup_misc_entities)

    assert_in_delta(-0.5, shooter.wait)
    assert_in_delta(-0.5, shooter.think_time)

    engine.game_time = 0.0
    engine.send(:update_triggered_misc_entities)

    assert_equal 1, engine.instance_variable_get(:@projectiles).size
    assert_in_delta(-0.5, shooter.think_time)
  end

  def test_trap_shooter_laser_uses_quake_shooter_think_velocity_override
    engine = build_engine
    shooter = Quake::Entity.new(
      "classname" => "trap_shooter",
      "angle" => "90",
      "spawnflags" => "2"
    )
    engine.instance_variable_set(:@entities, [shooter])
    engine.send(:setup_misc_entities)

    engine.game_time = 1.0
    engine.send(:update_triggered_misc_entities)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :laser, projectile.kind
    assert_in_delta 500.0, projectile.velocity.y
    assert_equal 15, projectile.damage
    assert_equal 6.0, projectile.explode_at
  end

  def test_misc_fireball_sets_quake_emitter_state_and_initial_think
    engine = build_engine
    emitter = Quake::Entity.new("classname" => "misc_fireball")
    engine.instance_variable_set(:@entities, [emitter])

    with_rand_sequence(engine, 0.25) { engine.send(:setup_misc_entities) }

    assert_equal "fireball", emitter.classname
    assert_equal 0.0, emitter.speed
    assert_in_delta 1.25, emitter.think_time
    assert_equal :fire_fly, emitter.instance_variable_get(:@think)
    assert emitter.instance_variable_get(:@fireball_emitter)
  end

  def test_info_null_removes_itself_on_spawn_like_quake
    engine = build_engine
    null = Quake::Entity.new("classname" => "info_null")
    notnull = Quake::Entity.new("classname" => "info_notnull")
    engine.instance_variable_set(:@entities, [null, notnull])

    engine.send(:setup_misc_entities)

    assert null.removed?
    refute notnull.removed?
  end

  def test_light_without_targetname_removes_itself_on_spawn_like_quake
    engine = build_engine
    inert = Quake::Entity.new("classname" => "light")
    targeted = Quake::Entity.new("classname" => "light", "targetname" => "toggle_light")
    engine.instance_variable_set(:@entities, [inert, targeted])

    engine.send(:setup_misc_entities)

    assert inert.removed?
    refute targeted.removed?
  end

  def test_targeted_toggle_lights_initialize_quake_lightstyle
    engine = build_engine
    off = Quake::Entity.new(
      "classname" => "light",
      "targetname" => "toggle_light",
      "style" => "32",
      "spawnflags" => "1"
    )
    on = Quake::Entity.new(
      "classname" => "light_fluoro",
      "targetname" => "toggle_hum",
      "style" => "33"
    )
    static_style = Quake::Entity.new(
      "classname" => "light",
      "targetname" => "static_light",
      "style" => "10"
    )
    engine.instance_variable_set(:@entities, [off, on, static_style])

    engine.send(:setup_misc_entities)

    assert_equal "a", off.lightstyle
    assert_equal "m", on.lightstyle
    assert_equal :light_use, off.instance_variable_get(:@use)
    assert_equal :light_use, on.instance_variable_get(:@use)
    assert_nil static_style.lightstyle
    assert_nil static_style.instance_variable_get(:@use)
  end

  def test_light_fluorospark_defaults_zero_style_to_quake_ten
    defaulted = Quake::Entity.new("classname" => "light_fluorospark")
    explicit_zero = Quake::Entity.new("classname" => "light_fluorospark", "style" => "0")

    assert_equal 10, defaulted.style
    assert_equal 10, explicit_zero.style
  end

  def test_air_bubbles_removes_itself_on_spawn_like_quake
    engine = build_engine
    bubbles = Quake::Entity.new("classname" => "air_bubbles")
    engine.instance_variable_set(:@entities, [bubbles])

    engine.send(:setup_misc_entities)

    assert bubbles.removed?
  end

  def test_noclass_removes_itself_on_spawn_like_quake
    engine = build_engine
    noclass = Quake::Entity.new("classname" => "noclass")
    engine.instance_variable_set(:@entities, [noclass])

    engine.send(:setup_misc_entities)

    assert noclass.removed?
  end

  def test_misc_noisemaker_uses_quake_initial_think_and_reschedule
    engine = build_engine
    sound_events = NoisemakerSoundEvents.new
    noisemaker = Quake::Entity.new("classname" => "misc_noisemaker")
    engine.instance_variable_set(:@entities, [noisemaker])
    engine.instance_variable_set(:@sound_events, sound_events)

    with_rand_sequence(engine, 0.25) { engine.send(:setup_misc_entities) }

    assert_in_delta 0.35, noisemaker.think_time
    assert_equal :noise_think, noisemaker.instance_variable_get(:@think)

    engine.game_time = 0.34
    engine.send(:update_triggered_misc_entities)
    assert_empty sound_events.noisemakers

    engine.game_time = 0.35
    engine.send(:update_triggered_misc_entities)

    assert_equal [noisemaker], sound_events.noisemakers
    assert_in_delta 0.85, noisemaker.think_time
    assert_equal :noise_think, noisemaker.instance_variable_get(:@think)
  end

  def test_misc_fireball_spawns_quake_lava_ball_and_reschedules
    engine = build_engine
    emitter = Quake::Entity.new(
      "classname" => "misc_fireball",
      "origin" => "10 20 30"
    )
    engine.instance_variable_set(:@entities, [emitter])

    with_rand_sequence(engine, 0.0, 0.25, 0.75, 0.5, 0.4) do
      engine.send(:setup_misc_entities)
      engine.send(:update_triggered_misc_entities)
    end
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :fireball, projectile.kind
    assert_equal Vec3.new(10.0, 20.0, 30.0), projectile.position
    assert_equal Vec3.new(-25.0, 25.0, 100.0), projectile.velocity
    assert_equal 20, projectile.damage
    assert_equal 5.0, projectile.explode_at
    assert_equal "progs/lavaball.mdl", projectile.model
    assert_equal 6, projectile.movetype
    assert_equal 1, projectile.solid
    assert_nil projectile.owner
    assert_in_delta 5.0, emitter.think_time
    assert_equal :fire_fly, emitter.instance_variable_get(:@think)
  end

  def test_misc_fireball_speed_adds_to_quake_vertical_random_velocity
    engine = build_engine
    emitter = Quake::Entity.new("classname" => "misc_fireball", "speed" => "900")
    engine.instance_variable_set(:@entities, [emitter])

    with_rand_sequence(engine, 0.0, 0.5, 0.5, 0.5, 0.0) do
      engine.send(:setup_misc_entities)
      engine.send(:update_triggered_misc_entities)
    end
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal Vec3.new(0.0, 0.0, 1000.0), projectile.velocity
  end

  def test_fireball_projectile_damages_entity_with_quake_touch_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [target])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :fireball,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 20,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/lavaball.mdl",
      movetype: 6,
      solid: 1,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.2)

    assert_equal 10.0, target.health
    assert_equal "fireball", target.instance_variable_get(:@enemy).classname
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_fireball_projectile_passes_through_quake_solid_trigger
    engine = build_engine
    trigger = Quake::Entity.new(
      "classname" => "trigger_once",
      "origin" => "40 0 0"
    )
    trigger.instance_variable_set(:@solid, 1)
    engine.instance_variable_set(:@entities, [trigger])
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :fireball,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 0.0),
      damage: 20,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: "progs/lavaball.mdl",
      movetype: 6,
      solid: 1,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.1)

    projectile = engine.instance_variable_get(:@projectiles).first
    refute_nil projectile
    assert_in_delta 60.0, projectile.position.x
    refute trigger.removed?
  end

  def test_rocket_launcher_spawns_quake_projectile
    engine = build_engine

    engine.send(:fire_rocket, rocket_event)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :rocket, projectile.kind
    assert_equal Vec3.new(8.0, 0.0, 16.0), projectile.position
    assert_equal Vec3.new(1000.0, 0.0, 0.0), projectile.velocity
    assert_equal 100, projectile.damage
    assert_equal 20, projectile.damage_variance
    assert_equal 120, projectile.radius_damage
    assert_equal 5.0, projectile.explode_at
    assert_equal "progs/missile.mdl", projectile.model
    assert_equal 9, projectile.movetype
    assert_equal 2, projectile.solid
    assert_same engine.player_state, projectile.owner
  end

  def test_rocket_projectile_emits_quake_rocket_trail_while_in_flight
    engine = build_engine
    particles = FakeParticles.new
    engine.instance_variable_set(:@particles, particles)

    engine.send(:fire_rocket, rocket_event)
    engine.send(:update_projectiles, 0.01)

    assert_equal 1, particles.rocket_trails.size
    trail = particles.rocket_trails.first
    assert_vec3_in_delta Vec3.new(8.0, 0.0, 16.0), trail.fetch(:start)
    assert_vec3_in_delta Vec3.new(18.0, 0.0, 16.0), trail.fetch(:end)
    assert_equal 0, trail.fetch(:type)
  end

  def test_projectile_trail_type_comes_from_quake_mdl_flags
    cases = {
      "progs/gib1.mdl" => [4, 2],
      "progs/zom_gib.mdl" => [32, 4],
      "progs/w_spike.mdl" => [16, 3],
      "progs/lavaball.mdl" => [64, 5],
      "progs/missile.mdl" => [1, 0],
      "progs/grenade.mdl" => [2, 1],
      "progs/v_spike.mdl" => [128, 6]
    }

    cases.each do |model, (flags, trail_type)|
      engine = build_engine
      particles = FakeParticles.new
      engine.instance_variable_set(:@particles, particles)
      engine.instance_variable_set(:@mdl_cache, { model => Struct.new(:flags).new(flags) })

      engine.send(:emit_projectile_trail, trail_projectile(kind: :spike, model: model), Vec3.new(8.0, 0.0, 0.0))

      assert_equal trail_type, particles.rocket_trails.first.fetch(:type), model
    end
  end

  def test_projectile_trail_flags_follow_quake_branch_priority
    engine = build_engine
    particles = FakeParticles.new
    model = "progs/mixed.mdl"
    flags = 4 | 32 | 16 | 64 | 1 | 2 | 128
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@mdl_cache, { model => Struct.new(:flags).new(flags) })

    engine.send(:emit_projectile_trail, trail_projectile(kind: :rocket, model: model), Vec3.new(8.0, 0.0, 0.0))

    assert_equal 2, particles.rocket_trails.first.fetch(:type)
  end

  def test_rocket_projectile_renders_alias_model_with_quake_vectoangles
    engine = build_engine
    renderer = FakeAliasRenderer.new
    engine.game_time = 1.25
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :rocket,
      position: Vec3.new(1.0, 2.0, 3.0),
      velocity: Vec3.new(0.0, 1000.0, 0.0),
      damage: 100,
      damage_variance: 20,
      radius_damage: 120,
      explode_at: 5.0,
      model: "progs/missile.mdl",
      movetype: 9,
      solid: 2,
      effects: 0,
      angles: Vec3.new(0.0, 90.0, 0.0),
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])
    engine.instance_variable_set(:@mdl_renderers, { "progs/missile.mdl" => renderer })

    engine.send(:render_projectiles)

    assert_equal 1, renderer.calls.size
    call = renderer.calls.first
    assert_equal 0, call.fetch(:frame_index)
    assert_equal Vec3.new(1.0, 2.0, 3.0), call.fetch(:position)
    assert_equal 90, call.fetch(:yaw)
    assert_equal 0, call.fetch(:pitch)
    assert_equal 0.0, call.fetch(:roll)
    assert_equal 1.25, call.fetch(:time)
  end

  def test_rocket_projectile_applies_quake_direct_and_radius_damage_on_touch
    engine = build_engine
    direct = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "150"
    )
    splash = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "140 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [direct, splash])
    engine.send(:fire_rocket, rocket_event)
    engine.stub(:rand, 0.0) do
      engine.send(:update_projectiles, 0.1)
    end

    assert_equal 50.0, direct.health
    assert_equal 58.0, splash.health
    assert_same engine.player_state, direct.instance_variable_get(:@enemy)
    assert_same engine.player_state, splash.instance_variable_get(:@enemy)
    assert_equal "rocket", direct.instance_variable_get(:@deathtype)
    assert_equal "rocket", splash.instance_variable_get(:@deathtype)
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_rocket_projectile_radius_damage_ignores_direct_hit
    engine = build_engine
    direct = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [direct])
    engine.send(:fire_rocket, rocket_event)
    engine.stub(:rand, 0.0) do
      engine.send(:update_projectiles, 0.1)
    end

    assert_equal 50.0, direct.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_rocket_projectile_explodes_on_solid_non_damageable_entity_like_quake
    engine = build_engine
    particles = FakeParticles.new
    blocker = Quake::Entity.new(
      "classname" => "func_illusionary",
      "origin" => "40 0 16"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_rocket, rocket_event)
    engine.stub(:rand, 0.0) do
      engine.send(:update_projectiles, 0.1)
    end

    assert_equal 1, particles.explosions.size
    assert_empty engine.instance_variable_get(:@projectiles)
    refute blocker.removed?
    assert_nil blocker.instance_variable_get(:@deathtype)
  end

  def test_rocket_projectile_sets_quake_deathtype_on_positive_health_blocker
    engine = build_engine
    blocker = Quake::Entity.new(
      "classname" => "func_wall",
      "origin" => "40 0 16",
      "health" => "25"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_rocket, rocket_event)
    engine.stub(:rand, 0.0) do
      engine.send(:update_projectiles, 0.1)
    end

    assert_equal 25.0, blocker.health
    assert_equal "rocket", blocker.instance_variable_get(:@deathtype)
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_rocket_projectile_world_impact_does_not_apply_radius_damage_through_wall
    engine = build_engine(level: blocked_level)
    splash = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [splash])

    engine.send(:fire_rocket, rocket_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal 150.0, splash.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_rocket_projectile_world_impact_applies_radius_damage_with_line_of_sight
    engine = build_engine(level: blocked_level)
    splash = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "20 80 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [splash])

    engine.send(:fire_rocket, rocket_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal 73.0, splash.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_radius_damage_uses_single_quake_center_candamage_trace_for_brush_models
    brush_model = bsp_model(mins: Vec3.new(52.0, -8.0, -8.0), maxs: Vec3.new(68.0, 8.0, 8.0))
    engine = build_engine(level: level_with_models([bsp_model, brush_model]))
    engine.instance_variable_set(:@player, nil)
    button = Quake::Entity.new(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "100"
    )
    button.instance_variable_set(:@takedamage, 1)
    engine.instance_variable_set(:@entities, [button])

    endpoints = []
    trace = lambda do |_level, _from, to, _brush_entities, hull_num:|
      endpoints << to
      fraction = to.x < 50.0 ? 1.0 : 0.0
      Quake::Physics::TraceResult.new(
        all_solid: false,
        start_solid: false,
        in_open: true,
        in_water: false,
        fraction: fraction,
        end_pos: to,
        plane_normal: nil,
        plane_dist: nil
      )
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace) do
      engine.send(:apply_radius_damage, Vec3::ORIGIN, 120.0)
    end

    assert_equal 100.0, button.health
    assert_equal 1, endpoints.size
    assert_vec3_in_delta Vec3.new(60.0, 0.0, 0.0), endpoints.first
  end

  def test_radius_damage_uses_quake_offset_candamage_traces_for_entities
    engine = build_engine(level: level_with_models([bsp_model]))
    engine.instance_variable_set(:@player, nil)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [target])

    endpoints = []
    trace = lambda do |_level, _from, to, _brush_entities, hull_num:|
      endpoints << to
      visible = to == Vec3.new(95.0, 15.0, 0.0)
      Quake::Physics::TraceResult.new(
        all_solid: false,
        start_solid: false,
        in_open: true,
        in_water: false,
        fraction: visible ? 1.0 : 0.0,
        end_pos: to,
        plane_normal: nil,
        plane_dist: nil
      )
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace) do
      engine.send(:apply_radius_damage, Vec3::ORIGIN, 120.0)
    end

    assert_equal 70.0, target.health
    assert_equal 2, endpoints.size
    assert_vec3_in_delta Vec3.new(80.0, 0.0, 0.0), endpoints[0]
    assert_vec3_in_delta Vec3.new(95.0, 15.0, 0.0), endpoints[1]
  end

  def test_radius_damage_skips_quake_solid_not_entities
    engine = build_engine
    engine.instance_variable_set(:@player, nil)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "0 0 0",
      "health" => "50"
    )
    target.instance_variable_set(:@solid, 0)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:apply_radius_damage, Vec3::ORIGIN, 120.0)

    assert_equal 50.0, target.health
  end

  def test_rocket_explosion_effect_is_backed_off_like_quake_temp_entity
    engine = build_engine(level: blocked_level)
    particles = FakeParticles.new
    engine.instance_variable_set(:@particles, particles)

    engine.send(:fire_rocket, rocket_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal 1, particles.explosions.size
    assert_vec3_in_delta Vec3.new(42.0, 0.0, 16.0), particles.explosions.first, 0.05
  end

  def test_rocket_explosion_plays_quake_temp_explosion_sound
    engine = build_engine(level: blocked_level)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_rocket, rocket_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal ["weapons/r_exp3.wav"], sound_events.weapon_sounds
  end

  def test_rocket_explosion_spawns_quake_temp_dynamic_light
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player, nil)
    engine.instance_variable_set(:@particles, nil)
    engine.instance_variable_set(:@sound_events, nil)
    engine.game_time = 2.0
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :rocket,
      position: Vec3.new(8.0, 0.0, 16.0),
      velocity: Vec3.new(1000.0, 0.0, 0.0),
      damage: 100,
      damage_variance: 20,
      radius_damage: 120,
      explode_at: 5.0,
      model: "progs/missile.mdl",
      movetype: 9,
      solid: 2,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )

    engine.send(:explode_projectile, projectile, Vec3.new(50.0, 0.0, 16.0))
    engine.send(:build_dynamic_lights)

    light = engine.dynamic_lights.first
    assert_equal 0, light.key
    assert_vec3_in_delta Vec3.new(42.0, 0.0, 16.0), light.origin
    assert_equal 350.0, light.radius
    assert_equal 0.0, light.minlight
    assert_in_delta 2.5, light.die

    engine.game_time = 2.25
    engine.send(:build_dynamic_lights)
    assert_equal 275.0, engine.dynamic_lights.first.radius

    engine.game_time = 2.501
    engine.send(:build_dynamic_lights)
    assert_empty engine.dynamic_lights
  end

  def test_color_mapped_temp_explosion_matches_quake_particles_sound_and_light
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    origin = Vec3.new(12.0, 24.0, 36.0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 4.0

    engine.send(:spawn_temp_color_mapped_explosion, origin, color_start: 10, color_length: 3)
    engine.send(:build_dynamic_lights)

    assert_equal [{ position: origin, color_start: 10, color_length: 3 }], particles.color_mapped_explosions
    assert_equal ["weapons/r_exp3.wav"], sound_events.weapon_sounds
    light = engine.dynamic_lights.first
    assert_equal 0, light.key
    assert_vec3_in_delta origin, light.origin
    assert_equal 350.0, light.radius
    assert_equal 0.0, light.minlight
    assert_in_delta 4.5, light.die, 0.000001

    engine.game_time = 4.25
    engine.send(:build_dynamic_lights)
    assert_equal 275.0, engine.dynamic_lights.first.radius
  end

  def test_tar_temp_explosion_matches_quake_blob_particles_and_sound_without_light
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    origin = Vec3.new(1.0, 2.0, 3.0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:spawn_temp_tar_explosion, origin)
    engine.send(:build_dynamic_lights)

    assert_equal [origin], particles.blob_explosions
    assert_equal ["weapons/r_exp3.wav"], sound_events.weapon_sounds
    assert_empty engine.dynamic_lights
  end

  def test_spike_temp_entities_match_quake_particle_counts_and_impact_sounds
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    origin = Vec3.new(8.0, 16.0, 24.0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)

    with_rand_sequence(engine, 0.2, 0.0, 0.5) do
      engine.send(:spawn_temp_spike_impact, origin)
      engine.send(:spawn_temp_super_spike_impact, origin)
    end

    assert_equal [
      { position: origin, count: 10 },
      { position: origin, count: 20 }
    ], particles.gunshots
    assert_equal ["weapons/tink1.wav", "weapons/ric2.wav"], sound_events.weapon_sounds
  end

  def test_wizard_and_knight_spike_temp_entities_match_quake_colors_counts_and_sounds
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    origin = Vec3.new(3.0, 6.0, 9.0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:spawn_temp_wizard_spike_impact, origin)
    engine.send(:spawn_temp_knight_spike_impact, origin)

    assert_equal [
      { position: origin, color: 20, count: 30 },
      { position: origin, color: 226, count: 20 }
    ], particles.run_particle_effects
    assert_equal ["wizard/hit.wav", "hknight/hit.wav"], sound_events.weapon_sounds
  end

  def test_gunshot_temp_entity_matches_quake_particle_count_without_sound
    engine = build_engine
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    origin = Vec3.new(4.0, 5.0, 6.0)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:spawn_temp_gunshot_impact, origin)

    assert_equal [{ position: origin, count: 20 }], particles.gunshots
    assert_empty sound_events.weapon_sounds
  end

  def test_rocket_splash_applies_quake_half_damage_to_attacker
    engine = build_engine(level: blocked_level)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.stub(:rand, 0.0) do
      engine.send(:fire_rocket, rocket_event)
      engine.send(:update_projectiles, 0.1)
    end

    assert_equal 52, engine.player_state.health
    assert_equal "rocket", engine.player_state.deathtype
    assert_equal [:pain1], sound_events.player_events
  end

  def test_rocket_projectile_expires_after_quake_lifetime_without_exploding
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_rocket, rocket_event)
    engine.game_time = 5.0
    engine.send(:update_projectiles, 0.0)

    assert_equal 150.0, target.health
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_lightning_damages_entity_with_quake_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 20.0, target.health
  end

  def test_lightning_spawns_quake_temp_beam
    engine = build_engine
    engine.game_time = 3.0

    engine.send(:fire_lightning, lightning_event)

    beam = engine.instance_variable_get(:@temporary_beams).first
    assert_equal Quake::Game::Engine::VIEW_ENTITY, beam.entity
    assert_equal "progs/bolt2.mdl", beam.model
    assert_in_delta 3.2, beam.end_time, 0.000001
    assert_vec3_in_delta Vec3.new(0.0, 0.0, 16.0), beam.start
    assert_vec3_in_delta Vec3.new(600.0, 0.0, 16.0), beam.finish
  end

  def test_quake_temp_beam_replaces_same_entity_and_expires
    engine = build_engine
    engine.game_time = 2.0
    engine.send(
      :spawn_temp_lightning_beam,
      entity: 7,
      start: Vec3::ORIGIN,
      finish: Vec3.new(75.0, 0.0, 0.0),
      model: "progs/bolt.mdl"
    )
    engine.game_time = 2.1

    engine.send(
      :spawn_temp_lightning_beam,
      entity: 7,
      start: Vec3.new(1.0, 2.0, 3.0),
      finish: Vec3.new(1.0, 2.0, 63.0),
      model: "progs/bolt3.mdl"
    )

    beams = engine.instance_variable_get(:@temporary_beams)
    assert_equal 1, beams.size
    assert_equal "progs/bolt3.mdl", beams.first.model
    assert_in_delta 2.3, beams.first.end_time, 0.000001

    engine.game_time = 2.301
    engine.send(:update_temporary_entities)
    assert_empty engine.instance_variable_get(:@temporary_beams)
  end

  def test_quake_temp_beam_segments_use_thirty_unit_spacing_and_angles
    engine = build_engine
    engine.game_time = 1.0
    beam = engine.send(
      :spawn_temp_lightning_beam,
      entity: 7,
      start: Vec3::ORIGIN,
      finish: Vec3.new(75.0, 0.0, 0.0),
      model: "progs/bolt.mdl"
    )

    segments = with_rand_sequence(engine, 0.0, 0.5, 0.999) { engine.send(:beam_segments, beam) }

    assert_equal 3, segments.size
    assert_equal [0, 180, 359], segments.map(&:roll)
    assert_equal [0, 0, 0], segments.map(&:pitch)
    assert_equal [0, 0, 0], segments.map(&:yaw)
    assert_vec3_in_delta Vec3::ORIGIN, segments[0].origin
    assert_vec3_in_delta Vec3.new(30.0, 0.0, 0.0), segments[1].origin
    assert_vec3_in_delta Vec3.new(60.0, 0.0, 0.0), segments[2].origin
  end

  def test_quake_view_entity_beam_start_tracks_player_origin
    engine = build_engine
    beam = engine.send(
      :spawn_temp_lightning_beam,
      entity: Quake::Game::Engine::VIEW_ENTITY,
      start: Vec3::ORIGIN,
      finish: Vec3.new(90.0, 0.0, 16.0),
      model: "progs/bolt2.mdl"
    )
    engine.player.position = Vec3.new(10.0, 0.0, 0.0)

    segment = with_rand_sequence(engine, 0.0) { engine.send(:beam_segments, beam).first }

    assert_vec3_in_delta Vec3.new(10.0, 0.0, 16.0), segment.origin
  end

  def test_render_temp_beams_uses_quake_alias_segments
    engine = build_engine
    renderer = FakeAliasRenderer.new
    engine.instance_variable_set(:@mdl_renderers, { "progs/bolt2.mdl" => renderer })
    engine.game_time = 1.0
    engine.send(
      :spawn_temp_lightning_beam,
      entity: 7,
      start: Vec3::ORIGIN,
      finish: Vec3.new(60.0, 0.0, 0.0),
      model: "progs/bolt2.mdl"
    )

    with_rand_sequence(engine, 0.25, 0.5) { engine.send(:render_temp_beams) }

    assert_equal 2, renderer.calls.size
    first = renderer.calls.first
    assert_equal 0, first.fetch(:frame_index)
    assert_vec3_in_delta Vec3::ORIGIN, first.fetch(:position)
    assert_equal 0, first.fetch(:yaw)
    assert_equal 0, first.fetch(:pitch)
    assert_equal 90, first.fetch(:roll)
    assert_equal 255.0, first.fetch(:ambient_light)
    assert_equal 255.0, first.fetch(:shade_light)
  end

  def test_lightning_direct_player_hit_adds_quake_vertical_kick
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "player",
      "origin" => "100 0 0",
      "health" => "50"
    )
    target.instance_variable_set(:@movetype, Quake::Game::Engine::MOVETYPE_WALK)
    target.instance_variable_set(:@takedamage, 2)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 20.0, target.health
    assert_in_delta 390.408, target.velocity.z, 0.001
  end

  def test_lightning_blood_effect_matches_quake_temp_entity
    engine = build_engine
    particles = FakeParticles.new
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_empty particles.bloods
    assert_equal 1, particles.lightning_bloods.size
    assert_vec3_in_delta Vec3.new(84.0, 0.0, 2.225), particles.lightning_bloods.first, 0.001
  end

  def test_lightning_is_blocked_by_solid_non_damageable_entity_like_quake
    engine = build_engine
    particles = FakeParticles.new
    blocker = Quake::Entity.new(
      "classname" => "func_illusionary",
      "origin" => "40 0 0"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@entities, [blocker, target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 50.0, target.health
    assert_empty particles.bloods
    refute blocker.removed?
  end

  # weapons.qc LightningDamage discards the result of normalize(f), so the
  # side offset is built from the unnormalized delta: a long beam pushes the
  # side traces thousands of units away and they miss targets near the beam
  def test_lightning_side_traces_use_quake_unnormalized_offset_and_miss_nearby_targets
    engine = build_engine
    engine.player.instance_variable_set(:@yaw, 90.0)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "20 100 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 50.0, target.health
  end

  # weapons.qc LightningDamage: f = p2 - p1 (normalize result discarded),
  # f_x = 0 - f_y, f_y = f_x, f = f * 16 -- a delta with y = -1 yields a
  # (16, 16, 0) side offset that can hit a target the center trace misses
  def test_lightning_side_trace_offset_matches_quake_unnormalized_delta
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "60 30 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:lightning_damage, Vec3.new(0.0, 0.0, 0.0), Vec3.new(100.0, -1.0, 0.0), 30)

    assert_equal 20.0, target.health
  end

  def test_lightning_side_trace_uses_quake_mutated_component_offset
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 32 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 50.0, target.health
  end

  def test_lightning_does_not_damage_same_entity_on_multiple_traces
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "100"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 70.0, target.health
  end

  def test_lightning_duplicate_side_traces_do_not_continue_past_first_entity_like_quake
    engine = build_engine
    engine.player.instance_variable_set(:@yaw, 90.0)
    center = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "0 100 0",
      "health" => "50"
    )
    left = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "16 120 0",
      "health" => "50"
    )
    right = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "-16 120 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [center, left, right])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 20.0, center.health
    assert_equal 50.0, left.health
    assert_equal 50.0, right.health
  end

  def test_lightning_range_is_limited_to_600_units
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "700 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 50.0, target.health
  end

  def test_lightning_world_trace_blocks_entity_damage
    engine = build_engine(level: blocked_level)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_lightning, lightning_event)

    assert_equal 50.0, target.health
  end

  def test_underwater_lightning_consumes_all_cells_and_applies_quake_radius_damage
    engine = build_engine
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 4)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@entities, [target])
    engine.player.water_level = 2

    engine.send(:fire_weapon)

    assert_equal 0, player_state.ammo[:cells]
    assert_equal 31, player_state.health
    assert_in_delta(-552.0, engine.player.velocity.z, 0.001)
    assert_equal 50.0, target.health
    assert_in_delta 0.1, engine.instance_variable_get(:@attack_finished), 0.000001
    assert_in_delta 1.0, player_state.show_hostile
  end

  def test_deathmatch_four_underwater_lightning_can_use_quake_selfwater_branch
    engine = build_engine
    sound_events = FakeSoundEvents.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 4)
    engine.deathmatch = 4
    engine.game_time = 1.0
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@player_state, player_state)
    engine.player.water_level = 2

    with_rand_sequence(engine, 0.5) { engine.send(:fire_weapon) }

    assert_equal "selfwater", player_state.deathtype
    assert_equal(-99, player_state.health)
    assert_equal 4, player_state.ammo[:cells]
    assert_equal ["weapons/lstart.wav", "weapons/lhit.wav"], sound_events.weapon_sounds
    refute_empty engine.instance_variable_get(:@temporary_beams)
  end

  def test_deathmatch_four_underwater_lightning_can_use_quake_radius_branch
    engine = build_engine
    sound_events = FakeSoundEvents.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 4)
    engine.deathmatch = 4
    engine.game_time = 1.0
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@player_state, player_state)
    engine.player.water_level = 2

    with_rand_sequence(engine, 0.500001) { engine.send(:fire_weapon) }

    assert_equal "", player_state.deathtype
    assert_equal 31, player_state.health
    assert_equal 0, player_state.ammo[:cells]
    assert_equal ["weapons/lstart.wav"], sound_events.weapon_sounds
    assert_empty Array(engine.instance_variable_get(:@temporary_beams))
  end

  def test_underwater_lightning_without_cells_switches_to_quake_best_weapon
    engine = build_engine
    sound_events = FakeSoundEvents.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 0)
    player_state.current_weapon = :lightning_gun
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@player_state, player_state)
    engine.player.water_level = 2
    engine.game_time = 4.0

    engine.send(:fire_weapon)

    assert_equal :shotgun, player_state.current_weapon
    assert_equal 0, player_state.ammo[:cells]
    assert_equal 100, player_state.health
    assert_equal 0.0, engine.instance_variable_get(:@attack_finished)
    assert_empty sound_events.weapon_sounds
  end

  def test_lightning_at_feet_water_level_uses_normal_beam
    engine = build_engine
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 4)
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 0 0",
      "health" => "50"
    )
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@entities, [target])
    engine.player.water_level = 1

    engine.send(:fire_weapon)

    assert_equal 3, player_state.ammo[:cells]
    assert_equal 20.0, target.health
  end

  def test_lightning_weapon_sounds_match_quake_start_and_hit_throttle
    engine = build_engine
    sound_events = FakeSoundEvents.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 10)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@player_state, player_state)

    engine.game_time = 1.0
    engine.send(:fire_weapon)
    engine.game_time = 1.1
    engine.send(:fire_weapon)
    engine.game_time = 1.5
    engine.send(:fire_weapon)
    engine.game_time = 1.61
    engine.send(:fire_weapon)

    # weapons.qc W_Attack replays lstart.wav on every refire while lhit.wav
    # is throttled by t_width (0.6s)
    assert_equal [
      "weapons/lstart.wav",
      "weapons/lhit.wav",
      "weapons/lstart.wav",
      "weapons/lstart.wav",
      "weapons/lstart.wav",
      "weapons/lhit.wav"
    ], sound_events.weapon_sounds
  end

  def test_underwater_lightning_plays_quake_start_sound_before_discharge
    engine = build_engine
    sound_events = FakeSoundEvents.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 4)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@player_state, player_state)
    engine.player.water_level = 2
    engine.game_time = 1.0

    engine.send(:fire_weapon)

    assert_equal ["weapons/lstart.wav"], sound_events.weapon_sounds
  end

  def test_grenade_launcher_spawns_quake_projectile
    engine = build_engine

    engine.send(:fire_grenade, grenade_event)
    projectile = engine.instance_variable_get(:@projectiles).first

    assert_equal :grenade, projectile.kind
    assert_equal Vec3::ORIGIN, projectile.position
    assert_equal Vec3.new(600.0, 0.0, 200.0), projectile.velocity
    assert_equal 120, projectile.damage
    assert_nil projectile.damage_variance
    assert_equal 120, projectile.radius_damage
    assert_equal 2.5, projectile.explode_at
    assert_equal "progs/grenade.mdl", projectile.model
    assert_equal 10, projectile.movetype
    assert_equal 2, projectile.solid
    assert_equal Vec3.new(300.0, 300.0, 300.0), projectile.avelocity
    assert_same engine.player_state, projectile.owner
  end

  def test_pitched_grenade_velocity_matches_quakec_random_jitter
    engine = build_engine
    engine.player.instance_variable_set(:@pitch, 30.0)

    with_rand_sequence(engine, 0.75, 0.25) do
      engine.send(:fire_grenade, grenade_event)
    end

    projectile = engine.instance_variable_get(:@projectiles).first
    expected = engine.player.forward * 600.0 +
               engine.player.up * 200.0 +
               engine.player.right * 5.0 +
               engine.player.up * -5.0
    assert_vec3_in_delta expected, projectile.velocity
  end

  def test_deathmatch_four_grenade_damages_shooter_and_extends_quake_attack_finished
    engine = build_engine
    player_state = engine.player_state
    engine.deathmatch = 4
    engine.game_time = 3.0
    engine.instance_variable_set(:@attack_finished, 3.6)

    engine.send(:fire_grenade, grenade_event)

    assert_equal 90, player_state.health
    assert_in_delta 4.1, engine.instance_variable_get(:@attack_finished)
    projectile = engine.instance_variable_get(:@projectiles).first
    assert_equal :grenade, projectile.kind
    assert_in_delta 5.5, projectile.explode_at
  end

  def test_grenade_projectile_emits_quake_smoke_trail_while_in_flight
    engine = build_engine
    particles = FakeParticles.new
    engine.instance_variable_set(:@particles, particles)

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal 1, particles.rocket_trails.size
    trail = particles.rocket_trails.first
    assert_vec3_in_delta Vec3::ORIGIN, trail.fetch(:start)
    assert_vec3_in_delta Vec3.new(60.0, 0.0, 12.0), trail.fetch(:end)
    assert_equal 1, trail.fetch(:type)
  end

  def test_grenade_projectile_render_uses_negative_quake_pitch
    engine = build_engine
    renderer = FakeAliasRenderer.new
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :grenade,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(600.0, 0.0, 200.0),
      damage: 120,
      damage_variance: nil,
      radius_damage: 120,
      explode_at: 2.5,
      model: "progs/grenade.mdl",
      movetype: 10,
      solid: 2,
      effects: 0,
      angles: Vec3.new(18.0, 0.0, 0.0),
      avelocity: Vec3.new(300.0, 300.0, 300.0),
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@projectiles, [projectile])
    engine.instance_variable_set(:@mdl_renderers, { "progs/grenade.mdl" => renderer })

    engine.send(:render_projectiles)

    call = renderer.calls.first
    assert_equal 0, call.fetch(:yaw)
    assert_equal(-18, call.fetch(:pitch))
    assert_equal 0.0, call.fetch(:roll)
  end

  def test_grenade_projectile_angles_advance_by_quake_avelocity
    engine = build_engine

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    projectile = engine.instance_variable_get(:@projectiles).first
    assert_vec3_in_delta Vec3.new(48.0, 30.0, 30.0), projectile.angles
  end

  def test_grenade_explodes_after_quake_fuse_with_radius_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "80 0 0",
      "health" => "150"
    )
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_grenade, grenade_event)
    engine.game_time = 2.5
    engine.send(:update_projectiles, 0.0)

    assert_equal 70.0, target.health
    assert_same engine.player_state, target.instance_variable_get(:@enemy)
    assert_equal "grenade", target.instance_variable_get(:@deathtype)
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_grenade_explosion_plays_quake_temp_explosion_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_grenade, grenade_event)
    engine.game_time = 2.5
    engine.send(:update_projectiles, 0.0)

    assert_equal ["weapons/r_exp3.wav"], sound_events.weapon_sounds
  end

  def test_grenade_splash_applies_quake_half_damage_to_attacker
    engine = build_engine

    engine.send(:fire_grenade, grenade_event)
    engine.game_time = 2.5
    engine.send(:update_projectiles, 0.0)

    assert_equal 41, engine.player_state.health
  end

  def test_grenade_direct_touch_explodes_with_radius_damage
    engine = build_engine
    target = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "40 0 0",
      "health" => "150"
    )
    target.instance_variable_set(:@takedamage, 2)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    assert target.health < 150.0
    assert_empty engine.instance_variable_get(:@projectiles)
  end

  def test_grenade_touch_bounces_off_non_aim_damageable_like_quake
    engine = build_engine
    sound_events = FakeSoundEvents.new
    target = Quake::Entity.new(
      "classname" => "func_button",
      "origin" => "40 0 0",
      "health" => "10"
    )
    target.instance_variable_set(:@takedamage, 1)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@entities, [target])

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal 10.0, target.health
    assert_equal [:grenade_bounce], sound_events.grenade_events
    refute_empty engine.instance_variable_get(:@projectiles)
  end

  def test_grenade_touch_bounces_off_solid_non_damageable_entity_like_quake
    engine = build_engine
    sound_events = FakeSoundEvents.new
    blocker = Quake::Entity.new(
      "classname" => "misc_fire",
      "origin" => "40 0 0"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@entities, [blocker])

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal [:grenade_bounce], sound_events.grenade_events
    refute_empty engine.instance_variable_get(:@projectiles)
    refute blocker.removed?
  end

  def test_grenade_touch_clears_quake_avelocity_when_stopped
    engine = build_engine
    sound_events = FakeSoundEvents.new
    blocker = Quake::Entity.new(
      "classname" => "misc_fire",
      "origin" => "0 0 0"
    )
    blocker.instance_variable_set(:@solid, 2)
    blocker.instance_variable_set(:@takedamage, 0)
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :grenade,
      position: Vec3::ORIGIN,
      velocity: Vec3::ORIGIN,
      damage: 120,
      damage_variance: nil,
      radius_damage: 120,
      explode_at: 2.5,
      model: "progs/grenade.mdl",
      movetype: 10,
      solid: 2,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3.new(300.0, 300.0, 300.0),
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@entities, [blocker])
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.send(:update_projectiles, 0.0)

    bounced = engine.instance_variable_get(:@projectiles).first
    assert_equal [:grenade_bounce], sound_events.grenade_events
    assert_equal Vec3::ORIGIN, bounced.velocity
    assert_equal Vec3::ORIGIN, bounced.avelocity
  end

  def test_grenade_bounce_zeros_tiny_components_like_quake_clipvelocity
    engine = build_engine

    velocity = engine.send(:bounce_velocity, Vec3.new(100.0, 0.05, 0.0), Vec3.new(1.0, 0.0, 0.0))

    assert_equal Vec3.new(-50.0, 0.0, 0.0), velocity
  end

  def test_grenade_world_bounce_plays_quake_bounce_sound
    engine = build_engine(level: blocked_level)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal [:grenade_bounce], sound_events.grenade_events
    refute_empty engine.instance_variable_get(:@projectiles)
  end

  def test_grenade_world_bounce_does_not_use_quake_sky_removal
    engine = build_engine(level: sky_blocked_level)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:fire_grenade, grenade_event)
    engine.send(:update_projectiles, 0.1)

    assert_equal [:grenade_bounce], sound_events.grenade_events
    refute_empty engine.instance_variable_get(:@projectiles)
  end

  private

  def build_engine(level: open_level)
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@level, level)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Vec3::ORIGIN, yaw: 0.0))
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@particles, nil)
    engine.instance_variable_set(:@sound_events, nil)
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.game_time = 0.0
    engine
  end

  def assert_vec3_in_delta(expected, actual, delta = 0.000001)
    assert_in_delta expected.x, actual.x, delta
    assert_in_delta expected.y, actual.y, delta
    assert_in_delta expected.z, actual.z, delta
  end

  def trail_projectile(kind:, model:)
    Quake::Game::Engine::Projectile.new(
      kind: kind,
      position: Vec3::ORIGIN,
      velocity: Vec3.new(1000.0, 0.0, 0.0),
      damage: nil,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 5.0,
      model: model,
      movetype: 9,
      solid: 2,
      effects: 0,
      angles: Vec3::ORIGIN,
      avelocity: Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
  end

  def with_rand_sequence(engine, *values)
    sequence = values.dup
    engine.define_singleton_method(:rand) { sequence.shift || 0.0 }
    yield
  ensure
    engine.singleton_class.remove_method(:rand)
  end

  class FakeSoundEvents
    attr_reader :player_events, :grenade_events, :weapon_sounds

    def initialize
      @player_events = []
      @grenade_events = []
      @weapon_sounds = []
    end

    def on_player(event)
      @player_events << event
    end

    def on_weapon_fire(event)
      @weapon_sounds << event.sound
    end

    def on_grenade_bounce
      @grenade_events << :grenade_bounce
    end
  end

  class FakeParticles
    attr_reader :explosions, :color_mapped_explosions, :blob_explosions,
                :bloods, :gunshots, :lightning_bloods, :rocket_trails,
                :run_particle_effects

    def initialize
      @explosions = []
      @color_mapped_explosions = []
      @blob_explosions = []
      @bloods = []
      @gunshots = []
      @lightning_bloods = []
      @rocket_trails = []
      @run_particle_effects = []
    end

    def explosion(position)
      @explosions << position
    end

    def color_mapped_explosion(position, color_start:, color_length:)
      @color_mapped_explosions << { position: position, color_start: color_start, color_length: color_length }
    end

    def blob_explosion(position)
      @blob_explosions << position
    end

    def blood(position, count:)
      @bloods << { position: position, count: count }
    end

    def lightning_blood(position)
      @lightning_bloods << position
    end

    def gunshot(position, count:)
      @gunshots << { position: position, count: count }
    end

    def run_particle_effect(position, color:, count:, dir: nil)
      @run_particle_effects << { position: position, color: color, count: count, dir: dir }.compact
    end

    def rocket_trail(start_pos, end_pos, type:)
      @rocket_trails << { start: start_pos, end: end_pos, type: type }
    end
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

  class FakeViewmodel
    attr_reader :attack_frames

    def initialize
      @attack_frames = []
    end

    def play_attack(frames)
      @attack_frames << frames.to_a
    end
  end

  class FakeBrushGame
    attr_reader :damage_calls

    def initialize
      @damage_calls = []
    end

    def damage_brush_entity(ent, amount, activator: nil)
      @damage_calls << { entity: ent, amount: amount, activator: activator }
      true
    end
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
      damage_variance: nil,
      radius_damage: nil,
      kick: :small,
      animation_frames: 1..6,
      kind: :bullets
    )
  end

  class NoisemakerSoundEvents
    attr_reader :noisemakers

    def initialize
      @noisemakers = []
    end

    def on_misc_noisemaker(entity)
      @noisemakers << entity
    end
  end

  def axe_event
    Quake::Game::PlayerState::FireResult.new(
      weapon: :axe,
      sound: "weapons/ax1.wav",
      pellets: nil,
      range: 64.0,
      spread_x: nil,
      spread_y: nil,
      damage: 20,
      damage_variance: nil,
      radius_damage: nil,
      kick: nil,
      animation_frames: 1..4,
      kind: :axe
    )
  end

  def spike_event(weapon)
    damage = weapon == :super_nailgun ? 18 : 9
    Quake::Game::PlayerState::FireResult.new(
      weapon: weapon,
      sound: weapon == :super_nailgun ? "weapons/spike2.wav" : "weapons/rocket1i.wav",
      pellets: nil,
      range: 1000.0,
      spread_x: nil,
      spread_y: nil,
      damage: damage,
      damage_variance: nil,
      radius_damage: nil,
      kick: :small,
      animation_frames: 1..8,
      kind: :spike
    )
  end

  def rocket_event
    Quake::Game::PlayerState::FireResult.new(
      weapon: :rocket_launcher,
      sound: "weapons/sgun1.wav",
      pellets: nil,
      range: 1000.0,
      spread_x: nil,
      spread_y: nil,
      damage: 100,
      damage_variance: 20,
      radius_damage: 120,
      kick: :small,
      animation_frames: 1..6,
      kind: :rocket
    )
  end

  def lightning_event
    Quake::Game::PlayerState::FireResult.new(
      weapon: :lightning_gun,
      sound: "weapons/lhit.wav",
      pellets: nil,
      range: 600.0,
      spread_x: nil,
      spread_y: nil,
      damage: 30,
      damage_variance: nil,
      radius_damage: nil,
      kick: :small,
      animation_frames: 1..4,
      kind: :lightning
    )
  end

  def grenade_event
    Quake::Game::PlayerState::FireResult.new(
      weapon: :grenade_launcher,
      sound: "weapons/grenade.wav",
      pellets: nil,
      range: nil,
      spread_x: nil,
      spread_y: nil,
      damage: 120,
      damage_variance: nil,
      radius_damage: 120,
      kick: :small,
      animation_frames: 1..6,
      kind: :grenade
    )
  end

  def open_level
    plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 10_000.0, type: 0)
    clipnode = Quake::Bsp::ClipNode.new(plane_index: 0, children: [-1, -1])
    # Render-node mirror for point (hull 0) traces: empty leaf on both sides
    node = node_with_children([~0, ~0])
    empty_leaf = leaf_with_contents(Quake::Physics::CONTENTS_EMPTY)
    level_with(planes: [plane], clipnodes: [clipnode], nodes: [node], leafs: [empty_leaf])
  end

  def open_level_with_trigger_model
    level = open_level
    level.models << Quake::Bsp::Model.new(
      mins: Vec3.new(80.0, -16.0, 0.0),
      maxs: Vec3.new(96.0, 16.0, 32.0),
      origin: Vec3::ORIGIN,
      head_nodes: [0, 0, 0, 0],
      vis_leafs: 0,
      first_face: 0,
      num_faces: 0
    )
    level
  end

  # Like open_level_with_trigger_model, but the door sub-model is genuinely
  # solid on the far side of x=80, so point traces into it stop at its face.
  def open_level_with_solid_door_model
    world_plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 10_000.0, type: 0)
    door_plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 80.0, type: 0)
    clipnode = Quake::Bsp::ClipNode.new(plane_index: 0, children: [-1, -1])
    world_node = node_with_children([~0, ~0])
    door_node = Quake::Bsp::Node.new(
      plane_index: 1,
      children: [~1, ~0],
      mins: Vec3::ORIGIN,
      maxs: Vec3::ORIGIN,
      first_face: 0,
      num_faces: 0
    )
    empty_leaf = leaf_with_contents(Quake::Physics::CONTENTS_EMPTY)
    solid_leaf = leaf_with_contents(Quake::Physics::CONTENTS_SOLID)
    level = level_with(
      planes: [world_plane, door_plane],
      clipnodes: [clipnode],
      nodes: [world_node, door_node],
      leafs: [empty_leaf, solid_leaf]
    )
    level.models << Quake::Bsp::Model.new(
      mins: Vec3.new(80.0, -16.0, 0.0),
      maxs: Vec3.new(96.0, 16.0, 32.0),
      origin: Vec3::ORIGIN,
      head_nodes: [1, 0, 0, 0],
      vis_leafs: 0,
      first_face: 0,
      num_faces: 0
    )
    level
  end

  def blocked_level
    plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 50.0, type: 0)
    clipnode = Quake::Bsp::ClipNode.new(plane_index: 0, children: [-2, -1])
    # Render-node mirror for point (hull 0) traces: solid front, empty back
    node = node_with_children([~0, ~1])
    solid_leaf = leaf_with_contents(Quake::Physics::CONTENTS_SOLID)
    empty_leaf = leaf_with_contents(Quake::Physics::CONTENTS_EMPTY)
    level_with(planes: [plane], clipnodes: [clipnode], nodes: [node], leafs: [solid_leaf, empty_leaf])
  end

  def sky_blocked_level
    plane = Quake::Bsp::Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 50.0, type: 0)
    clipnode = Quake::Bsp::ClipNode.new(plane_index: 0, children: [-2, -1])
    node = node_with_children([~0, ~1])
    solid_leaf = leaf_with_contents(Quake::Physics::CONTENTS_SOLID)
    sky_leaf = leaf_with_contents(Quake::Physics::CONTENTS_SKY)
    level_with(planes: [plane], clipnodes: [clipnode], nodes: [node], leafs: [solid_leaf, sky_leaf])
  end

  def node_with_children(children)
    Quake::Bsp::Node.new(
      plane_index: 0,
      children: children,
      mins: Vec3::ORIGIN,
      maxs: Vec3::ORIGIN,
      first_face: 0,
      num_faces: 0
    )
  end

  def leaf_with_contents(contents)
    Quake::Bsp::Leaf.new(
      contents: contents,
      vis_offset: -1,
      mins: Vec3::ORIGIN,
      maxs: Vec3::ORIGIN,
      first_marksurface: 0,
      num_marksurfaces: 0,
      ambient_levels: [0, 0, 0, 0]
    )
  end

  def level_with(planes:, clipnodes:, nodes: [], leafs: [])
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
      nodes: nodes,
      leafs: leafs,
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

  def level_with_models(models)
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
      models: models,
      marksurfaces: [],
      entities: "",
      visibility: "",
      lighting: "",
      textures: []
    )
  end

  def bsp_model(mins: Vec3::ORIGIN, maxs: Vec3::ORIGIN)
    Quake::Bsp::Model.new(
      mins: mins,
      maxs: maxs,
      origin: Vec3::ORIGIN,
      head_nodes: [0, 0, 0, 0],
      vis_leafs: 0,
      first_face: 0,
      num_faces: 0
    )
  end
end
