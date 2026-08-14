# frozen_string_literal: true

require "sdl2"
require_relative "../test_helper"
require_relative "../../lib/quake/wad/reader"
require_relative "../../lib/quake/camera"
require_relative "../../lib/quake/physics/player"
require_relative "../../lib/quake/game/player_state"
require_relative "../../lib/quake/game/item_pickups"
require_relative "../../lib/quake/game/brush_entities"
require_relative "../../lib/quake/sound/events"
require_relative "../../lib/quake/game/engine"

class EngineTest < Minitest::Test
  def test_trigger_changelevel_loads_target_map_and_preserves_player_state
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)
    trigger = Quake::Entity.new(
      "classname" => "trigger_changelevel",
      "map" => "e1m2"
    )

    engine.send(:handle_trigger, trigger)
    engine.tick(0.0)

    assert_equal "maps/e1m1.bsp", engine.dump_state[:map]
    engine.tick(0.09)

    assert_equal "maps/e1m1.bsp", engine.dump_state[:map]
    engine.tick(0.01)

    assert_equal "maps/e1m1.bsp", engine.dump_state[:map]
    assert engine.instance_variable_get(:@intermission_running)
    assert_in_delta 5.1, engine.instance_variable_get(:@intermission_exittime)

    engine.attack_pressed = true
    engine.tick(4.99)

    assert_equal "maps/e1m1.bsp", engine.dump_state[:map]
    engine.tick(0.01)

    assert_equal "maps/e1m2.bsp", engine.dump_state[:map]
    assert_includes engine.player_state.weapons_owned, :rocket_launcher
    assert_equal 5, engine.player_state.ammo[:rockets]
    assert trigger.instance_variable_get(:@touch_disabled)
  ensure
    engine&.shutdown
  end

  def test_pending_changelevel_applies_quake_setchangeparms
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 140
    player_state.ammo[:shells] = 0
    player_state.add_key(:silver)
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@pending_changelevel, "maps/e1m2.bsp")
    engine.instance_variable_set(:@pending_changelevel_time, 1.0)
    engine.instance_variable_set(:@current_map, "maps/e1m1.bsp")
    engine.instance_variable_set(:@entities, [Quake::Entity.new("classname" => "info_player_start")])
    loaded_map = nil

    engine.stub(:load_map, proc { |map| loaded_map = map }) do
      engine.send(:run_pending_changelevel)
      engine.attack_pressed = true
      engine.game_time = 6.0
      engine.send(:intermission_think)
    end

    assert_equal "maps/e1m2.bsp", loaded_map
    assert_equal 100, player_state.health
    assert_equal 25, player_state.ammo[:shells]
    refute player_state.has_key?(:silver)
    assert_empty player_state.powerup_finished
  end

  def test_execute_changelevel_sets_quake_intermission_state_and_freezes_players
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    other_player = Quake::Entity.new("classname" => "player")
    intermission = Quake::Entity.new(
      "classname" => "info_intermission",
      "origin" => "10 20 30",
      "mangle" => "1 2 3"
    )
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [other_player, intermission])
    engine.game_time = 12.0

    engine.send(:execute_changelevel)

    assert engine.instance_variable_get(:@intermission_running)
    assert_in_delta 17.0, engine.instance_variable_get(:@intermission_exittime)
    assert_same intermission, engine.instance_variable_get(:@intermission_spot)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 30.0), engine.instance_variable_get(:@intermission_origin)
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), engine.instance_variable_get(:@intermission_angles)
    assert_equal 0, player.instance_variable_get(:@takedamage)
    assert_equal Quake::Game::Engine::SOLID_NOT, player.instance_variable_get(:@solid)
    assert_equal Quake::Game::Engine::MOVETYPE_NONE, player.instance_variable_get(:@movetype)
    assert_equal 0, other_player.instance_variable_get(:@takedamage)
    assert_equal Quake::Game::Engine::SOLID_NOT, other_player.instance_variable_get(:@solid)
    assert_equal Quake::Game::Engine::MOVETYPE_NONE, other_player.instance_variable_get(:@movetype)
    assert_equal 0, other_player.model_index
  end

  def test_load_map_resets_quake_putclientinserver_runtime_fields
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.player_state.flags |= Quake::Game::PlayerState::FL_GODMODE
    engine.player_state.add_powerup(:quad, game_time: 0.0)
    engine.player_state.update_powerups(1.0)

    engine.load_map("maps/e1m1.bsp")

    assert_equal Quake::Game::PlayerState::FL_CLIENT, engine.player_state.flags
    assert_empty engine.player_state.powerup_finished
    assert_equal 0, engine.player_state.effects
    assert_equal "progs/player.mdl", engine.player.instance_variable_get(:@model)
    assert_equal 12, engine.player.instance_variable_get(:@frame)
    assert_equal 1, engine.player.instance_variable_get(:@walkframe)
    assert_equal 0, engine.player.instance_variable_get(:@weaponframe)
    assert_equal 3, engine.player.instance_variable_get(:@solid)
    assert_equal 3, engine.player.instance_variable_get(:@movetype)
    assert_equal 2, engine.player.instance_variable_get(:@takedamage)
    assert_equal 0, engine.player.instance_variable_get(:@effects)
    assert_equal 0.0, engine.player.instance_variable_get(:@pausetime)
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), engine.player.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), engine.player.instance_variable_get(:@maxs)
  ensure
    engine&.shutdown
  end

  def test_load_map_resets_quake_attack_finished_to_spawn_time
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.game_time = 12.5
    engine.instance_variable_set(:@attack_finished, 99.0)

    engine.load_map("maps/e1m1.bsp")

    assert_equal 12.5, engine.dump_state.dig(:stats, :attack_finished)
  ensure
    engine&.shutdown
  end

  def test_load_map_clears_quake_inwater_runtime_flag
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.instance_variable_set(:@player_in_water, true)

    engine.load_map("maps/e1m1.bsp")

    assert_equal false, engine.instance_variable_get(:@player_in_water)
  ensure
    engine&.shutdown
  end

  def test_start_map_with_serverflags_resets_quake_new_episode_parms
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_sigil(2)
    player_state.health = 45
    player_state.armor = 75
    player_state.armor_type = 2
    player_state.flags |= Quake::Game::PlayerState::FL_GODMODE
    player_state.ammo[:shells] = 80
    player_state.ammo[:rockets] = 12
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/start.bsp")

    engine.send(:apply_start_map_parms)

    assert_equal 100, player_state.health
    assert_equal 0, player_state.armor
    assert_equal Quake::Game::PlayerState::FL_CLIENT, player_state.flags
    assert_equal({ shells: 25, nails: 0, rockets: 0, cells: 0 }, player_state.ammo)
    assert_equal Set.new(%i[axe shotgun]), player_state.weapons_owned
    assert_equal :shotgun, player_state.current_weapon
    assert_empty player_state.powerup_finished
    assert_equal 2, player_state.serverflags
  end

  def test_start_map_without_serverflags_keeps_quake_initial_parms
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/start.bsp")

    engine.send(:apply_start_map_parms)

    assert_includes player_state.weapons_owned, :nailgun
    assert_equal 30, player_state.ammo[:nails]
  end

  def test_registered_start_next_level_matches_quake_episode_serverflags
    cases = [
      [0, "maps/e1m1.bsp", 1],
      [1, "maps/e2m1.bsp", 3],
      [3, "maps/e3m1.bsp", 7],
      [7, "maps/e4m1.bsp", 0]
    ]

    cases.each do |serverflags, expected_map, expected_serverflags|
      engine = Quake::Game::Engine.allocate
      player_state = Quake::Game::PlayerState.new
      player_state.add_sigil(serverflags)
      engine.instance_variable_set(:@player_state, player_state)
      engine.instance_variable_set(:@current_map, "maps/start.bsp")
      engine.instance_variable_set(:@registered, true)
      engine.game_time = 12.0

      engine.send(:next_level)

      assert_equal expected_map, engine.instance_variable_get(:@pending_changelevel)
      assert_in_delta 12.1, engine.instance_variable_get(:@pending_changelevel_time)
      assert_equal expected_serverflags, player_state.serverflags
    end
  end

  def test_registered_start_next_level_serverflags_are_quake_globals
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/start.bsp")
    engine.instance_variable_set(:@registered, true)
    engine.game_time = 2.0

    engine.send(:next_level)

    assert_equal "maps/e1m1.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_equal 1, player_state.serverflags
  end

  def test_unregistered_start_next_level_goes_to_quake_shareware_first_map
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_sigil(7)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/start.bsp")
    engine.instance_variable_set(:@registered, false)
    engine.game_time = 3.0

    engine.send(:next_level)

    assert_equal "maps/e1m1.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 3.1, engine.instance_variable_get(:@pending_changelevel_time)
    assert_equal 7, player_state.serverflags
  end

  def test_samelevel_one_next_level_reloads_current_quake_map
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m5")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e1m3.bsp")
    engine.instance_variable_set(:@entities, [trigger])
    engine.samelevel = 1
    engine.game_time = 4.0

    engine.send(:next_level)

    assert_equal "maps/e1m3.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 4.1, engine.instance_variable_get(:@pending_changelevel_time)
    assert_nil trigger.instance_variable_get(:@think)
  end

  def test_non_start_next_level_uses_first_quake_changelevel_trigger
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    first_trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m5")
    later_trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m4")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e1m3.bsp")
    engine.instance_variable_set(:@entities, [first_trigger, later_trigger])
    engine.game_time = 4.0

    engine.send(:next_level)

    assert_equal "maps/e1m5.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 4.1, engine.instance_variable_get(:@pending_changelevel_time)
    assert_equal :execute_changelevel, first_trigger.instance_variable_get(:@think)
    assert_nil later_trigger.instance_variable_get(:@think)
  end

  def test_non_start_next_level_without_trigger_reloads_current_quake_map
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e2m6.bsp")
    engine.instance_variable_set(:@entities, [Quake::Entity.new("classname" => "info_player_start")])
    engine.game_time = 9.0

    engine.send(:next_level)

    assert_equal "maps/e2m6.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 9.1, engine.instance_variable_get(:@pending_changelevel_time)
  end

  def test_changelevel_destination_stays_on_current_quake_map_when_samelevel_is_one
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@current_map, "maps/e1m3.bsp")
    engine.instance_variable_set(:@entities, [
                                   Quake::Entity.new("classname" => "worldspawn", "e1m3" => "e2m1")
                                 ])
    engine.samelevel = 1

    assert_equal "maps/e1m3.bsp", engine.send(:changelevel_destination_map, "maps/e1m5.bsp")
  end

  def test_changelevel_destination_uses_quake_world_map_override
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@current_map, "maps/e1m3.bsp")
    engine.instance_variable_set(:@entities, [
                                   Quake::Entity.new("classname" => "worldspawn", "e1m3" => "e2m1")
                                 ])

    assert_equal "maps/e2m1.bsp", engine.send(:changelevel_destination_map, "maps/e1m5.bsp")
  end

  def test_changelevel_destination_falls_back_to_queued_nextmap_without_world_override
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@current_map, "maps/e1m3.bsp")
    engine.instance_variable_set(:@entities, [
                                   Quake::Entity.new("classname" => "worldspawn", "e1m3" => "")
                                 ])

    assert_equal "maps/e1m5.bsp", engine.send(:changelevel_destination_map, "maps/e1m5.bsp")
  end

  def test_quake_check_rules_timelimit_queues_next_level_at_limit
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m6")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e1m5.bsp")
    engine.instance_variable_set(:@entities, [trigger])
    engine.game_time = 120.0
    engine.timelimit = 120.0

    engine.send(:check_rules)

    assert_equal "maps/e1m6.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 120.1, engine.instance_variable_get(:@pending_changelevel_time)
  end

  def test_quake_check_rules_timelimit_zero_does_not_exit
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m6")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e1m5.bsp")
    engine.instance_variable_set(:@entities, [trigger])
    engine.game_time = 120.0
    engine.timelimit = 0

    engine.send(:check_rules)

    assert_nil engine.instance_variable_get(:@pending_changelevel)
  end

  def test_quake_check_rules_fraglimit_queues_next_level_at_limit
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.frags = 10
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m6")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e1m5.bsp")
    engine.instance_variable_set(:@entities, [trigger])
    engine.game_time = 30.0
    engine.fraglimit = 10

    engine.send(:check_rules)

    assert_equal "maps/e1m6.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 30.1, engine.instance_variable_get(:@pending_changelevel_time)
  end

  def test_quake_check_rules_fraglimit_waits_below_limit
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.frags = 9
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m6")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@current_map, "maps/e1m5.bsp")
    engine.instance_variable_set(:@entities, [trigger])
    engine.game_time = 30.0
    engine.fraglimit = 10

    engine.send(:check_rules)

    assert_nil engine.instance_variable_get(:@pending_changelevel)
  end

  def test_trigger_changelevel_requires_map_key
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new("classname" => "trigger_changelevel")

    error = assert_raises(RuntimeError) { engine.send(:handle_trigger, trigger) }
    assert_equal "chagnelevel trigger doesn't have map", error.message
  ensure
    engine&.shutdown
  end

  def test_item_pickup_fires_targets_like_quake_sub_usetargets
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "target" => "counter"
    )
    counter = Quake::Entity.new(
      "classname" => "trigger_counter",
      "targetname" => "counter"
    )
    entities = [item, counter]
    brush_game = Quake::Game::BrushEntities.new(entities, nil, Quake::EntityParser.build_target_map(entities))
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:process_item_pickup_targets, { entity: item })

    assert_equal 1, counter.count
  end

  def test_backpack_pickup_does_not_fire_targets_like_quake
    engine = Quake::Game::Engine.allocate
    backpack = Quake::Entity.new(
      "classname" => "item_backpack",
      "target" => "relay"
    )
    target = Quake::Entity.new(
      "classname" => "info_notnull",
      "targetname" => "relay"
    )
    entities = [backpack, target]
    brush_game = Quake::Game::BrushEntities.new(entities, nil, Quake::EntityParser.build_target_map(entities))
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:process_item_pickup_targets, { entity: backpack, type: :backpack })

    refute target.instance_variable_get(:@triggered)
  end

  def test_leave_weapon_pickup_does_not_fire_targets_like_quake
    engine = Quake::Game::Engine.allocate
    weapon = Quake::Entity.new(
      "classname" => "weapon_nailgun",
      "target" => "relay"
    )
    target = Quake::Entity.new(
      "classname" => "info_notnull",
      "targetname" => "relay"
    )
    entities = [weapon, target]
    brush_game = Quake::Game::BrushEntities.new(entities, nil, Quake::EntityParser.build_target_map(entities))
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:process_item_pickup_targets, { entity: weapon, type: :weapon, use_targets: false })

    refute target.instance_variable_get(:@triggered)
  end

  def test_item_pickup_feedback_emits_quake_bonus_flash
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_armor1",
      "origin" => "1 2 3"
    )
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)

    engine.send(:process_item_pickup_feedback, { entity: item, type: :armor, sound: "items/armor1.wav" })

    assert_equal [:bonus_flash], sound_events.player_events
    assert_equal ["items/armor1.wav"], sound_events.pickup_sounds
    assert_equal 50.0, engine.instance_variable_get(:@bonus_cshift_percent)
  end

  def test_item_pickup_feedback_sprints_quake_message_to_notify_lines
    engine = Quake::Game::Engine.allocate
    engine.game_time = 1.0
    item = Quake::Entity.new("classname" => "item_armor1", "origin" => "0 0 0")
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)

    engine.send(:process_item_pickup_feedback,
                { entity: item, type: :armor, sound: "items/armor1.wav", message: "You got armor" })

    assert_equal ["You got armor"], engine.send(:hud_stats)[:notify_lines]
  end

  def test_sprint_notify_lines_expire_after_quake_con_notifytime
    engine = Quake::Game::Engine.allocate
    engine.game_time = 10.0

    engine.sprint("You got the nailgun")

    assert_equal ["You got the nailgun"], engine.send(:hud_stats)[:notify_lines]

    engine.game_time = 12.99
    assert_equal ["You got the nailgun"], engine.send(:hud_stats)[:notify_lines]

    engine.game_time = 13.0
    assert_empty engine.send(:hud_stats)[:notify_lines]
  end

  def test_sprint_keeps_only_last_four_notify_lines_like_quake_console
    engine = Quake::Game::Engine.allocate
    engine.game_time = 0.0

    %w[one two three four five].each { |line| engine.sprint(line) }

    assert_equal %w[two three four five], engine.send(:hud_stats)[:notify_lines]
  end

  def test_sprint_splits_multiline_messages_into_notify_lines
    engine = Quake::Game::Engine.allocate
    engine.game_time = 0.0

    engine.sprint("You receive 25 health\n")

    assert_equal ["You receive 25 health"], engine.send(:hud_stats)[:notify_lines]
  end

  def test_centerprint_latches_from_player_state_and_expires_after_scr_centertime
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.game_time = 5.0
    player_state.centerprint = "You got the rune!"

    engine.send(:update_screen_messages)

    assert_nil player_state.centerprint
    assert_equal "You got the rune!", engine.send(:hud_stats)[:centerprint]

    engine.game_time = 6.99
    assert_equal "You got the rune!", engine.send(:hud_stats)[:centerprint]

    engine.game_time = 7.0
    assert_nil engine.send(:hud_stats)[:centerprint]
  end

  def test_resetting_centerprint_refreshes_quake_scr_centertime
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.game_time = 5.0
    player_state.centerprint = "Find the switch"
    engine.send(:update_screen_messages)

    engine.game_time = 6.5
    player_state.centerprint = "Find the switch"
    engine.send(:update_screen_messages)

    engine.game_time = 8.4
    assert_equal "Find the switch", engine.send(:hud_stats)[:centerprint]
  end

  def test_powerup_expiring_warning_sprints_quake_wearing_off_message
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 27.5

    engine.send(:check_powerup_warnings)

    assert_includes engine.send(:hud_stats)[:notify_lines], "Quad Damage is wearing off"
  end

  def test_deathmatch_four_powerup_warning_uses_quake_octapower_message
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.deathmatch = 4
    engine.game_time = 27.5

    engine.send(:check_powerup_warnings)

    assert_includes engine.send(:hud_stats)[:notify_lines], "OctaPower is wearing off"
  end

  def test_quake_bonus_flash_cshift_decays_at_view_palette_rate
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@bonus_cshift_percent, 50.0)

    engine.send(:update_view_cshifts, 0.2)

    assert_equal 30.0, engine.instance_variable_get(:@bonus_cshift_percent)

    engine.send(:update_view_cshifts, 1.0)

    assert_equal 0.0, engine.instance_variable_get(:@bonus_cshift_percent)
  end

  def test_quake_damage_flash_cshift_decays_at_view_palette_rate
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(
      :@damage_cshift,
      Quake::Renderer::GLViewBlend::CShift.new(color: [255, 0, 0], percent: 90.0)
    )

    engine.send(:update_view_cshifts, 0.2)

    shift = engine.instance_variable_get(:@damage_cshift)
    assert_equal [255, 0, 0], shift.color
    assert_equal 60.0, shift.percent

    engine.send(:update_view_cshifts, 1.0)

    assert_equal 0.0, engine.instance_variable_get(:@damage_cshift).percent
  end

  def test_item_pickup_feedback_happens_before_quake_sub_usetargets
    log = []
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "origin" => "0 0 0",
      "target" => "relay"
    )
    target = Quake::Entity.new(
      "classname" => "info_notnull",
      "targetname" => "relay"
    )
    entities = [item, target]
    player_state = Quake::Game::PlayerState.new
    player_state.health = 50
    player_state.view_offset = Quake::Math::Vec3::ORIGIN
    engine.game_time = 0.0
    engine.instance_variable_set(:@enable_render, false)
    engine.instance_variable_set(:@entities, entities)
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@keys, {})
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([item]))
    engine.instance_variable_set(:@sound_events, OrderedSoundEvents.new(log))
    engine.instance_variable_set(:@brush_game, OrderedBrushGame.new(log, target))

    engine.tick(0.1)

    assert_equal [:pickup, :bonus_flash, :targets], log
    assert target.instance_variable_get(:@triggered)
  end

  def test_deathmatch_four_pickup_touch_runs_before_quake_checkpowerups_clears_invincibility
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "origin" => "0 0 0",
      "model" => "maps/b_bh25.bsp"
    )
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    player_state.health = 75
    player_state.add_powerup(:pentagram, game_time: 1.0, finish_time: 20.0)
    sound_events = FakeSoundEvents.new

    engine.deathmatch = 4
    engine.timelimit = 0
    engine.fraglimit = 0
    engine.game_time = 20.0
    engine.instance_variable_set(:@enable_render, false)
    engine.instance_variable_set(:@entities, [item])
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@keys, {})
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([item], deathmatch: 4))
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@attack_finished, 100.0)
    engine.instance_variable_set(:@view_idle_scale, 0.0)

    engine.stub(:update_player_control, nil) { engine.tick(0.01) }

    assert_equal 75, player_state.health
    refute engine.item_pickups.picked_up?(item)
    refute player_state.powerup_warning_time.key?(:pentagram)

    engine.stub(:update_player_control, nil) { engine.tick(0.01) }

    assert_equal 100, player_state.health
    assert engine.item_pickups.picked_up?(item)
    assert_includes sound_events.pickup_sounds, "items/health1.wav"
  end

  def test_setup_ambient_sounds_forwards_map_entities_to_sound_events
    engine = Quake::Game::Engine.allocate
    ambient = Quake::Entity.new("classname" => "ambient_drone")
    start = Quake::Entity.new("classname" => "info_player_start")
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@entities, [ambient, start])
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.send(:setup_ambient_sounds)

    assert_equal [ambient, start], sound_events.ambient_entities
  end

  def test_select_spawn_point_prefers_quake_testplayerstart
    engine = Quake::Game::Engine.allocate
    test_start = Quake::Entity.new("classname" => "testplayerstart", "origin" => "10 0 0")
    deathmatch = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "20 0 0")
    start = Quake::Entity.new("classname" => "info_player_start", "origin" => "30 0 0")
    engine.instance_variable_set(:@entities, [start, deathmatch, test_start])

    assert_same test_start, engine.send(:select_spawn_point)
  end

  def test_select_spawn_point_ignores_deathmatch_spots_in_single_player
    engine = Quake::Game::Engine.allocate
    start = Quake::Entity.new("classname" => "info_player_start", "origin" => "10 0 0")
    dm = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "20 0 0")
    engine.instance_variable_set(:@deathmatch, 0)
    engine.instance_variable_set(:@entities, [dm, start])

    assert_same start, engine.send(:select_spawn_point)
  end

  def test_select_spawn_point_uses_quake_deathmatch_spots_in_deathmatch_mode
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@deathmatch, 1)
    start = Quake::Entity.new("classname" => "info_player_start", "origin" => "10 0 0")
    first = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "20 0 0")
    second = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "30 0 0")
    engine.instance_variable_set(:@entities, [start, first, second])

    engine.stub(:rand, 0.0) do
      assert_same second, engine.send(:select_spawn_point)
    end
  end

  def test_select_spawn_point_skips_occupied_quake_deathmatch_spots
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@deathmatch, 1)
    occupied = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "20 0 0")
    open = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "200 0 0")
    player = Quake::Entity.new("classname" => "player", "origin" => "50 0 0")
    engine.instance_variable_set(:@entities, [occupied, open, player])

    engine.stub(:rand, 0.0) do
      assert_same open, engine.send(:select_spawn_point)
    end
  end

  def test_select_spawn_point_falls_back_to_random_quake_deathmatch_spot_when_all_occupied
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@deathmatch, 1)
    first = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "20 0 0")
    second = Quake::Entity.new("classname" => "info_player_deathmatch", "origin" => "200 0 0")
    first_player = Quake::Entity.new("classname" => "player", "origin" => "50 0 0")
    second_player = Quake::Entity.new("classname" => "player", "origin" => "230 0 0")
    engine.instance_variable_set(:@entities, [first, second, first_player, second_player])

    engine.stub(:rand, 1.0) do
      assert_same second, engine.send(:select_spawn_point)
    end
  end

  def test_player_spawn_origin_uses_quake_one_unit_vertical_offset
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(10.0, 20.0, 30.0))

    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 31.0), engine.send(:player_spawn_origin)
  end

  def test_worldspawn_gravity_matches_quake_e1m8_rule
    engine = Quake::Game::Engine.allocate

    engine.send(:configure_world_gravity, "maps/e1m8.bsp")
    assert_equal 100.0, engine.send(:current_gravity)

    engine.send(:configure_world_gravity, "maps/e1m7.bsp")
    assert_equal 800.0, engine.send(:current_gravity)
  end

  def test_worldspawn_initializes_quake_body_queue
    engine = Quake::Game::Engine.allocate
    world = Quake::Entity.new("classname" => "worldspawn")
    engine.instance_variable_set(:@entities, [world])

    engine.send(:initialize_body_queue)

    bodies = engine.entities.select { |ent| ent.classname == "bodyque" }
    assert_equal 4, bodies.length
    assert_equal bodies.rotate, bodies.map { |body| body.instance_variable_get(:@owner) }
    assert_equal 0, engine.instance_variable_get(:@body_queue_index)

    engine.send(:initialize_body_queue)

    assert_equal 4, engine.entities.count { |ent| ent.classname == "bodyque" }
  end

  def test_toss_projectiles_use_quake_world_gravity
    engine = Quake::Game::Engine.allocate
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :grenade,
      position: Quake::Math::Vec3::ORIGIN,
      velocity: Quake::Math::Vec3.new(0.0, 0.0, 50.0),
      damage: 120,
      damage_variance: nil,
      radius_damage: 120,
      explode_at: 10.0,
      model: "progs/grenade.mdl",
      movetype: 10,
      solid: 2,
      effects: 0,
      angles: Quake::Math::Vec3::ORIGIN,
      avelocity: Quake::Math::Vec3::ORIGIN,
      voided: true,
      owner: nil
    )
    engine.instance_variable_set(:@game_time, 0.0)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@projectiles, [projectile])
    engine.send(:configure_world_gravity, "maps/e1m8.bsp")

    engine.send(:update_projectiles, 0.1)

    updated = engine.instance_variable_get(:@projectiles).fetch(0)
    assert_equal 40.0, updated.velocity.z
    assert_equal 4.0, updated.position.z
  end

  def test_setup_misc_entities_applies_quake_teleport_destination_spawn_state
    engine = Quake::Game::Engine.allocate
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "teleporter",
      "origin" => "100 200 300",
      "angles" => "0 90 0",
      "model" => "progs/old.mdl"
    )
    engine.instance_variable_set(:@entities, [dest])

    engine.send(:setup_misc_entities)
    engine.send(:setup_misc_entities)

    assert_equal [100.0, 200.0, 327.0], [dest.position.x, dest.position.y, dest.position.z]
    assert_equal Quake::Math::Vec3.new(0.0, 90.0, 0.0), dest.instance_variable_get(:@mangle)
    assert_equal Quake::Math::Vec3::ORIGIN, dest.angles
    assert_equal "", dest["model"]
  end

  def test_setup_misc_entities_requires_quake_teleport_destination_targetname
    engine = Quake::Game::Engine.allocate
    dest = Quake::Entity.new("classname" => "info_teleport_destination")
    engine.instance_variable_set(:@entities, [dest])

    assert_raises(RuntimeError) { engine.send(:setup_misc_entities) }
  end

  def test_setup_misc_entities_applies_quake_intermission_mangle_to_angles
    engine = Quake::Game::Engine.allocate
    intermission = Quake::Entity.new(
      "classname" => "info_intermission",
      "angles" => "0 90 0",
      "mangle" => "10 20 30"
    )
    engine.instance_variable_set(:@entities, [intermission])

    engine.send(:setup_misc_entities)

    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 30.0), intermission.angles
  end

  def test_setup_misc_entities_defaults_quake_intermission_angles_to_zero_mangle
    engine = Quake::Game::Engine.allocate
    intermission = Quake::Entity.new("classname" => "info_intermission", "angles" => "0 90 0")
    engine.instance_variable_set(:@entities, [intermission])

    engine.send(:setup_misc_entities)

    assert_equal Quake::Math::Vec3::ORIGIN, intermission.angles
  end

  def test_find_intermission_spot_prefers_first_quake_intermission_at_low_random_cycle
    engine = Quake::Game::Engine.allocate
    first = Quake::Entity.new("classname" => "info_intermission", "targetname" => "first")
    second = Quake::Entity.new("classname" => "info_intermission", "targetname" => "second")
    start = Quake::Entity.new("classname" => "info_player_start")
    engine.instance_variable_set(:@entities, [start, first, second])
    engine.define_singleton_method(:rand) { 0.0 }

    assert_same first, engine.send(:find_intermission_spot)
  end

  def test_find_intermission_spot_advances_and_wraps_like_quake_random_cycle
    engine = Quake::Game::Engine.allocate
    first = Quake::Entity.new("classname" => "info_intermission", "targetname" => "first")
    second = Quake::Entity.new("classname" => "info_intermission", "targetname" => "second")
    engine.instance_variable_set(:@entities, [first, second])
    engine.define_singleton_method(:rand) { 0.9 }

    assert_same second, engine.send(:find_intermission_spot)
  end

  def test_find_intermission_spot_falls_back_to_quake_player_start
    engine = Quake::Game::Engine.allocate
    start = Quake::Entity.new("classname" => "info_player_start")
    engine.instance_variable_set(:@entities, [start])

    assert_same start, engine.send(:find_intermission_spot)
  end

  def test_find_intermission_spot_requires_quake_intermission_or_player_start
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@entities, [])

    error = assert_raises(RuntimeError) { engine.send(:find_intermission_spot) }
    assert_equal "FindIntermission: no spot", error.message
  end

  def test_setup_misc_entities_applies_quake_path_corner_movetarget_state
    engine = Quake::Game::Engine.allocate
    corner = Quake::Entity.new("classname" => "path_corner", "targetname" => "corner1")
    engine.instance_variable_set(:@entities, [corner])

    engine.send(:setup_misc_entities)

    assert_equal 1, corner.instance_variable_get(:@solid)
    assert_equal :t_movetarget, corner.instance_variable_get(:@touch)
    assert_equal Quake::Math::Vec3.new(-8.0, -8.0, -8.0), corner.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(8.0, 8.0, 8.0), corner.instance_variable_get(:@maxs)
  end

  def test_setup_misc_entities_removes_quake_event_lightning_stub
    engine = Quake::Game::Engine.allocate
    event = Quake::Entity.new("classname" => "event_lightning")
    engine.instance_variable_set(:@entities, [event])

    engine.send(:setup_misc_entities)

    assert event.removed?
  end

  def test_setup_misc_entities_removes_quakeworld_monster_spawn_stubs
    engine = Quake::Game::Engine.allocate
    army = Quake::Entity.new("classname" => "monster_army")
    shambler = Quake::Entity.new("classname" => "monster_shambler")
    notnull = Quake::Entity.new("classname" => "info_notnull")
    engine.instance_variable_set(:@entities, [army, shambler, notnull])

    engine.send(:setup_misc_entities)

    assert army.removed?
    assert shambler.removed?
    refute notnull.removed?
  end

  def test_setup_misc_entities_requires_quake_path_corner_targetname
    engine = Quake::Game::Engine.allocate
    corner = Quake::Entity.new("classname" => "path_corner")
    engine.instance_variable_set(:@entities, [corner])

    error = assert_raises(RuntimeError) { engine.send(:setup_misc_entities) }
    assert_equal "monster_movetarget: no targetname", error.message
  end

  def test_setup_misc_entities_applies_quake_base_key_models_and_sound
    engine = Quake::Game::Engine.allocate
    world = Quake::Entity.new("classname" => "worldspawn", "worldtype" => "2")
    silver = Quake::Entity.new("classname" => "item_key1")
    gold = Quake::Entity.new("classname" => "item_key2")
    engine.instance_variable_set(:@entities, [world, silver, gold])

    engine.send(:setup_misc_entities)

    assert_equal "progs/b_s_key.mdl", silver["model"]
    assert_equal "progs/b_g_key.mdl", gold["model"]
    assert_equal :key_touch, silver.instance_variable_get(:@touch)
    assert_equal :key_touch, gold.instance_variable_get(:@touch)
    assert_equal "misc/basekey.wav", silver.instance_variable_get(:@noise)
    assert_equal "misc/basekey.wav", gold.instance_variable_get(:@noise)
    assert_equal "silver keycard", silver.instance_variable_get(:@netname)
    assert_equal "gold keycard", gold.instance_variable_get(:@netname)
    assert_equal 131_072, silver.instance_variable_get(:@items)
    assert_equal 262_144, gold.instance_variable_get(:@items)
  end

  def test_setup_misc_entities_applies_quake_metal_key_models_and_sound
    engine = Quake::Game::Engine.allocate
    world = Quake::Entity.new("classname" => "worldspawn", "worldtype" => "1")
    silver = Quake::Entity.new("classname" => "item_key1")
    gold = Quake::Entity.new("classname" => "item_key2")
    engine.instance_variable_set(:@entities, [world, silver, gold])

    engine.send(:setup_misc_entities)

    assert_equal "progs/m_s_key.mdl", silver["model"]
    assert_equal "progs/m_g_key.mdl", gold["model"]
    assert_equal "misc/runekey.wav", silver.instance_variable_get(:@noise)
    assert_equal "misc/runekey.wav", gold.instance_variable_get(:@noise)
    assert_equal "silver runekey", silver.instance_variable_get(:@netname)
    assert_equal "gold runekey", gold.instance_variable_get(:@netname)
    assert_equal 131_072, silver.instance_variable_get(:@items)
    assert_equal 262_144, gold.instance_variable_get(:@items)
  end

  def test_setup_misc_entities_applies_quake_medieval_key_models_and_sound
    engine = Quake::Game::Engine.allocate
    world = Quake::Entity.new("classname" => "worldspawn", "worldtype" => "0")
    silver = Quake::Entity.new("classname" => "item_key1")
    gold = Quake::Entity.new("classname" => "item_key2")
    engine.instance_variable_set(:@entities, [world, silver, gold])

    engine.send(:setup_misc_entities)

    assert_equal "progs/w_s_key.mdl", silver["model"]
    assert_equal "progs/w_g_key.mdl", gold["model"]
    assert_equal "misc/medkey.wav", silver.instance_variable_get(:@noise)
    assert_equal "misc/medkey.wav", gold.instance_variable_get(:@noise)
    assert_equal "silver key", silver.instance_variable_get(:@netname)
    assert_equal "gold key", gold.instance_variable_get(:@netname)
    assert_equal 131_072, silver.instance_variable_get(:@items)
    assert_equal 262_144, gold.instance_variable_get(:@items)
  end

  def test_setup_misc_entities_requires_quake_sigil_spawnflags
    engine = Quake::Game::Engine.allocate
    sigil = Quake::Entity.new("classname" => "item_sigil")
    engine.instance_variable_set(:@entities, [sigil])

    error = assert_raises(RuntimeError) { engine.send(:setup_misc_entities) }

    assert_equal "no spawnflags", error.message
  end

  def test_setup_misc_entities_applies_quake_sigil_sound
    engine = Quake::Game::Engine.allocate
    sigil = Quake::Entity.new(
      "classname" => "item_sigil",
      "spawnflags" => "4",
      "model" => "progs/stale.mdl"
    )
    engine.instance_variable_set(:@entities, [sigil])

    engine.send(:setup_misc_entities)

    assert_equal "progs/end3.mdl", sigil["model"]
    assert_equal :sigil_touch, sigil.instance_variable_get(:@touch)
    assert_equal "misc/runekey.wav", sigil.instance_variable_get(:@noise)
  end

  def test_setup_misc_entities_applies_quake_sigil_model_precedence
    engine = Quake::Game::Engine.allocate
    sigils = {
      Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "1") => "progs/end1.mdl",
      Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "2") => "progs/end2.mdl",
      Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "8") => "progs/end4.mdl",
      Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "15") => "progs/end4.mdl"
    }
    engine.instance_variable_set(:@entities, sigils.keys)

    engine.send(:setup_misc_entities)

    sigils.each do |sigil, model|
      assert_equal model, sigil["model"]
      assert_equal :sigil_touch, sigil.instance_variable_get(:@touch)
      assert_equal "misc/runekey.wav", sigil.instance_variable_get(:@noise)
    end
  end

  def test_setup_misc_entities_applies_quake_powerup_sounds
    engine = Quake::Game::Engine.allocate
    powerups = {
      "item_artifact_super_damage" => ["progs/quaddama.mdl", "items/damage.wav", "Quad Damage", 4_194_304, 64],
      "item_artifact_invulnerability" => ["progs/invulner.mdl", "items/protect.wav", "Pentagram of Protection", 1_048_576, 128],
      "item_artifact_envirosuit" => ["progs/suit.mdl", "items/suit.wav", "Biosuit", 2_097_152, nil],
      "item_artifact_invisibility" => ["progs/invisibl.mdl", "items/inv1.wav", "Ring of Shadows", 524_288, nil]
    }.map do |classname, fields|
      [Quake::Entity.new("classname" => classname, "model" => "progs/stale.mdl"), fields]
    end
    engine.instance_variable_set(:@entities, powerups.map(&:first))

    engine.send(:setup_misc_entities)

    powerups.each do |ent, (model, sound, netname, items, effects)|
      assert_equal model, ent["model"]
      assert_equal :powerup_touch, ent.instance_variable_get(:@touch)
      assert_equal sound, ent.instance_variable_get(:@noise)
      assert_equal netname, ent.instance_variable_get(:@netname)
      assert_equal items, ent.instance_variable_get(:@items)
      assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), ent.instance_variable_get(:@mins)
      assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), ent.instance_variable_get(:@maxs)
      if effects
        assert_equal effects, ent.instance_variable_get(:@effects)
      else
        assert_nil ent.instance_variable_get(:@effects)
      end
    end
  end

  def test_setup_misc_entities_ors_quake_powerup_effect_bits
    engine = Quake::Game::Engine.allocate
    quad = Quake::Entity.new("classname" => "item_artifact_super_damage", "effects" => "32")
    pentagram = Quake::Entity.new("classname" => "item_artifact_invulnerability")
    pentagram.instance_variable_set(:@effects, 16)
    suit = Quake::Entity.new("classname" => "item_artifact_envirosuit")
    suit.instance_variable_set(:@effects, 32)
    engine.instance_variable_set(:@entities, [quad, pentagram, suit])

    engine.send(:setup_misc_entities)

    assert_equal 96, quad.instance_variable_get(:@effects)
    assert_equal 144, pentagram.instance_variable_get(:@effects)
    assert_equal 32, suit.instance_variable_get(:@effects)
  end

  def test_deathmatch_four_quad_spawns_with_quake_octapower_name
    engine = Quake::Game::Engine.allocate
    engine.deathmatch = 4
    quad = Quake::Entity.new("classname" => "item_artifact_super_damage")
    engine.instance_variable_set(:@entities, [quad])

    engine.send(:setup_misc_entities)

    assert_equal "OctaPower", quad.instance_variable_get(:@netname)
  end

  def test_setup_misc_entities_applies_quake_health_spawn_fields
    engine = Quake::Game::Engine.allocate
    health_items = {
      {} => ["maps/b_bh25.bsp", "items/health1.wav", 25, 1],
      { "spawnflags" => "1" } => ["maps/b_bh10.bsp", "items/r_item1.wav", 15, 0],
      { "spawnflags" => "2" } => ["maps/b_bh100.bsp", "items/r_item2.wav", 100, 2],
      { "spawnflags" => "3" } => ["maps/b_bh10.bsp", "items/r_item1.wav", 15, 0]
    }.map do |properties, fields|
      [Quake::Entity.new({ "classname" => "item_health", "model" => "maps/stale.bsp" }.merge(properties)), fields]
    end
    engine.instance_variable_set(:@entities, health_items.map(&:first))

    engine.send(:setup_misc_entities)

    health_items.each do |ent, (model, sound, healamount, healtype)|
      assert_equal model, ent["model"]
      assert_equal :health_touch, ent.instance_variable_get(:@touch)
      assert_equal sound, ent.instance_variable_get(:@noise)
      assert_equal healamount, ent.instance_variable_get(:@healamount)
      assert_equal healtype, ent.instance_variable_get(:@healtype)
    end
  end

  def test_setup_misc_entities_applies_quake_armor_spawn_fields
    engine = Quake::Game::Engine.allocate
    armors = {
      Quake::Entity.new("classname" => "item_armor1", "model" => "progs/stale.mdl", "skin" => "9") => 0,
      Quake::Entity.new("classname" => "item_armor2", "model" => "progs/stale.mdl", "skin" => "9") => 1,
      Quake::Entity.new("classname" => "item_armorInv", "model" => "progs/stale.mdl", "skin" => "9") => 2
    }
    engine.instance_variable_set(:@entities, armors.keys)

    engine.send(:setup_misc_entities)

    armors.each do |armor, skin|
      assert_equal "progs/armor.mdl", armor["model"]
      assert_equal skin, armor.skin
      assert_equal :armor_touch, armor.instance_variable_get(:@touch)
    end
  end

  def test_setup_misc_entities_applies_quake_ammo_spawn_fields
    engine = Quake::Game::Engine.allocate
    ammo_items = {
      Quake::Entity.new("classname" => "item_shells", "model" => "maps/stale.bsp") => ["maps/b_shell0.bsp", 1, 20, "shells"],
      Quake::Entity.new("classname" => "item_shells", "spawnflags" => "1", "model" => "maps/stale.bsp") => ["maps/b_shell1.bsp", 1, 40, "shells"],
      Quake::Entity.new("classname" => "item_spikes", "model" => "maps/stale.bsp") => ["maps/b_nail0.bsp", 2, 25, "nails"],
      Quake::Entity.new("classname" => "item_spikes", "spawnflags" => "1", "model" => "maps/stale.bsp") => ["maps/b_nail1.bsp", 2, 50, "nails"],
      Quake::Entity.new("classname" => "item_rockets", "model" => "maps/stale.bsp") => ["maps/b_rock0.bsp", 3, 5, "rockets"],
      Quake::Entity.new("classname" => "item_rockets", "spawnflags" => "1", "model" => "maps/stale.bsp") => ["maps/b_rock1.bsp", 3, 10, "rockets"],
      Quake::Entity.new("classname" => "item_cells", "model" => "maps/stale.bsp") => ["maps/b_batt0.bsp", 4, 6, "cells"],
      Quake::Entity.new("classname" => "item_cells", "spawnflags" => "1", "model" => "maps/stale.bsp") => ["maps/b_batt1.bsp", 4, 12, "cells"]
    }
    engine.instance_variable_set(:@entities, ammo_items.keys)

    engine.send(:setup_misc_entities)

    ammo_items.each do |ent, (model, weapon, aflag, netname)|
      assert_equal model, ent["model"]
      assert_equal :ammo_touch, ent.instance_variable_get(:@touch)
      assert_equal weapon, ent.instance_variable_get(:@weapon)
      assert_equal aflag, ent.instance_variable_get(:@aflag)
      assert_equal netname, ent.instance_variable_get(:@netname)
    end
  end

  def test_setup_misc_entities_disables_quake_ammo_boxes_in_deathmatch_four
    engine = Quake::Game::Engine.allocate
    shell = Quake::Entity.new("classname" => "item_shells", "model" => "maps/stale.bsp")
    cells = Quake::Entity.new("classname" => "item_cells", "spawnflags" => "1", "model" => "maps/stale.bsp")
    engine.deathmatch = 4
    engine.instance_variable_set(:@entities, [shell, cells])

    engine.send(:setup_misc_entities)

    [shell, cells].each do |ent|
      assert_equal "", ent["model"]
      assert ent.removed?
      assert_equal 0, ent.instance_variable_get(:@solid)
      assert_nil ent.instance_variable_get(:@touch)
      assert_equal 0.0, ent.think_time
      assert_nil ent.instance_variable_get(:@think)
    end
  end

  def test_setup_misc_entities_applies_quake_legacy_item_weapon_spawn_fields
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new("classname" => "item_weapon", "spawnflags" => "7", "model" => "maps/stale.bsp")
    engine.instance_variable_set(:@entities, [item])

    engine.send(:setup_misc_entities)

    assert_equal "maps/b_rock0.bsp", item["model"]
    assert_equal :ammo_touch, item.instance_variable_get(:@touch)
    assert_equal 3, item.instance_variable_get(:@weapon)
    assert_equal 5, item.instance_variable_get(:@aflag)
    assert_equal "rockets", item.instance_variable_get(:@netname)
  end

  def test_setup_misc_entities_uses_quake_legacy_item_weapon_sequential_precedence
    engine = Quake::Game::Engine.allocate
    shell = Quake::Entity.new("classname" => "item_weapon", "spawnflags" => "1", "model" => "maps/stale.bsp")
    shell_spikes = Quake::Entity.new("classname" => "item_weapon", "spawnflags" => "5", "model" => "maps/stale.bsp")
    shell_rocket_big = Quake::Entity.new("classname" => "item_weapon", "spawnflags" => "11", "model" => "maps/stale.bsp")
    engine.instance_variable_set(:@entities, [shell, shell_spikes, shell_rocket_big])

    engine.send(:setup_misc_entities)

    assert_equal "maps/b_shell0.bsp", shell["model"]
    assert_equal 1, shell.instance_variable_get(:@weapon)
    assert_equal 20, shell.instance_variable_get(:@aflag)
    assert_equal "shells", shell.instance_variable_get(:@netname)

    assert_equal "maps/b_nail0.bsp", shell_spikes["model"]
    assert_equal 2, shell_spikes.instance_variable_get(:@weapon)
    assert_equal 20, shell_spikes.instance_variable_get(:@aflag)
    assert_equal "spikes", shell_spikes.instance_variable_get(:@netname)

    assert_equal "maps/b_rock1.bsp", shell_rocket_big["model"]
    assert_equal 3, shell_rocket_big.instance_variable_get(:@weapon)
    assert_equal 10, shell_rocket_big.instance_variable_get(:@aflag)
    assert_equal "rockets", shell_rocket_big.instance_variable_get(:@netname)
  end

  def test_setup_misc_entities_keeps_unflagged_quake_legacy_item_weapon_touch
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new("classname" => "item_weapon", "model" => "maps/stale.bsp")
    engine.instance_variable_set(:@entities, [item])

    engine.send(:setup_misc_entities)

    assert_equal "maps/stale.bsp", item["model"]
    assert_equal :ammo_touch, item.instance_variable_get(:@touch)
    assert_nil item.instance_variable_get(:@weapon)
    assert_nil item.instance_variable_get(:@aflag)
    assert_nil item.instance_variable_get(:@netname)
  end

  def test_setup_misc_entities_applies_quake_weapon_spawn_fields
    engine = Quake::Game::Engine.allocate
    weapons = {
      Quake::Entity.new("classname" => "weapon_supershotgun", "model" => "progs/stale.mdl") => ["progs/g_shot.mdl", 2, "Double-barrelled Shotgun"],
      Quake::Entity.new("classname" => "weapon_nailgun", "model" => "progs/stale.mdl") => ["progs/g_nail.mdl", 4, "nailgun"],
      Quake::Entity.new("classname" => "weapon_supernailgun", "model" => "progs/stale.mdl") => ["progs/g_nail2.mdl", 8, "Super Nailgun"],
      Quake::Entity.new("classname" => "weapon_grenadelauncher", "model" => "progs/stale.mdl") => ["progs/g_rock.mdl", 3, "Grenade Launcher"],
      Quake::Entity.new("classname" => "weapon_rocketlauncher", "model" => "progs/stale.mdl") => ["progs/g_rock2.mdl", 3, "Rocket Launcher"],
      Quake::Entity.new("classname" => "weapon_lightning", "model" => "progs/stale.mdl") => ["progs/g_light.mdl", 3, "Thunderbolt"]
    }
    engine.instance_variable_set(:@entities, weapons.keys)

    engine.send(:setup_misc_entities)

    weapons.each do |ent, (model, weapon, netname)|
      assert_equal model, ent["model"]
      assert_equal :weapon_touch, ent.instance_variable_get(:@touch)
      assert_equal weapon, ent.instance_variable_get(:@weapon)
      assert_equal netname, ent.instance_variable_get(:@netname)
    end
  end

  def test_setup_misc_entities_disables_quake_weapons_above_deathmatch_three
    engine = Quake::Game::Engine.allocate
    shotgun = Quake::Entity.new("classname" => "weapon_supershotgun", "model" => "progs/stale.mdl")
    lightning = Quake::Entity.new("classname" => "weapon_lightning", "model" => "progs/stale.mdl")
    engine.deathmatch = 4
    engine.instance_variable_set(:@entities, [shotgun, lightning])

    engine.send(:setup_misc_entities)

    [shotgun, lightning].each do |ent|
      assert_equal "", ent["model"]
      assert ent.removed?
      assert_equal 0, ent.instance_variable_get(:@solid)
      assert_nil ent.instance_variable_get(:@touch)
      assert_nil ent.instance_variable_get(:@weapon)
      assert_nil ent.instance_variable_get(:@netname)
      assert_equal 0.0, ent.think_time
      assert_nil ent.instance_variable_get(:@think)
    end
  end

  def test_setup_misc_entities_applies_quake_start_item_think_state
    engine = Quake::Game::Engine.allocate
    health = Quake::Entity.new("classname" => "item_health")
    armor = Quake::Entity.new("classname" => "item_armor1")
    weapon = Quake::Entity.new("classname" => "weapon_nailgun")
    key = Quake::Entity.new("classname" => "item_key1")
    backpack = Quake::Entity.new("classname" => "item_backpack")
    engine.instance_variable_set(:@game_time, 3.0)
    engine.instance_variable_set(:@entities, [health, armor, weapon, key, backpack])

    engine.send(:setup_misc_entities)

    [health, armor, weapon, key].each do |ent|
      assert_equal 3.2, ent.think_time
      assert_equal :place_item, ent.instance_variable_get(:@think)
      assert_equal 0, ent.instance_variable_get(:@solid)
    end
    assert_equal Quake::Math::Vec3::ORIGIN, health.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(32.0, 32.0, 56.0), health.instance_variable_get(:@maxs)
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, 0.0), armor.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 56.0), armor.instance_variable_get(:@maxs)
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, 0.0), weapon.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 56.0), weapon.instance_variable_get(:@maxs)
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), key.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), key.instance_variable_get(:@maxs)
    assert_equal 0.0, backpack.think_time
    assert_nil backpack.instance_variable_get(:@think)
  end

  def test_start_item_cannot_be_picked_up_before_quake_place_item_runs
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "model" => "maps/b_bh25.bsp"
    )
    player_state = Quake::Game::PlayerState.new
    player_state.health = 75
    engine.instance_variable_set(:@game_time, 3.0)
    engine.instance_variable_set(:@entities, [item])

    engine.send(:setup_misc_entities)
    pickups = Quake::Game::ItemPickups.new([item])

    assert_empty pickups.check_pickups(item.position, player_state, game_time: 3.1)
    assert_equal 75, player_state.health

    engine.instance_variable_set(:@game_time, 3.2)
    engine.send(:update_start_items)

    events = pickups.check_pickups(item.position, player_state, game_time: 3.2)

    assert_equal 1, events.size
    assert_equal 100, player_state.health
  end

  def test_update_start_items_applies_quake_place_item_state
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "model" => "maps/b_bh25.bsp",
      "velocity" => "1 2 3"
    )
    item.think_time = 2.0
    item.instance_variable_set(:@think, :place_item)
    engine.instance_variable_set(:@game_time, 1.99)
    engine.instance_variable_set(:@entities, [item])

    engine.send(:update_start_items)

    assert_nil item.instance_variable_get(:@mdl)
    assert_equal 0, item.flags

    engine.instance_variable_set(:@game_time, 2.0)
    engine.send(:update_start_items)

    assert_equal "maps/b_bh25.bsp", item.instance_variable_get(:@mdl)
    assert_equal 256, item.flags
    assert_equal 1, item.instance_variable_get(:@solid)
    assert_equal 6, item.instance_variable_get(:@movetype)
    assert_equal Quake::Math::Vec3::ORIGIN, item.velocity
    assert_equal Quake::Math::Vec3.new(0.0, 0.0, 6.0), item.position
    assert_equal 0.0, item.think_time
    assert_nil item.instance_variable_get(:@think)
  end

  def test_update_start_items_replaces_stale_flags_with_quake_item_flag
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "model" => "maps/b_bh25.bsp"
    )
    item.flags = 64
    item.think_time = 2.0
    item.instance_variable_set(:@think, :place_item)
    engine.instance_variable_set(:@game_time, 2.0)
    engine.instance_variable_set(:@entities, [item])

    engine.send(:update_start_items)

    assert_equal 256, item.flags
  end

  def test_update_start_items_drops_quake_place_item_to_floor
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "model" => "maps/b_bh25.bsp",
      "origin" => "10 20 64"
    )
    item.think_time = 2.0
    item.instance_variable_set(:@think, :place_item)
    engine.instance_variable_set(:@game_time, 2.0)
    engine.instance_variable_set(:@entities, [item])
    engine.instance_variable_set(:@level, Object.new)
    trace = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.25,
      end_pos: Quake::Math::Vec3.new(10.0, 20.0, 6.0),
      plane_normal: nil,
      plane_dist: nil
    )
    calls = []
    tracer = lambda do |level, from, to, brush_entities, hull_num: 1|
      calls << [level, from, to, brush_entities, hull_num]
      trace
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, tracer) do
      engine.send(:update_start_items)
    end

    assert_equal 1, calls.size
    assert_same engine.instance_variable_get(:@level), calls.fetch(0).fetch(0)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 70.0), calls.fetch(0).fetch(1)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, -186.0), calls.fetch(0).fetch(2)
    assert_equal [item], calls.fetch(0).fetch(3)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 6.0), item.position
    assert_equal 256 | Quake::Game::Engine::FL_ONGROUND, item.flags
    assert_equal 0.0, item.think_time
    assert_nil item.instance_variable_get(:@think)
    refute item.removed?
  end

  def test_update_start_items_removes_quake_place_item_when_droptofloor_fails
    engine = Quake::Game::Engine.allocate
    item = Quake::Entity.new(
      "classname" => "item_health",
      "model" => "maps/b_bh25.bsp",
      "origin" => "10 20 64"
    )
    item.think_time = 2.0
    item.instance_variable_set(:@think, :place_item)
    engine.instance_variable_set(:@game_time, 2.0)
    engine.instance_variable_set(:@entities, [item])
    engine.instance_variable_set(:@level, Object.new)
    trace = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Quake::Math::Vec3.new(10.0, 20.0, -186.0),
      plane_normal: nil,
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace) do
      engine.send(:update_start_items)
    end

    assert item.removed?
    assert_equal :place_item, item.instance_variable_get(:@think)
  end

  def test_setup_misc_entities_applies_quake_viewthing_spawn_state
    engine = Quake::Game::Engine.allocate
    viewthing = Quake::Entity.new("classname" => "viewthing", "model" => "progs/stale.mdl")
    engine.instance_variable_set(:@entities, [viewthing])

    engine.send(:setup_misc_entities)

    assert_equal "progs/player.mdl", viewthing["model"]
    assert_equal 0, viewthing.instance_variable_get(:@movetype)
    assert_equal 0, viewthing.instance_variable_get(:@solid)
  end

  def test_setup_misc_entities_marks_quake_light_models_static
    engine = Quake::Game::Engine.allocate
    lights = {
      Quake::Entity.new("classname" => "light_globe", "model" => "stale.mdl", "frame" => "7") =>
        ["progs/s_light.spr", 0],
      Quake::Entity.new("classname" => "light_torch_small_walltorch", "model" => "stale.mdl", "frame" => "7") =>
        ["progs/flame.mdl", 0],
      Quake::Entity.new("classname" => "light_flame_large_yellow", "model" => "stale.mdl", "frame" => "7") =>
        ["progs/flame2.mdl", 1],
      Quake::Entity.new("classname" => "light_flame_small_yellow", "model" => "stale.mdl", "frame" => "7") =>
        ["progs/flame2.mdl", 0],
      Quake::Entity.new("classname" => "light_flame_small_white", "model" => "stale.mdl", "frame" => "7") =>
        ["progs/flame2.mdl", 0]
    }
    engine.instance_variable_set(:@entities, lights.keys)

    engine.send(:setup_misc_entities)

    lights.each do |light, (model, frame)|
      assert light.instance_variable_get(:@static)
      assert_equal model, light["model"]
      assert_equal frame, light.frame
    end
  end

  def test_setup_misc_entities_initializes_quake_toggle_lights
    engine = Quake::Game::Engine.allocate
    started_off_light = Quake::Entity.new(
      "classname" => "light",
      "targetname" => "switchable",
      "style" => "32",
      "spawnflags" => "1"
    )
    started_on_fluoro = Quake::Entity.new(
      "classname" => "light_fluoro",
      "style" => "33"
    )
    low_style_light = Quake::Entity.new(
      "classname" => "light",
      "targetname" => "low_style",
      "style" => "31"
    )
    low_style_fluoro = Quake::Entity.new(
      "classname" => "light_fluoro",
      "targetname" => "low_fluoro",
      "style" => "31"
    )
    inert_light = Quake::Entity.new("classname" => "light")
    engine.instance_variable_set(
      :@entities,
      [started_off_light, started_on_fluoro, low_style_light, low_style_fluoro, inert_light]
    )

    engine.send(:setup_misc_entities)

    assert_equal :light_use, started_off_light.instance_variable_get(:@use)
    assert_equal "a", started_off_light.lightstyle
    refute started_off_light.removed?

    assert_equal :light_use, started_on_fluoro.instance_variable_get(:@use)
    assert_equal "m", started_on_fluoro.lightstyle
    refute started_on_fluoro.removed?

    assert_nil low_style_light.instance_variable_get(:@use)
    assert_nil low_style_light.lightstyle
    refute low_style_light.removed?

    assert_nil low_style_fluoro.instance_variable_get(:@use)
    assert_nil low_style_fluoro.lightstyle
    refute low_style_fluoro.removed?

    assert inert_light.removed?
  end

  def test_setup_misc_entities_applies_quake_fluorospark_style_default
    engine = Quake::Game::Engine.allocate
    default_style = Quake::Entity.new("classname" => "light_fluorospark")
    authored_style = Quake::Entity.new("classname" => "light_fluorospark", "style" => "42")
    engine.instance_variable_set(:@entities, [default_style, authored_style])

    engine.send(:setup_misc_entities)

    assert_equal 10, default_style.style
    assert_equal 42, authored_style.style
  end

  def test_render_alias_entities_uses_quake_angles_field
    engine = Quake::Game::Engine.allocate
    renderer = FakeAliasRenderer.new
    entity = Quake::EntityParser.parse(<<~ENT).first
      {
      "classname" "viewthing"
      "model" "progs/player.mdl"
      "origin" "1 2 3"
      "angles" "15 90 5"
      "frame" "7"
      }
    ENT
    engine.instance_variable_set(:@world_renderer, FakeWorldRenderer.new)
    engine.instance_variable_set(:@brush_renderer, FakeBrushRenderer.new)
    engine.instance_variable_set(:@item_pickups, FakeItemPickups.new)
    engine.instance_variable_set(:@entities, [entity])
    engine.instance_variable_set(:@mdl_renderers, { "progs/player.mdl" => renderer })
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@window, FakeWindow.new)
    engine.instance_variable_set(:@game_time, 0.25)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@hud, nil)

    engine.render

    assert_equal 1, renderer.calls.size
    call = renderer.calls.first
    assert_equal 7, call.fetch(:frame_index)
    assert_equal 0.0, call.fetch(:lerp)
    assert_equal 0.25, call.fetch(:time)
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), call.fetch(:position)
    assert_equal 90.0, call.fetch(:yaw)
    assert_equal(-15.0, call.fetch(:pitch))
    assert_equal 5.0, call.fetch(:roll)
  end

  def test_render_alias_entities_apply_quake_rotate_model_flag_to_yaw
    engine = Quake::Game::Engine.allocate
    renderer = FakeAliasRenderer.new
    entity = Quake::EntityParser.parse(<<~ENT).first
      {
      "classname" "item_armor1"
      "model" "progs/armor.mdl"
      "origin" "1 2 3"
      "angles" "15 90 5"
      "frame" "7"
      }
    ENT
    engine.instance_variable_set(:@world_renderer, FakeWorldRenderer.new)
    engine.instance_variable_set(:@brush_renderer, FakeBrushRenderer.new)
    engine.instance_variable_set(:@item_pickups, FakeItemPickups.new)
    engine.instance_variable_set(:@entities, [entity])
    engine.instance_variable_set(:@mdl_renderers, { "progs/armor.mdl" => renderer })
    engine.instance_variable_set(:@mdl_cache, { "progs/armor.mdl" => Struct.new(:flags).new(8) })
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@window, FakeWindow.new)
    engine.instance_variable_set(:@game_time, 4.0)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@hud, nil)

    engine.render

    call = renderer.calls.first
    assert_in_delta 40.0, call.fetch(:yaw), 0.01
    assert_equal(-15.0, call.fetch(:pitch))
    assert_equal 5.0, call.fetch(:roll)
  end

  def test_quake_effect_dynamic_lights_match_client_entity_effects
    engine = Quake::Game::Engine.allocate
    engine.game_time = 3.0
    origin = Quake::Math::Vec3.new(10.0, 20.0, 30.0)
    angles = Quake::Math::Vec3::ORIGIN

    engine.stub(:rand, 0.25) do
      lights = engine.send(
        :quake_effect_dynamic_lights,
        Quake::Game::Engine::ENTITY_EFFECT_MUZZLEFLASH,
        origin: origin,
        angles: angles,
        key: 7
      )

      assert_equal 1, lights.size
      light = lights.first
      assert_equal 7, light.key
      assert_equal Quake::Math::Vec3.new(28.0, 20.0, 46.0), light.origin
      assert_equal 208.0, light.radius
      assert_equal 32.0, light.minlight
      assert_in_delta 3.1, light.die, 0.000001
    end
  end

  def test_quake_effect_dynamic_lights_apply_bright_and_dim_parameters
    engine = Quake::Game::Engine.allocate
    engine.game_time = 5.0
    origin = Quake::Math::Vec3.new(1.0, 2.0, 3.0)
    effects = Quake::Game::Engine::ENTITY_EFFECT_BRIGHTLIGHT |
              Quake::Game::Engine::ENTITY_EFFECT_DIMLIGHT

    engine.stub(:rand, 0.0) do
      lights = engine.send(
        :quake_effect_dynamic_lights,
        effects,
        origin: origin,
        angles: Quake::Math::Vec3::ORIGIN,
        key: 9
      )

      assert_equal 1, lights.size
      dim = lights.first
      assert_equal origin, dim.origin
      assert_equal 200.0, dim.radius
      assert_equal 0.0, dim.minlight
      assert_in_delta 5.001, dim.die, 0.000001
    end
  end

  def test_quake_effect_dynamic_lights_reuse_entity_key_like_quake
    engine = Quake::Game::Engine.allocate
    engine.game_time = 5.0
    origin = Quake::Math::Vec3.new(1.0, 2.0, 3.0)
    effects = Quake::Game::Engine::ENTITY_EFFECT_MUZZLEFLASH |
              Quake::Game::Engine::ENTITY_EFFECT_BRIGHTLIGHT

    engine.stub(:rand, 0.0) do
      lights = engine.send(
        :quake_effect_dynamic_lights,
        effects,
        origin: origin,
        angles: Quake::Math::Vec3::ORIGIN,
        key: 9
      )

      assert_equal 1, lights.size
      bright = lights.first
      assert_equal Quake::Math::Vec3.new(1.0, 2.0, 19.0), bright.origin
      assert_equal 400.0, bright.radius
      assert_equal 0.0, bright.minlight
      assert_in_delta 5.001, bright.die, 0.000001
    end
  end

  def test_render_emits_quake_brightfield_entity_particles
    engine = Quake::Game::Engine.allocate
    particles = FakeParticles.new
    brightfield = Quake::Entity.new(
      "classname" => "brightfield",
      "origin" => "10 20 30",
      "effects" => Quake::Game::Engine::ENTITY_EFFECT_BRIGHTFIELD.to_s
    )
    normal = Quake::Entity.new(
      "classname" => "normal",
      "origin" => "1 2 3",
      "effects" => "0"
    )
    engine.instance_variable_set(:@world_renderer, FakeWorldRenderer.new)
    engine.instance_variable_set(:@brush_renderer, FakeBrushRenderer.new)
    engine.instance_variable_set(:@item_pickups, FakeItemPickups.new)
    engine.instance_variable_set(:@entities, [brightfield, normal])
    engine.instance_variable_set(:@mdl_renderers, {})
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@window, FakeWindow.new)
    engine.instance_variable_set(:@game_time, 4.0)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@temporary_beams, [])
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@hud, nil)
    engine.instance_variable_set(:@particles, particles)

    engine.render

    assert_equal [{ position: Quake::Math::Vec3.new(10.0, 20.0, 30.0), time: 4.0 }],
                 particles.entity_particle_calls
  end

  def test_render_skips_quake_brightfield_particles_for_picked_up_entities
    engine = Quake::Game::Engine.allocate
    particles = FakeParticles.new
    brightfield = Quake::Entity.new(
      "classname" => "brightfield",
      "effects" => Quake::Game::Engine::ENTITY_EFFECT_BRIGHTFIELD.to_s
    )
    engine.instance_variable_set(:@world_renderer, FakeWorldRenderer.new)
    engine.instance_variable_set(:@brush_renderer, FakeBrushRenderer.new)
    engine.instance_variable_set(:@item_pickups, FakeItemPickups.new(picked_up: true))
    engine.instance_variable_set(:@entities, [brightfield])
    engine.instance_variable_set(:@mdl_renderers, {})
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@window, FakeWindow.new)
    engine.instance_variable_set(:@game_time, 4.0)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@temporary_beams, [])
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@hud, nil)
    engine.instance_variable_set(:@particles, particles)

    engine.render

    assert_empty particles.entity_particle_calls
  end

  def test_build_dynamic_lights_collects_active_entity_and_projectile_effects
    engine = Quake::Game::Engine.allocate
    engine.game_time = 2.0
    dim_entity = Quake::Entity.new(
      "classname" => "lightning_target",
      "origin" => "10 20 30",
      "effects" => Quake::Game::Engine::ENTITY_EFFECT_DIMLIGHT.to_s
    )
    removed_entity = Quake::Entity.new(
      "classname" => "removed",
      "effects" => Quake::Game::Engine::ENTITY_EFFECT_BRIGHTLIGHT.to_s
    )
    removed_entity.instance_variable_set(:@removed, true)
    projectile = Quake::Game::Engine::Projectile.new(
      kind: :laser,
      position: Quake::Math::Vec3.new(50.0, 60.0, 70.0),
      velocity: Quake::Math::Vec3.new(600.0, 0.0, 0.0),
      damage: 15,
      damage_variance: nil,
      radius_damage: nil,
      explode_at: 7.0,
      model: "progs/laser.mdl",
      movetype: 5,
      solid: 2,
      effects: Quake::Game::Engine::ENTITY_EFFECT_DIMLIGHT,
      angles: Quake::Math::Vec3::ORIGIN,
      avelocity: Quake::Math::Vec3::ORIGIN,
      voided: false,
      owner: nil
    )
    engine.instance_variable_set(:@entities, [dim_entity, removed_entity])
    engine.instance_variable_set(:@projectiles, [projectile])

    engine.stub(:rand, 0.0) do
      engine.send(:build_dynamic_lights)
    end

    assert_equal [1, 10_000], engine.dynamic_lights.map(&:key)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 30.0), engine.dynamic_lights.first.origin
    assert_equal Quake::Math::Vec3.new(50.0, 60.0, 70.0), engine.dynamic_lights.last.origin
    assert_equal [200.0, 200.0], engine.dynamic_lights.map(&:radius)
  end

  def test_alias_entity_lighting_adds_live_quake_dynamic_lights
    engine = Quake::Game::Engine.allocate
    engine.game_time = 10.0
    engine.instance_variable_set(
      :@dynamic_lights,
      [
        Quake::Game::Engine::DynamicLight.new(
          key: 1,
          origin: Quake::Math::Vec3.new(10.0, 0.0, 0.0),
          radius: 64.0,
          minlight: 0.0,
          die: 10.0
        ),
        Quake::Game::Engine::DynamicLight.new(
          key: 2,
          origin: Quake::Math::Vec3::ORIGIN,
          radius: 500.0,
          minlight: 0.0,
          die: 9.999
        )
      ]
    )

    ambient, shade = engine.send(
      :alias_entity_lighting,
      Quake::Math::Vec3::ORIGIN,
      ambient_light: 100.0,
      shade_light: 50.0
    )

    assert_equal 154.0, ambient
    assert_equal 104.0, shade
  end

  def test_quake_light_point_samples_bsp_lightmap_like_glquake
    engine = Quake::Game::Engine.allocate
    engine.game_time = 0.0
    engine.instance_variable_set(:@level, light_point_level)
    engine.instance_variable_set(:@entities, [])

    light = engine.send(:quake_light_point, Quake::Math::Vec3.new(16.0, 0.0, 16.0))

    assert_equal 132, light
  end

  def test_quake_light_point_applies_entity_lightstyle_values
    engine = Quake::Game::Engine.allocate
    engine.game_time = 0.0
    styled_light = Quake::Entity.new("classname" => "light", "style" => "32")
    styled_light.lightstyle = "a"
    engine.instance_variable_set(:@level, light_point_level(styles: [32, 255, 255, 255]))
    engine.instance_variable_set(:@entities, [styled_light])

    assert_equal 0, engine.send(:quake_light_point, Quake::Math::Vec3.new(16.0, 0.0, 16.0))

    styled_light.lightstyle = "m"

    assert_equal 132, engine.send(:quake_light_point, Quake::Math::Vec3.new(16.0, 0.0, 16.0))
  end

  def test_alias_entity_lighting_uses_quake_light_point_before_dynamic_lights
    engine = Quake::Game::Engine.allocate
    engine.game_time = 10.0
    engine.instance_variable_set(:@level, light_point_level)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(
      :@dynamic_lights,
      [
        Quake::Game::Engine::DynamicLight.new(
          key: 1,
          origin: Quake::Math::Vec3.new(10.0, 0.0, 16.0),
          radius: 64.0,
          minlight: 0.0,
          die: 10.0
        )
      ]
    )

    ambient, shade = engine.send(:alias_entity_lighting, Quake::Math::Vec3.new(16.0, 0.0, 16.0))

    assert_equal 190.0, ambient
    assert_equal 190.0, shade
  end

  def test_render_alias_entities_passes_quake_dynamic_light_contribution
    engine = Quake::Game::Engine.allocate
    renderer = FakeAliasRenderer.new
    entity = Quake::EntityParser.parse(<<~ENT).first
      {
      "classname" "monster_army"
      "model" "progs/player.mdl"
      "origin" "0 0 0"
      }
    ENT
    light = Quake::Entity.new(
      "classname" => "light_source",
      "origin" => "0 0 0",
      "effects" => Quake::Game::Engine::ENTITY_EFFECT_DIMLIGHT.to_s
    )
    engine.instance_variable_set(:@world_renderer, FakeWorldRenderer.new)
    engine.instance_variable_set(:@brush_renderer, FakeBrushRenderer.new)
    engine.instance_variable_set(:@item_pickups, FakeItemPickups.new)
    engine.instance_variable_set(:@entities, [entity, light])
    engine.instance_variable_set(:@mdl_renderers, { "progs/player.mdl" => renderer })
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@window, FakeWindow.new)
    engine.instance_variable_set(:@game_time, 1.0)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@hud, nil)

    engine.stub(:rand, 0.0) do
      engine.render
    end

    call = renderer.calls.first
    assert_equal 400.0, call.fetch(:ambient_light)
    assert_equal 400.0, call.fetch(:shade_light)
  end

  def test_current_lightstyles_combines_quake_defaults_with_toggle_light_state
    engine = Quake::Game::Engine.allocate
    off = Quake::Entity.new("classname" => "light", "style" => "32")
    on = Quake::Entity.new("classname" => "light", "style" => "33")
    off.lightstyle = "a"
    on.lightstyle = "m"
    engine.instance_variable_set(:@entities, [off, on])

    lightstyles = engine.send(:current_lightstyles)

    assert_equal "m", lightstyles[0]
    assert_equal "mmnmmommommnonmmonqnmmo", lightstyles[1]
    assert_equal "a", lightstyles[32]
    assert_equal "m", lightstyles[33]
  end

  def test_current_view_blend_combines_contents_and_powerup_cshifts_like_glquake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 1.0)
    engine.game_time = 2.0
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@camera, Quake::Camera.new)

    engine.stub(:point_contents, Quake::Physics::CONTENTS_WATER) do
      blend = engine.send(:current_view_blend)

      assert_in_delta 0.4028, blend[0], 0.0001
      assert_in_delta 0.2479, blend[1], 0.0001
      assert_in_delta 0.3648, blend[2], 0.0001
      assert_in_delta 0.56055, blend[3], 0.0001
    end
  end

  def test_current_view_blend_includes_quake_bonus_flash_cshift
    engine = Quake::Game::Engine.allocate
    engine.game_time = 2.0
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@bonus_cshift_percent, 50.0)

    engine.stub(:point_contents, Quake::Physics::CONTENTS_EMPTY) do
      blend = engine.send(:current_view_blend)

      assert_in_delta 215.0 / 255.0, blend[0], 0.0001
      assert_in_delta 186.0 / 255.0, blend[1], 0.0001
      assert_in_delta 69.0 / 255.0, blend[2], 0.0001
      assert_in_delta 50.0 / 255.0, blend[3], 0.0001
    end
  end

  def test_render_draws_quake_view_blend_before_hud
    log = []
    engine = render_engine_with_viewmodel
    engine.instance_variable_set(:@viewmodel, nil)
    engine.instance_variable_set(:@view_blend, OrderedViewBlend.new(log))
    engine.instance_variable_set(:@hud, OrderedHud.new(log))

    engine.render

    assert_equal [:view_blend, :hud], log
  end

  def test_render_hides_viewmodel_while_quake_ring_powerup_is_active
    engine = render_engine_with_viewmodel
    engine.player_state.add_powerup(:ring, game_time: 1.0)
    engine.game_time = 2.0

    engine.render

    assert_equal [false], engine.viewmodel.visible_calls
  end

  def test_render_hides_viewmodel_at_quake_ring_finish_time
    engine = render_engine_with_viewmodel
    engine.player_state.add_powerup(:ring, game_time: 1.0)
    engine.game_time = 31.0

    engine.render

    assert_equal [false], engine.viewmodel.visible_calls
  end

  def test_render_hides_viewmodel_when_player_is_dead_like_glquake
    engine = render_engine_with_viewmodel
    engine.player_state.health = 0

    engine.render

    assert_equal [false], engine.viewmodel.visible_calls
  end

  def test_render_keeps_quake_weapon_punch_off_viewmodel
    engine = render_engine_with_viewmodel
    engine.camera.position = Quake::Math::Vec3.new(10.03125, 20.03125, 52.03125)
    engine.camera.pitch = -2.0
    engine.instance_variable_set(:@weapon_punch_angle, Quake::Math::Vec3.new(-2.0, 0.0, 0.0))

    engine.render

    world_renderer = engine.instance_variable_get(:@world_renderer)
    assert_equal [-2.0], world_renderer.camera_pitches
    assert_equal [0.0], engine.viewmodel.camera_pitches
    assert_equal [Quake::Math::Vec3.new(10.0, 20.0, 52.0)], engine.viewmodel.camera_positions
  end

  def test_render_keeps_quake_view_bounds_off_viewmodel_origin
    engine = render_engine_with_viewmodel
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player_state = Quake::Game::PlayerState.new
    player_state.view_offset = Quake::Math::Vec3.new(40.0, -40.0, 80.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)

    engine.send(:sync_camera)
    engine.render

    assert_equal Quake::Math::Vec3.new(24.0, 6.0, 60.0), engine.camera.position
    assert_equal [Quake::Math::Vec3.new(50.0, -20.0, 110.0)], engine.viewmodel.camera_positions
  end

  def test_render_applies_quake_stair_smoothing_to_viewmodel_origin
    engine = render_engine_with_viewmodel
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 10.0))
    player.on_ground = true
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@view_oldz, 0.0)
    engine.instance_variable_set(:@view_frame_dt, 0.1)

    engine.send(:sync_camera)
    engine.render

    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 30.03125), engine.camera.position
    assert_equal [Quake::Math::Vec3.new(10.0, 20.0, 30.0)], engine.viewmodel.camera_positions
  end

  def test_render_keeps_quake_idle_sway_off_viewmodel
    engine = render_engine_with_viewmodel
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 10.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@view_idle_scale, 1.0)
    engine.game_time = 1.0

    engine.send(:sync_camera)
    engine.render

    world_renderer = engine.instance_variable_get(:@world_renderer)
    assert_in_delta 10.0 + ::Math.sin(2.0) * 0.3, engine.camera.yaw, 0.0001
    assert_equal [10.0], engine.viewmodel.camera_yaws
    assert_in_delta ::Math.sin(1.0) * 0.3, world_renderer.camera_pitches.fetch(0), 0.0001
    assert_equal [0.0], engine.viewmodel.camera_pitches
  end

  def test_render_lights_viewmodel_from_quake_view_entity_origin
    engine = render_engine_with_viewmodel
    engine.camera.position = Quake::Math::Vec3.new(10.03125, 20.03125, 52.03125)
    sampled_origins = []

    engine.stub(:alias_entity_lighting, ->(origin) { sampled_origins << origin; [48.0, 96.0] }) do
      engine.render
    end

    assert_equal [Quake::Math::Vec3.new(10.0, 20.0, 52.0)], sampled_origins
    assert_equal [48.0], engine.viewmodel.ambient_lights
    assert_equal [96.0], engine.viewmodel.shade_lights
    assert_equal [Quake::Math::Vec3.new(10.0, 20.0, 52.0)], engine.viewmodel.camera_positions
  end

  def test_trigger_teleport_moves_player_to_destination_with_quakec_offset_and_velocity
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.game_time = 12.0
    engine.player_state.flags |= 512
    engine.player.on_ground = true
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    engine.entities << trigger
    engine.entities << dest
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.send(:handle_trigger, trigger)

    assert_equal [100.0, 200.0, 327.0], engine.dump_state[:player][:position]
    assert_in_delta 90.0, engine.player.yaw
    assert_in_delta 300.0, engine.player.velocity.y
    refute engine.player.on_ground
    assert engine.player.instance_variable_get(:@fixangle)
    assert_in_delta 12.7, engine.player.instance_variable_get(:@teleport_time)
    assert_equal 0, engine.player_state.flags & 512
  ensure
    engine&.shutdown
  end

  def test_quake_teleport_time_blocks_backward_movement_until_expired
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@teleport_time, 12.7)
    keys = { SDL::SCANCODE_S => true, SDL::SCANCODE_A => true }
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, keys)
    engine.game_time = 12.0

    movement_keys = engine.send(:quake_player_movement_keys)

    refute movement_keys[SDL::SCANCODE_S]
    assert movement_keys[SDL::SCANCODE_A]
    assert keys[SDL::SCANCODE_S]

    engine.game_time = 12.8

    assert_same keys, engine.send(:quake_player_movement_keys)
  end

  def test_quake_teleport_time_preserves_neutral_forward_input
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@teleport_time, 12.7)
    keys = { SDL::SCANCODE_W => true, SDL::SCANCODE_S => true }
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, keys)
    engine.game_time = 12.0

    assert_same keys, engine.send(:quake_player_movement_keys)
  end

  def test_quake_pausetime_zeros_velocity_until_expired
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.velocity = Quake::Math::Vec3.new(10.0, 20.0, 30.0)
    player.instance_variable_set(:@pausetime, 12.7)
    engine.instance_variable_set(:@player, player)
    engine.game_time = 12.0

    engine.send(:apply_player_pausetime)

    assert_equal Quake::Math::Vec3::ORIGIN, player.velocity

    player.velocity = Quake::Math::Vec3.new(1.0, 2.0, 3.0)
    engine.game_time = 12.8
    engine.send(:apply_player_pausetime)

    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), player.velocity
  end

  def test_quake_jump_release_flag_is_set_when_jump_button_is_up
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, {})

    movement_keys = engine.send(:quake_player_movement_keys)

    assert_same engine.keys, movement_keys
    assert_equal Quake::Game::PlayerState::FL_JUMPRELEASED,
                 player_state.flags & Quake::Game::PlayerState::FL_JUMPRELEASED
  end

  def test_quake_jump_release_flag_is_set_underwater_when_jump_button_is_up
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 2
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, {})

    movement_keys = engine.send(:quake_player_movement_keys)

    assert_same engine.keys, movement_keys
    assert_equal Quake::Game::PlayerState::FL_JUMPRELEASED,
                 player_state.flags & Quake::Game::PlayerState::FL_JUMPRELEASED
  end

  def test_quake_jump_release_flag_blocks_pogo_jump_until_released
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    keys = { SDL::SCANCODE_SPACE => true }
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, keys)

    movement_keys = engine.send(:quake_player_movement_keys)

    refute movement_keys[SDL::SCANCODE_SPACE]
    assert keys[SDL::SCANCODE_SPACE]
    assert_equal 0, player_state.flags & Quake::Game::PlayerState::FL_JUMPRELEASED

    player_state.flags |= Quake::Game::PlayerState::FL_JUMPRELEASED
    movement_keys = engine.send(:quake_player_movement_keys)

    assert_same keys, movement_keys
    assert_equal 0, player_state.flags & Quake::Game::PlayerState::FL_JUMPRELEASED
  end

  def test_trigger_teleport_uses_destination_mangle_not_angle_key_like_quake
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angle" => "90"
    )
    engine.entities << trigger
    engine.entities << dest
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.send(:handle_trigger, trigger)

    assert_in_delta 0.0, engine.player.yaw
    assert_in_delta 300.0, engine.player.velocity.x
    assert_in_delta 0.0, engine.player.velocity.y
  ensure
    engine&.shutdown
  end

  def test_trigger_teleport_telefrags_damageable_entity_at_destination_like_quake
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    particles = FakeParticles.new
    engine.instance_variable_set(:@particles, particles)
    engine.game_time = 1.0
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    victim = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 200 327",
      "health" => "30"
    )
    bystander = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "200 200 327",
      "health" => "30"
    )
    engine.instance_variable_set(:@entities, [trigger, dest, victim, bystander])
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.send(:teleport_trigger, trigger)

    assert victim.removed?
    assert_equal(-99.0, victim.health)
    assert_equal "teledeath", victim.instance_variable_get(:@enemy).classname
    assert_same engine.player_state, victim.instance_variable_get(:@enemy).instance_variable_get(:@owner)
    refute bystander.removed?
    assert_equal 30.0, bystander.health
  end

  def test_trigger_teleport_skips_zero_health_takedamage_entity_at_destination_like_quake
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@particles, FakeParticles.new)
    engine.game_time = 1.0
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    corpse = Quake::Entity.new(
      "classname" => "info_notnull",
      "origin" => "100 200 327",
      "health" => "0",
      "takedamage" => "1"
    )
    engine.instance_variable_set(:@entities, [trigger, dest, corpse])
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.send(:teleport_trigger, trigger)

    refute corpse.removed?
    assert_equal 0.0, corpse.health
    assert_nil corpse.instance_variable_get(:@enemy)
  end

  def test_trigger_teleport_invincible_player_at_destination_kills_teleporter_like_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 100
    sound_events = FakeSoundEvents.new
    particles = FakeParticles.new
    engine.instance_variable_set(:@player_state, player_state)
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 10.0
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    occupant = Quake::Entity.new(
      "classname" => "player",
      "origin" => "100 200 327",
      "health" => "100",
      "takedamage" => "2",
      "invincible_finished" => "20"
    )
    engine.instance_variable_set(:@entities, [trigger, dest, occupant])
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.stub(:rand, 0.6) { engine.send(:teleport_trigger, trigger) }

    assert_equal(-99, player_state.health)
    assert_equal [
      Quake::Math::Vec3::ORIGIN,
      Quake::Math::Vec3.new(100.0, 232.0, 327.0)
    ], particles.teleport_splashes
    assert_equal "teledeath2", player_state.deathtype
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_equal [:teledeath], sound_events.player_events
    assert_equal Quake::Math::Vec3.new(100.0, 200.0, 327.0), player.position
    assert_in_delta 0.0, player.velocity.x, 0.001
    assert_in_delta 80.0, player.velocity.y, 0.001
    assert_in_delta 0.0, player.velocity.z, 0.001
    refute player.instance_variable_get(:@fixangle)
    assert_nil player.instance_variable_get(:@teleport_time)
    refute player.on_ground
    refute occupant.removed?
    assert_equal 100.0, occupant.health
    assert_equal 20.0, occupant.invincible_finished
  end

  def test_trigger_teleport_mutual_invincible_players_both_die_like_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 100
    player_state.add_powerup(:pentagram, game_time: 0.0, finish_time: 20.0)
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@particles, FakeParticles.new)
    engine.game_time = 10.0
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    occupant = Quake::Entity.new(
      "classname" => "player",
      "origin" => "100 200 327",
      "health" => "100",
      "takedamage" => "2",
      "invincible_finished" => "20"
    )
    engine.instance_variable_set(:@entities, [trigger, dest, occupant])
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.send(:teleport_trigger, trigger)

    assert occupant.removed?
    assert_equal(-99.0, occupant.health)
    assert_equal 0.0, occupant.invincible_finished
    assert_equal "teledeath3", occupant.instance_variable_get(:@enemy).classname
    assert_equal(-99, player_state.health)
    assert_equal "teledeath3", player_state.deathtype
    refute player_state.powerup_finished.key?(:pentagram)
  end

  def test_trigger_teleport_destination_splash_uses_quake_forward_offset
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    particles = FakeParticles.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 8.0
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    engine.instance_variable_set(:@entities, [trigger, dest])
    engine.instance_variable_set(:@target_map, Quake::EntityParser.build_target_map(engine.entities))

    engine.send(:teleport_trigger, trigger)

    assert_equal [
      [0.0, 0.0, 0.0],
      [100.0, 232.0, 327.0]
    ], particles.teleport_splashes.map { |pos| [pos.x.round(3), pos.y.round(3), pos.z.round(3)] }

    fogs = engine.entities.select { |ent| ent.classname == "teleport_fog" }
    assert_equal 2, fogs.length
    assert_equal [
      [0.0, 0.0, 0.0],
      [100.0, 232.0, 327.0]
    ], fogs.map { |fog| [fog.position.x.round(3), fog.position.y.round(3), fog.position.z.round(3)] }
    assert fogs.all? { |fog| fog.instance_variable_get(:@think) == :play_teleport }
    fogs.each { |fog| assert_in_delta 8.2, fog.think_time }

    engine.game_time = 8.199
    engine.send(:update_temporary_entities)
    assert_empty sound_events.teleport_fog_sounds
    assert fogs.none?(&:removed?)

    engine.game_time = 8.2
    engine.stub(:rand, 0.6) { engine.send(:update_temporary_entities) }

    assert_equal ["misc/r_tele4.wav", "misc/r_tele4.wav"], sound_events.teleport_fog_sounds
    assert fogs.all?(&:removed?)
  end

  def test_player_touched_trigger_uses_player_as_quake_activator
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    trigger = Quake::Entity.new("classname" => "trigger_multiple")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:handle_trigger, trigger)

    assert_equal [trigger, player_state], brush_game.touched
  end

  def test_player_touched_changelevel_uses_player_as_quake_activator
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m2")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:handle_trigger, trigger)

    assert_equal [trigger, player_state], brush_game.used
  end

  def test_player_touched_changelevel_schedules_quake_execute_changelevel_think
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m2")
    engine.instance_variable_set(:@game_time, 3.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:handle_trigger, trigger)

    assert trigger.instance_variable_get(:@touch_disabled)
    assert_equal :execute_changelevel, trigger.instance_variable_get(:@think)
    assert_in_delta 3.1, trigger.think_time
    assert_equal "maps/e1m2.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 3.1, engine.instance_variable_get(:@pending_changelevel_time)
  end

  def test_later_changelevel_touch_updates_quake_nextmap_before_execute_think
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    first = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m2")
    second = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m3")
    engine.instance_variable_set(:@game_time, 3.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:handle_trigger, first)
    engine.game_time = 3.05
    engine.send(:handle_trigger, second)

    assert_equal "maps/e1m3.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 3.1, engine.instance_variable_get(:@pending_changelevel_time)
    assert_in_delta 3.1, first.think_time
    assert_in_delta 3.15, second.think_time
  end

  def test_samelevel_two_changelevel_kills_player_like_quake_noexit
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m2")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
    engine.instance_variable_set(:@current_map, "maps/start.bsp")
    engine.samelevel = 2
    engine.game_time = 3.0

    engine.stub(:rand, 0.0) { engine.send(:handle_trigger, trigger) }

    assert_equal(-99, player_state.health)
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_nil brush_game.used
    assert_nil engine.instance_variable_get(:@pending_changelevel)
    assert_nil trigger.instance_variable_get(:@think)
  end

  def test_samelevel_three_allows_start_changelevel_like_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m1")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)
    engine.instance_variable_set(:@current_map, "maps/start.bsp")
    engine.samelevel = 3
    engine.game_time = 5.0

    engine.send(:handle_trigger, trigger)

    assert_equal [trigger, player_state], brush_game.used
    assert_equal "maps/e1m1.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert_in_delta 5.1, engine.instance_variable_get(:@pending_changelevel_time)
  end

  def test_samelevel_three_blocks_non_start_changelevel_like_quake
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e2m2")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
    engine.instance_variable_set(:@current_map, "maps/e2m1.bsp")
    engine.samelevel = 3
    engine.game_time = 8.0

    engine.stub(:rand, 0.0) { engine.send(:handle_trigger, trigger) }

    assert_equal(-99, player_state.health)
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_nil brush_game.used
    assert_nil engine.instance_variable_get(:@pending_changelevel)
    assert_nil trigger.instance_variable_get(:@think)
  end

  def test_item_pickup_targets_use_player_as_quake_activator
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    brush_game = RecordingBrushGame.new
    item = Quake::Entity.new("classname" => "item_health")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@brush_game, brush_game)

    engine.send(:process_item_pickup_targets, { entity: item })

    assert_equal [item, player_state], brush_game.used
  end

  def test_trigger_teleport_ignores_dead_player_before_firing_targets_like_quake
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    start_pos = engine.player.position
    engine.player_state.health = 0
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "target" => "tele_dest",
      "killtarget" => "remove_me"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    victim = Quake::Entity.new(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "remove_me"
    )
    engine.entities.concat([trigger, dest, victim])
    target_map = Quake::EntityParser.build_target_map(engine.entities)
    engine.instance_variable_set(:@target_map, target_map)
    engine.instance_variable_set(
      :@brush_game,
      Quake::Game::BrushEntities.new(engine.entities, engine.level, target_map)
    )

    engine.send(:handle_trigger, trigger)

    assert_equal start_pos, engine.player.position
    refute victim.instance_variable_get(:@removed)
  ensure
    engine&.shutdown
  end

  def test_named_trigger_teleport_waits_until_fired_like_quake
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    start_pos = engine.player.position
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "targetname" => "teleporter",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    relay = Quake::Entity.new(
      "classname" => "trigger_relay",
      "target" => "teleporter"
    )
    engine.entities.concat([trigger, dest, relay])
    target_map = Quake::EntityParser.build_target_map(engine.entities)
    engine.instance_variable_set(:@target_map, target_map)
    engine.instance_variable_set(
      :@brush_game,
      Quake::Game::BrushEntities.new(engine.entities, engine.level, target_map)
    )

    engine.send(:handle_trigger, trigger)

    assert_equal start_pos, engine.player.position

    engine.brush_game.use_targets(relay, activator: relay)

    assert_in_delta 0.2, trigger.think_time

    engine.send(:handle_trigger, trigger)

    assert_equal [100.0, 200.0, 327.0], engine.dump_state[:player][:position]
    assert_in_delta 0.2, trigger.think_time
  ensure
    engine&.shutdown
  end

  def test_named_trigger_teleport_closes_after_quake_use_window
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    start_pos = engine.player.position
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "targetname" => "teleporter",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    relay = Quake::Entity.new(
      "classname" => "trigger_relay",
      "target" => "teleporter"
    )
    engine.entities.concat([trigger, dest, relay])
    target_map = Quake::EntityParser.build_target_map(engine.entities)
    engine.instance_variable_set(:@target_map, target_map)
    engine.instance_variable_set(
      :@brush_game,
      Quake::Game::BrushEntities.new(engine.entities, engine.level, target_map)
    )

    engine.brush_game.use_targets(relay, activator: relay)
    engine.game_time = 0.21
    engine.send(:handle_trigger, trigger)

    assert_equal start_pos, engine.player.position
  ensure
    engine&.shutdown
  end

  def test_named_trigger_teleport_allows_exact_quake_use_window_boundary
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_teleport",
      "targetname" => "teleporter",
      "target" => "tele_dest"
    )
    dest = Quake::Entity.new(
      "classname" => "info_teleport_destination",
      "targetname" => "tele_dest",
      "origin" => "100 200 300",
      "angles" => "0 90 0"
    )
    relay = Quake::Entity.new(
      "classname" => "trigger_relay",
      "target" => "teleporter"
    )
    engine.entities.concat([trigger, dest, relay])
    target_map = Quake::EntityParser.build_target_map(engine.entities)
    engine.instance_variable_set(:@target_map, target_map)
    engine.instance_variable_set(
      :@brush_game,
      Quake::Game::BrushEntities.new(engine.entities, engine.level, target_map)
    )

    engine.brush_game.use_targets(relay, activator: relay)
    engine.game_time = 0.2
    engine.send(:handle_trigger, trigger)

    assert_equal [100.0, 200.0, 327.0], engine.dump_state[:player][:position]
  ensure
    engine&.shutdown
  end

  def test_trigger_hurt_applies_default_quake_damage_and_sets_retouch_delay
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_hurt"
    )

    engine.send(:handle_trigger, trigger)

    assert_equal 95, engine.player_state.health
    assert_equal 1.0, trigger.think_time
    assert_equal 0, trigger.instance_variable_get(:@solid)
    assert_equal :hurt_on, trigger.instance_variable_get(:@think)
    assert trigger.instance_variable_get(:@touch_disabled)
  ensure
    engine&.shutdown
  end

  def test_trigger_hurt_honors_dmg_key
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_hurt",
      "dmg" => "25"
    )

    engine.send(:handle_trigger, trigger)

    assert_equal 75, engine.player_state.health
  ensure
    engine&.shutdown
  end

  def test_trigger_hurt_zero_dmg_uses_quake_default
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@game_time, 0.0)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    trigger = Quake::Entity.new(
      "classname" => "trigger_hurt",
      "dmg" => "0"
    )

    engine.send(:hurt_trigger, trigger)

    assert_equal 95, engine.player_state.health
  end

  def test_trigger_hurt_rearms_after_one_second_like_quake_hurt_touch
    engine = Quake::Game::Engine.allocate
    engine.game_time = 3.25
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    trigger = Quake::Entity.new(
      "classname" => "trigger_hurt",
      "dmg" => "0"
    )

    engine.send(:hurt_trigger, trigger)

    # update_trigger_cooldown counts think_time down as a duration, so the
    # QC "nextthink = time + 1" becomes a 1-second delay, not a timestamp
    assert_in_delta 1.0, trigger.think_time
  end

  def test_trigger_hurt_adds_quake_direct_damage_momentum
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@takedamage, 2)
    player.instance_variable_set(:@movetype, Quake::Game::Engine::MOVETYPE_WALK)
    trigger = Quake::Entity.new(
      "classname" => "trigger_hurt",
      "origin" => "80 0 -4",
      "dmg" => "10"
    )
    engine.instance_variable_set(:@game_time, 0.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)

    engine.send(:hurt_trigger, trigger)

    assert_equal 90, engine.player_state.health
    assert_in_delta(-80.0, player.velocity.x, 0.001)
    assert_in_delta 0.0, player.velocity.y, 0.001
    assert_in_delta 0.0, player.velocity.z, 0.001
  end

  def test_trigger_hurt_ignores_player_without_quake_takedamage
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@takedamage, 0)
    player_state = Quake::Game::PlayerState.new
    trigger = Quake::Entity.new("classname" => "trigger_hurt", "dmg" => "25")
    trigger.instance_variable_set(:@solid, 1)
    engine.instance_variable_set(:@game_time, 0.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)

    engine.send(:hurt_trigger, trigger)

    assert_equal 100, player_state.health
    assert_equal 1, trigger.instance_variable_get(:@solid)
    refute trigger.instance_variable_get(:@touch_disabled)
    assert_nil trigger.instance_variable_get(:@think)
    assert_equal 0.0, trigger.think_time
  end

  def test_trigger_hurt_respects_active_invulnerability
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.player_state.add_powerup(:pentagram, game_time: 0.0)
    trigger = Quake::Entity.new(
      "classname" => "trigger_hurt",
      "dmg" => "25"
    )

    engine.send(:handle_trigger, trigger)

    assert_equal 100, engine.player_state.health
    assert_equal 1.0, trigger.think_time
  ensure
    engine&.shutdown
  end

  def test_lethal_damage_clears_powerups_like_quake_playerdie
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 0.0)
    player_state.add_powerup(:ring, game_time: 0.0)
    player_state.add_powerup(:biosuit, game_time: 0.0)
    player_state.update_powerups(1.0)
    player_state.health = 25
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 50) }

    assert_empty player_state.powerup_finished
    assert_equal 0, player_state.effects
  end

  def test_damage_player_triggers_quake_damage_view_flash
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.armor = 100
    player_state.armor_type = 2
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 10) }

    shift = engine.instance_variable_get(:@damage_cshift)
    assert_equal [200, 100, 100], shift.color
    assert_equal 30.0, shift.percent
    assert_in_delta 1.2, player_state.face_anim_time, 0.0001
  end

  def test_damage_player_applies_quake_damage_view_kick
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 0.0)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) do
      engine.send(:damage_player, 10, inflictor: Quake::Math::Vec3.new(100.0, -100.0, 0.0))
    end
    engine.send(:sync_camera)

    expected = 10.0 * (1.0 / ::Math.sqrt(2.0)) * 0.6
    assert_in_delta expected, camera.pitch, 0.0001
    assert_in_delta expected, camera.roll, 0.0001
  end

  def test_quake_damage_view_kick_decays_over_v_kicktime
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 0.0)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@damage_kick_time, 0.5)
    engine.instance_variable_set(:@damage_kick_roll, 6.0)
    engine.instance_variable_set(:@damage_kick_pitch, 3.0)

    engine.send(:sync_camera)
    assert_in_delta 3.0, camera.pitch, 0.0001
    assert_in_delta 6.0, camera.roll, 0.0001

    engine.send(:update_view_cshifts, 0.25)
    engine.send(:sync_camera)

    assert_in_delta 1.5, camera.pitch, 0.0001
    assert_in_delta 3.0, camera.roll, 0.0001
  end

  def test_sync_camera_adds_quake_view_origin_nudge
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)

    engine.send(:sync_camera)

    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 52.03125), camera.position
  end

  def test_sync_camera_bounds_quake_view_origin_to_player_hull
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player_state = Quake::Game::PlayerState.new
    player_state.view_offset = Quake::Math::Vec3.new(40.0, -40.0, 80.0)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@camera, camera)

    engine.send(:sync_camera)

    assert_equal Quake::Math::Vec3.new(24.0, 6.0, 60.0), camera.position
  end

  def test_sync_camera_smooths_quake_stair_step_up
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 10.0))
    player.on_ground = true
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@view_oldz, 0.0)
    engine.instance_variable_set(:@view_frame_dt, 0.1)

    engine.send(:sync_camera)

    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 30.03125), camera.position

    engine.send(:sync_camera)

    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 32.03125), camera.position
  end

  def test_sync_camera_clamps_quake_stair_step_smoothing_to_twelve_units
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 100.0))
    player.on_ground = true
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@view_oldz, 0.0)
    engine.instance_variable_set(:@view_frame_dt, 0.0)

    engine.send(:sync_camera)

    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 110.03125), camera.position
  end

  def test_sync_camera_applies_quake_idle_sway_when_enabled
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 10.0)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@view_idle_scale, 1.0)
    engine.game_time = 1.0

    engine.send(:sync_camera)

    assert_in_delta 10.0 + ::Math.sin(2.0) * 0.3, camera.yaw, 0.0001
    assert_in_delta ::Math.sin(1.0) * 0.3, camera.pitch, 0.0001
    assert_in_delta ::Math.sin(0.5) * 0.1, camera.roll, 0.0001
  end

  def test_drift_view_pitch_drifts_toward_quake_idealpitch
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    player.instance_variable_set(:@pitch, 20.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@view_idealpitch, 0.0)
    engine.instance_variable_set(:@view_pitch_velocity, 500.0)
    engine.instance_variable_set(:@view_pitch_nodrift, false)
    engine.instance_variable_set(:@view_frame_dt, 0.02)

    engine.send(:drift_view_pitch)

    assert_in_delta 10.0, player.pitch, 0.0001
    assert_in_delta 510.0, engine.instance_variable_get(:@view_pitch_velocity), 0.0001
  end

  def test_sync_camera_stops_pitch_drift_like_quake_mouse_look
    # With +mlook Quake calls V_StopPitchDrift every frame, so the view
    # never auto-centers; mouse look is always active in this port.
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    player.instance_variable_set(:@pitch, 20.0)
    camera = Quake::Camera.new
    engine.game_time = 1.0
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@view_idealpitch, 0.0)
    engine.instance_variable_set(:@view_pitch_velocity, 500.0)
    engine.instance_variable_set(:@view_pitch_nodrift, false)
    engine.instance_variable_set(:@view_frame_dt, 0.02)

    engine.send(:sync_camera)

    assert_in_delta 20.0, player.pitch, 0.0001
    assert_equal true, engine.instance_variable_get(:@view_pitch_nodrift)
  end

  def test_drift_view_pitch_clamps_at_quake_idealpitch
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    player.instance_variable_set(:@pitch, 3.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@view_idealpitch, 0.0)
    engine.instance_variable_set(:@view_pitch_velocity, 500.0)
    engine.instance_variable_set(:@view_pitch_nodrift, false)
    engine.instance_variable_set(:@view_frame_dt, 0.02)

    engine.send(:drift_view_pitch)

    assert_equal 0.0, player.pitch
    assert_equal 0.0, engine.instance_variable_get(:@view_pitch_velocity)
  end

  def test_quake_pitch_drift_starts_after_forward_move_threshold
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_W => true })
    engine.instance_variable_set(:@view_pitch_nodrift, true)
    engine.instance_variable_set(:@view_pitch_velocity, 0.0)
    engine.instance_variable_set(:@view_pitch_driftmove, 0.14)
    engine.instance_variable_set(:@view_frame_dt, 0.02)
    engine.game_time = 1.0

    engine.send(:drift_view_pitch)

    refute engine.instance_variable_get(:@view_pitch_nodrift)
    assert_equal 500.0, engine.instance_variable_get(:@view_pitch_velocity)
    assert_equal 0.0, engine.instance_variable_get(:@view_pitch_driftmove)
  end

  def test_quake_pitch_drift_stops_when_airborne
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = false
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@view_pitch_velocity, 500.0)
    engine.instance_variable_set(:@view_pitch_driftmove, 0.2)

    engine.send(:drift_view_pitch)

    assert_equal 0.0, engine.instance_variable_get(:@view_pitch_velocity)
    assert_equal 0.0, engine.instance_variable_get(:@view_pitch_driftmove)
  end

  def test_sync_camera_applies_quake_movement_view_roll
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 0.0)
    player.velocity = Quake::Math::Vec3.new(0.0, -100.0, 0.0)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, camera)

    engine.send(:sync_camera)

    assert_in_delta 1.0, camera.roll, 0.0001
  end

  def test_quake_movement_view_roll_clamps_at_rollangle
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 0.0)
    player.velocity = Quake::Math::Vec3.new(0.0, 300.0, 0.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)

    assert_in_delta(-2.0, engine.send(:movement_view_roll), 0.0001)
  end

  def test_dead_player_view_roll_matches_quake_dead_view_angle
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 0.0)
    player.velocity = Quake::Math::Vec3.new(0.0, -300.0, 0.0)
    player.instance_variable_set(:@roll, 10.0)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@damage_kick_time, 0.5)
    engine.instance_variable_set(:@damage_kick_roll, 6.0)
    engine.instance_variable_set(:@damage_kick_pitch, 0.0)

    engine.send(:sync_camera)

    assert_equal 80.0, camera.roll
  end

  def test_current_view_blend_includes_quake_damage_cshift
    engine = Quake::Game::Engine.allocate
    engine.game_time = 2.0
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@bonus_cshift_percent, 0.0)
    engine.instance_variable_set(
      :@damage_cshift,
      Quake::Renderer::GLViewBlend::CShift.new(color: [255, 0, 0], percent: 30.0)
    )

    engine.stub(:point_contents, Quake::Physics::CONTENTS_EMPTY) do
      blend = engine.send(:current_view_blend)

      assert_in_delta 1.0, blend[0], 0.0001
      assert_in_delta 0.0, blend[1], 0.0001
      assert_in_delta 0.0, blend[2], 0.0001
      assert_in_delta 30.0 / 255.0, blend[3], 0.0001
    end
  end

  def test_lethal_damage_drops_quake_backpack_with_player_ammo_and_weapon
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)
    player_state.flags |= 512
    player_state.health = 25
    engine.instance_variable_set(:@player_state, player_state)
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player.velocity = Quake::Math::Vec3.new(1.0, 2.0, 5.0)
    player.on_ground = true
    player.instance_variable_set(:@pitch, 18.0)
    player.instance_variable_set(:@roll, -12.0)
    player.instance_variable_set(:@takedamage, 2)
    player.instance_variable_set(:@touch, :player_touch)
    player.instance_variable_set(:@effects, 64)
    engine.instance_variable_set(:@player, player)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 7.0

    engine.stub(:rand, 0.25) { engine.send(:damage_player, 50) }

    backpack = engine.entities.fetch(0)
    assert_equal "item_backpack", backpack.classname
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 6.0), backpack.position
    assert_equal Quake::Math::Vec3.new(-50.0, -50.0, 300.0), backpack.velocity
    assert_equal 256, backpack.flags
    assert_equal 1, backpack.instance_variable_get(:@solid)
    assert_equal 6, backpack.instance_variable_get(:@movetype)
    assert_equal "progs/backpack.mdl", backpack["model"]
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, 0.0), backpack.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 56.0), backpack.instance_variable_get(:@maxs)
    assert_equal :backpack_touch, backpack.instance_variable_get(:@touch)
    assert_equal :sub_remove, backpack.instance_variable_get(:@think)
    assert_equal 127.0, backpack.think_time
    assert_equal 32, backpack.instance_variable_get(:@items)
    assert_equal "Rocket Launcher", backpack.instance_variable_get(:@netname)
    assert_equal 25, backpack.instance_variable_get(:@ammo_shells)
    assert_equal 5, backpack.instance_variable_get(:@ammo_rockets)
    assert_equal "", player_state.current_weapon_model
    assert_equal Quake::Math::Vec3.new(0.0, 0.0, -8.0), player_state.view_offset
    assert_equal 1, player_state.deadflag
    assert_equal 0, player_state.flags & 512
    assert_equal 0, player.instance_variable_get(:@solid)
    assert_equal 6, player.instance_variable_get(:@movetype)
    assert_equal 0.0, player.pitch
    assert_equal 0.0, player.instance_variable_get(:@roll)
    assert_equal 0, player.instance_variable_get(:@takedamage)
    assert_nil player.instance_variable_get(:@touch)
    assert_equal 0, player.instance_variable_get(:@effects)
    assert_equal "progs/player.mdl", player.instance_variable_get(:@model)
    assert_equal 61, player.instance_variable_get(:@frame)
    assert_in_delta 7.1, player.instance_variable_get(:@nextthink)
    refute player.on_ground
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 80.0), player.velocity
    engine.send(:sync_camera)
    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 22.03125), camera.position
    engine.game_time = 7.099
    engine.send(:update_player_death_animation)
    assert_equal 61, player.instance_variable_get(:@frame)
    assert_equal Quake::Game::PlayerState::DEAD_DYING, player_state.deadflag
    (62..69).each do |frame|
      engine.game_time = player.instance_variable_get(:@nextthink)
      engine.send(:update_player_death_animation)
      assert_equal frame, player.instance_variable_get(:@frame)
    end
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_equal(-1, player.instance_variable_get(:@nextthink))

    receiver = Quake::Game::PlayerState.new
    events = engine.item_pickups.check_pickups(backpack.position, receiver, game_time: 8.0)

    assert_equal :backpack, events.fetch(0).fetch(:type)
    assert_includes receiver.weapons_owned, :rocket_launcher
    assert_equal 50, receiver.ammo[:shells]
    assert_equal 5, receiver.ammo[:rockets]
  end

  def test_drop_backpack_uses_quake_weapon_bits_and_netnames
    expected = {
      axe: [4096, "Axe"],
      shotgun: [1, "Shotgun"],
      super_shotgun: [2, "Double-barrelled Shotgun"],
      nailgun: [4, "Nailgun"],
      super_nailgun: [8, "Super Nailgun"],
      grenade_launcher: [16, "Grenade Launcher"],
      rocket_launcher: [32, "Rocket Launcher"],
      lightning_gun: [64, "Thunderbolt"]
    }

    expected.each do |weapon, (items, netname)|
      engine = Quake::Game::Engine.allocate
      player_state = Quake::Game::PlayerState.new
      player_state.ammo[:shells] = 1
      player_state.current_weapon = weapon
      player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
      engine.instance_variable_set(:@player_state, player_state)
      engine.instance_variable_set(:@player, player)
      engine.instance_variable_set(:@entities, [])
      engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
      engine.game_time = 2.0

      engine.stub(:rand, 0.5) { engine.send(:drop_player_backpack) }

      backpack = engine.entities.fetch(0)
      assert_equal items, backpack.instance_variable_get(:@items)
      assert_equal netname, backpack.instance_variable_get(:@netname)
      assert_equal 122.0, backpack.think_time
    end
  end

  def test_player_death_drops_quake_quad_when_world_dq_is_enabled
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    player_state.add_powerup(:quad, game_time: 5.0)
    player_state.health = 25
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    world = Quake::Entity.new("classname" => "worldspawn", "dq" => "1")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [world])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([world]))
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 10.0

    engine.stub(:rand, 0.25) { engine.send(:damage_player, 50) }

    quad = engine.entities.find { |ent| ent.classname == "item_artifact_super_damage" }
    refute_nil quad
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 30.0), quad.position
    assert_equal Quake::Math::Vec3.new(-50.0, -50.0, 300.0), quad.velocity
    assert_equal 256, quad.flags
    assert_equal 1, quad.instance_variable_get(:@solid)
    assert_equal 6, quad.instance_variable_get(:@movetype)
    assert_equal "progs/quaddama.mdl", quad["model"]
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), quad.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), quad.instance_variable_get(:@maxs)
    assert_equal "items/damage.wav", quad.instance_variable_get(:@noise)
    assert_equal 35.0, quad.instance_variable_get(:@cnt)
    assert_equal :q_touch, quad.instance_variable_get(:@touch)
    assert_equal 35.0, quad.think_time
    assert_equal :sub_remove, quad.instance_variable_get(:@think)
    assert_empty player_state.powerup_finished
  end

  def test_player_death_drops_quake_ring_when_world_dr_is_enabled
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    player_state.add_powerup(:ring, game_time: 5.0)
    player_state.health = 25
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(1.0, 2.0, 3.0))
    world = Quake::Entity.new("classname" => "worldspawn", "dr" => "1")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [world])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([world]))
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 10.0

    engine.stub(:rand, 0.25) { engine.send(:damage_player, 50) }

    ring = engine.entities.find { |ent| ent.classname == "item_artifact_invisibility" }
    refute_nil ring
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), ring.position
    assert_equal Quake::Math::Vec3.new(-50.0, -50.0, 300.0), ring.velocity
    assert_equal 256, ring.flags
    assert_equal 1, ring.instance_variable_get(:@solid)
    assert_equal 6, ring.instance_variable_get(:@movetype)
    assert_equal "progs/invisibl.mdl", ring["model"]
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), ring.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), ring.instance_variable_get(:@maxs)
    assert_equal "items/inv1.wav", ring.instance_variable_get(:@noise)
    assert_equal 35.0, ring.instance_variable_get(:@cnt)
    assert_equal :r_touch, ring.instance_variable_get(:@touch)
    assert_equal 35.0, ring.think_time
    assert_empty player_state.powerup_finished
  end

  def test_player_death_does_not_drop_powerups_without_world_flags
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    player_state.add_powerup(:quad, game_time: 5.0)
    player_state.add_powerup(:ring, game_time: 5.0)
    player_state.health = 25
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(1.0, 2.0, 3.0))
    world = Quake::Entity.new("classname" => "worldspawn")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [world])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([world]))
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 10.0

    engine.stub(:rand, 0.25) { engine.send(:damage_player, 50) }

    refute engine.entities.any? { |ent| ent.classname.start_with?("item_artifact_") }
    assert_empty player_state.powerup_finished
  end

  def test_trigger_push_applies_quakec_velocity_scale
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_push",
      "angle" => "90"
    )

    engine.send(:handle_trigger, trigger)

    assert_in_delta 0.0, engine.player.velocity.x
    assert_in_delta 10_000.0, engine.player.velocity.y
    assert_in_delta 0.0, engine.player.velocity.z
    refute engine.player.on_ground
  ensure
    engine&.shutdown
  end

  def test_trigger_push_without_direction_uses_quake_zero_movedir
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.player.velocity = Quake::Math::Vec3.new(1.0, 2.0, 3.0)
    trigger = Quake::Entity.new(
      "classname" => "trigger_push"
    )

    engine.send(:handle_trigger, trigger)

    assert_equal Quake::Math::Vec3::ORIGIN, engine.player.velocity
  ensure
    engine&.shutdown
  end

  def test_trigger_push_uses_quake_inittrigger_movedir
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_push",
      "angles" => "0 90 0"
    )
    trigger.move_dir = Quake::Math::Vec3.new(0.0, 1.0, 0.0)
    trigger.angles = Quake::Math::Vec3::ORIGIN

    engine.send(:handle_trigger, trigger)

    assert_in_delta 0.0, engine.player.velocity.x
    assert_in_delta 10_000.0, engine.player.velocity.y
    assert_in_delta 0.0, engine.player.velocity.z
  ensure
    engine&.shutdown
  end

  def test_trigger_push_spawnflag_removes_once_trigger
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new(
      "classname" => "trigger_push",
      "spawnflags" => "1"
    )

    engine.send(:handle_trigger, trigger)

    assert trigger.instance_variable_get(:@removed)
  ensure
    engine&.shutdown
  end

  def test_trigger_push_does_not_launch_dead_player
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.player_state.health = 0
    trigger = Quake::Entity.new(
      "classname" => "trigger_push",
      "angle" => "90",
      "spawnflags" => "1"
    )

    engine.send(:handle_trigger, trigger)

    assert_equal Quake::Math::Vec3::ORIGIN, engine.player.velocity
    assert trigger.instance_variable_get(:@removed)
  ensure
    engine&.shutdown
  end

  def test_trigger_push_plays_quake_windfly_sound_with_player_cooldown
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    trigger = Quake::Entity.new(
      "classname" => "trigger_push",
      "angle" => "90"
    )
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.send(:push_trigger, trigger)
    engine.game_time = 2.49
    engine.send(:push_trigger, trigger)
    engine.game_time = 2.51
    engine.send(:push_trigger, trigger)

    assert_equal 2, sound_events.trigger_push_players
    assert_in_delta 4.01, player.instance_variable_get(:@fly_sound)
  end

  def test_load_map_applies_spawn_defaults_before_model_cache
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")

    nailgun = engine.entities.find { |ent| ent.classname == "weapon_nailgun" }

    assert engine.entities.none? { |ent| ent.classname == "monster_army" && !ent.removed? }
    assert_equal "progs/g_nail.mdl", nailgun["model"]
    refute engine.instance_variable_get(:@mdl_cache).key?("progs/soldier.mdl")
    assert engine.instance_variable_get(:@mdl_cache).key?("progs/g_nail.mdl")
  ensure
    engine&.shutdown
  end

  def test_quad_attack_sound_matches_quake_throttle
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.send(:fire_weapon)
    engine.game_time = 2.0
    engine.send(:fire_weapon)
    engine.game_time = 2.51
    engine.send(:fire_weapon)

    assert_equal [:quad_attack, :quad_attack], sound_events.player_events
  end

  def test_no_ammo_weapon_switch_matches_quake_prethink_boundary
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    player_state.current_weapon = :rocket_launcher
    player_state.ammo[:rockets] = 0
    player_state.ammo[:shells] = 25
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@attack_finished, 10.0)

    engine.game_time = 10.0
    engine.send(:check_no_ammo_weapon_switch)
    assert_equal :rocket_launcher, player_state.current_weapon

    engine.game_time = 10.01
    engine.send(:check_no_ammo_weapon_switch)
    assert_equal :shotgun, player_state.current_weapon
  end

  def test_no_ammo_weapon_switch_skips_lightning_underwater_like_quake_best_weapon
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 2
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    player_state.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 1)
    player_state.current_weapon = :rocket_launcher
    player_state.ammo[:rockets] = 0
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@attack_finished, 10.0)
    engine.game_time = 10.01

    engine.send(:check_no_ammo_weapon_switch)

    assert_equal :shotgun, player_state.current_weapon
  end

  def test_no_ammo_weapon_switch_skips_dead_player_like_quake_prethink
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    player_state.current_weapon = :rocket_launcher
    player_state.ammo[:rockets] = 0
    player_state.health = 0
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@attack_finished, 10.0)
    engine.game_time = 10.01

    engine.send(:check_no_ammo_weapon_switch)

    assert_equal :rocket_launcher, player_state.current_weapon
  end

  def test_no_ammo_weapon_switch_keeps_quake_axe
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)
    player_state.current_weapon = :axe
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@attack_finished, 10.0)
    engine.game_time = 10.01

    engine.send(:check_no_ammo_weapon_switch)

    assert_equal :axe, player_state.current_weapon
  end

  def test_fire_weapon_skips_dead_player_like_quake_prethink
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 0.0)
    player_state.health = 0
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.game_time = 1.0

    engine.send(:fire_weapon)

    assert_equal 25, player_state.ammo[:shells]
    assert_equal 0.0, engine.instance_variable_get(:@attack_finished)
    assert_empty sound_events.player_events
  end

  def test_fire_weapon_respects_quake_weaponframe_attack_finished_gate
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@attack_finished, 10.0)
    engine.game_time = 9.99

    engine.send(:fire_weapon)

    assert_equal 25, player_state.ammo[:shells]
    assert_equal 10.0, engine.instance_variable_get(:@attack_finished)
    assert_empty sound_events.weapon_sounds

    engine.game_time = 10.0
    engine.send(:fire_weapon)

    assert_equal 24, player_state.ammo[:shells]
    assert_in_delta 10.5, engine.instance_variable_get(:@attack_finished)
    assert_in_delta 11.0, player_state.show_hostile
    assert_equal ["weapons/guncock.wav"], sound_events.weapon_sounds
  end

  def test_fire_weapon_does_not_set_show_hostile_before_quake_attack_gate
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.instance_variable_set(:@attack_finished, 10.0)
    engine.game_time = 9.99

    engine.send(:fire_weapon)

    assert_equal 0.0, player_state.show_hostile
  end

  def test_fire_weapon_keeps_quake_ammo_in_deathmatch_four
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.deathmatch = 4
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.game_time = 10.0

    engine.send(:fire_weapon)

    assert_equal 25, player_state.ammo[:shells]
    assert_in_delta 10.5, engine.instance_variable_get(:@attack_finished)
    assert_equal ["weapons/guncock.wav"], sound_events.weapon_sounds
  end

  def test_fire_weapon_applies_quake_small_weapon_punch
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    camera = Quake::Camera.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.game_time = 1.0

    engine.send(:fire_weapon)
    engine.send(:sync_camera)

    assert_equal Quake::Math::Vec3.new(-2.0, 0.0, 0.0), engine.instance_variable_get(:@weapon_punch_angle)
    assert_equal(-2.0, camera.pitch)
  end

  def test_fire_weapon_applies_quake_big_weapon_punch
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:super_shotgun, ammo_type: :shells, ammo_amount: 2)
    player_state.current_weapon = :super_shotgun
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.game_time = 1.0

    engine.send(:fire_weapon)

    assert_equal Quake::Math::Vec3.new(-4.0, 0.0, 0.0), engine.instance_variable_get(:@weapon_punch_angle)
  end

  # weapons.qc: the axe never touches punchangle, so a residual punch from
  # another weapon keeps decaying instead of snapping to zero
  def test_axe_fire_keeps_quake_residual_weapon_punch
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    player_state.current_weapon = :axe
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.instance_variable_set(:@weapon_punch_angle, Quake::Math::Vec3.new(-1.5, 0.0, 0.0))
    engine.game_time = 1.0

    engine.stub(:fire_axe, nil) { engine.send(:fire_weapon) }

    assert_equal Quake::Math::Vec3.new(-1.5, 0.0, 0.0), engine.instance_variable_get(:@weapon_punch_angle)
  end

  def test_quake_weapon_punch_decays_by_vector_length
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@bonus_cshift_percent, 0.0)
    engine.instance_variable_set(
      :@damage_cshift,
      Quake::Renderer::GLViewBlend::CShift.new(color: [0, 0, 0], percent: 0.0)
    )
    engine.instance_variable_set(:@damage_kick_time, 0.0)
    engine.instance_variable_set(:@weapon_punch_angle, Quake::Math::Vec3.new(-4.0, 3.0, 0.0))

    engine.send(:update_view_cshifts, 0.2)

    punch = engine.instance_variable_get(:@weapon_punch_angle)
    assert_in_delta(-2.4, punch.x, 0.0001)
    assert_in_delta 1.8, punch.y, 0.0001

    engine.send(:update_view_cshifts, 0.3)

    assert_equal Quake::Math::Vec3::ORIGIN, engine.instance_variable_get(:@weapon_punch_angle)
  end

  def test_godmode_player_damage_still_triggers_quake_client_feedback
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN, yaw: 0.0)
    player_state = Quake::Game::PlayerState.new
    player_state.flags |= Quake::Game::PlayerState::FL_GODMODE
    inflictor = Quake::Entity.new("classname" => "rocket", "origin" => "20 0 0")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 3.0

    result = engine.send(:damage_player, 20.0, inflictor: inflictor)

    assert_equal({ take: 0, save: 0, display_take: 20 }, result)
    assert_equal 100, player_state.health
    assert_in_delta 3.2, player_state.face_anim_time
    assert_operator engine.instance_variable_get(:@damage_cshift).percent, :>, 0.0
    assert_in_delta 0.5, engine.instance_variable_get(:@damage_kick_time)
    assert_in_delta 0.0, engine.instance_variable_get(:@damage_kick_roll)
    assert_in_delta 6.0, engine.instance_variable_get(:@damage_kick_pitch)
  end

  def test_powerup_warning_sounds_match_quake_three_second_window
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@ring_idle_sound_finished, 100.0)

    engine.game_time = 27.0
    engine.send(:check_powerup_warnings)
    engine.game_time = 27.01
    engine.send(:check_powerup_warnings)
    engine.game_time = 28.0
    engine.send(:check_powerup_warnings)
    assert_in_delta 28.01, player_state.powerup_warning_time[:quad]
    engine.game_time = 28.02
    engine.send(:check_powerup_warnings)

    assert_equal [:bonus_flash, :quad_expiring, :bonus_flash], sound_events.player_events
    assert_in_delta 29.02, player_state.powerup_warning_time[:quad]
  end

  def test_deathmatch_four_octapower_expiry_restores_quake_resources
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.deathmatch = 4
    engine.game_time = 40.01
    engine.instance_variable_set(:@player_state, player_state)
    player_state.add_powerup(:quad, game_time: 10.0)
    player_state.health = 250
    player_state.armor = 0
    player_state.armor_type = 0
    player_state.ammo[:cells] = 0

    engine.send(:update_player_powerups)

    refute player_state.powerup_finished.key?(:quad)
    assert_equal 100, player_state.health
    assert_equal 1, player_state.armor
    assert_equal 3, player_state.armor_type
    assert_equal 255, player_state.ammo[:cells]
  end

  def test_deathmatch_four_octapower_expiry_waits_until_after_finish_time_like_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.deathmatch = 4
    engine.game_time = 40.0
    engine.instance_variable_set(:@player_state, player_state)
    player_state.add_powerup(:quad, game_time: 10.0)
    player_state.health = 250
    player_state.ammo[:cells] = 0

    engine.send(:update_player_powerups)

    assert_equal 40.0, player_state.powerup_finished[:quad]
    assert_equal 250, player_state.health
    assert_equal 0, player_state.ammo[:cells]
  end

  def test_powerup_warning_sounds_use_quake_powerup_specific_events
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    player_state.add_powerup(:ring, game_time: 0.0)
    player_state.add_powerup(:pentagram, game_time: 0.0)
    player_state.add_powerup(:biosuit, game_time: 0.0)
    player_state.add_powerup(:quad, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@ring_idle_sound_finished, 100.0)
    engine.game_time = 27.01

    engine.send(:check_powerup_warnings)

    assert_equal [
      :bonus_flash,
      :ring_expiring,
      :bonus_flash,
      :pentagram_expiring,
      :bonus_flash,
      :biosuit_expiring,
      :bonus_flash,
      :quad_expiring
    ], sound_events.player_events
  end

  def test_ring_idle_sound_matches_quake_random_interval
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    player_state.add_powerup(:ring, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.5) { engine.send(:check_powerup_warnings) }
    engine.game_time = 3.49
    engine.stub(:rand, 0.0) { engine.send(:check_powerup_warnings) }
    engine.game_time = 3.51
    engine.stub(:rand, 0.0) { engine.send(:check_powerup_warnings) }

    assert_equal [:ring_idle, :ring_idle], sound_events.player_events
  end

  def test_ring_powerup_uses_quake_eyes_model_until_finish_is_cleared
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@model, "progs/player.mdl")
    player.instance_variable_set(:@frame, 12)
    player_state.add_powerup(:ring, game_time: 10.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)

    player_state.update_powerups(40.0)
    engine.send(:update_player_powerup_visual_state)

    assert_equal "progs/eyes.mdl", player.instance_variable_get(:@model)
    assert_equal 0, player.instance_variable_get(:@frame)

    player_state.update_powerups(40.01)
    engine.send(:update_player_powerup_visual_state)

    assert_equal "progs/player.mdl", player.instance_variable_get(:@model)
  end

  def test_quake_ring_expiry_keeps_eyes_model_for_clearing_frame
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@model, "progs/player.mdl")
    player.instance_variable_set(:@frame, 12)
    player_state.add_powerup(:ring, game_time: 10.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.game_time = 40.01

    engine.send(:update_player_powerup_visual_state)
    player_state.update_powerups(40.01)

    assert_equal "progs/eyes.mdl", player.instance_variable_get(:@model)
    assert_equal 0, player.instance_variable_get(:@frame)
    refute player_state.powerup_finished.key?(:ring)
  end

  def test_dead_player_keeps_death_model_during_powerup_visual_update
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state.add_powerup(:ring, game_time: 10.0)
    player_state.health = 0
    player.instance_variable_set(:@model, "progs/h_player.mdl")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)

    engine.send(:update_player_powerup_visual_state)

    assert_equal "progs/h_player.mdl", player.instance_variable_get(:@model)
  end

  def test_jump_sound_matches_quake_ground_jump_release_gate
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.flags |= Quake::Game::PlayerState::FL_JUMPRELEASED
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0
    player.on_ground = true

    engine.send(:play_jump_sounds)
    player.instance_variable_set(:@jump_held, true)
    engine.send(:play_jump_sounds)

    assert_equal [:jump], sound_events.player_events
  end

  def test_swim_jump_sounds_match_quake_one_second_throttle
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.instance_variable_set(:@sound_events, sound_events)
    player.water_level = 2
    engine.game_time = 1.0

    engine.stub(:rand, 0.4) { engine.send(:play_jump_sounds) }
    engine.game_time = 1.99
    engine.stub(:rand, 0.9) { engine.send(:play_jump_sounds) }
    engine.game_time = 2.01
    engine.stub(:rand, 0.9) { engine.send(:play_jump_sounds) }

    assert_equal [:swim1, :swim2], sound_events.player_events
  end

  def test_quake_waterjump_flag_suppresses_jump_and_swim_sounds
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.flags |= Quake::Game::PlayerState::FL_WATERJUMP
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.instance_variable_set(:@sound_events, sound_events)
    player.water_level = 2
    engine.game_time = 1.0

    engine.send(:play_jump_sounds)

    assert_empty sound_events.player_events
  end

  def test_quake_fall_damage_water_landing_uses_water_sound_without_damage
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    player.water_type = Quake::Physics::CONTENTS_WATER
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -400.0)

    engine.send(:apply_fall_damage)

    assert_equal 100, player_state.health
    assert_equal "", player_state.deathtype
    assert_equal [:water_land], sound_events.player_events
    assert_equal 0.0, engine.instance_variable_get(:@jump_flag)
  end

  def test_quake_fall_damage_threshold_sets_falling_deathtype
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -651.0)
    engine.game_time = 1.0

    engine.send(:apply_fall_damage)

    assert_equal 95, player_state.health
    assert_equal "falling", player_state.deathtype
    assert_equal [:land_hurt], sound_events.player_events
  end

  def test_quake_fall_damage_normal_landing_threshold_only_sounds
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.on_ground = true
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@jump_flag, -650.0)

    engine.send(:apply_fall_damage)

    assert_equal 100, player_state.health
    assert_equal "", player_state.deathtype
    assert_equal [:land], sound_events.player_events
  end

  def test_invulnerability_damage_sound_matches_quake_throttle
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    player_state.add_powerup(:pentagram, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.send(:damage_player, 25)
    engine.game_time = 2.99
    engine.send(:damage_player, 25)
    engine.game_time = 3.01
    engine.send(:damage_player, 25)

    assert_equal 100, player_state.health
    assert_equal [:pentagram_protect, :pentagram_protect], sound_events.player_events
  end

  def test_trigger_hurt_player_pain_sound_matches_quake_throttle
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    trigger = Quake::Entity.new("classname" => "trigger_hurt")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:hurt_trigger, trigger) }
    assert_equal 35, player.instance_variable_get(:@frame)
    assert_equal 0, player.instance_variable_get(:@weaponframe)
    assert_in_delta 1.1, player.instance_variable_get(:@pain_nextthink)
    engine.game_time = 1.4
    engine.stub(:rand, 0.9) { engine.send(:hurt_trigger, trigger) }
    engine.game_time = 1.51
    engine.stub(:rand, 0.9) { engine.send(:hurt_trigger, trigger) }

    assert_equal 85, player_state.health
    assert_equal [:pain1, :pain6], sound_events.player_events
  end

  def test_teledeath_player_pain_sound_matches_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    trigger = Quake::Entity.new("classname" => "trigger_hurt")
    teledeath = Quake::Entity.new("classname" => "teledeath")
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) do
      engine.send(:damage_player, 5.0, pain_sound: true, inflictor: trigger, attacker: teledeath)
    end

    assert_equal 95, player_state.health
    assert_equal [:teledeath], sound_events.player_events
  end

  def test_axe_player_pain_sound_matches_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@axhitme, 1)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) do
      engine.send(:damage_player, 5.0, pain_sound: true)
    end

    assert_equal 95, player_state.health
    assert_equal 0, player.instance_variable_get(:@axhitme)
    assert_equal [:axe_body_hit], sound_events.player_events
  end

  def test_throttled_player_pain_clears_quake_axe_hit_flag
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@axhitme, 1)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@pain_sound_finished, 2.0)
    engine.game_time = 1.0

    engine.send(:damage_player, 5.0, pain_sound: true)

    assert_equal 95, player_state.health
    assert_equal 0, player.instance_variable_get(:@axhitme)
    assert_empty sound_events.player_events
  end

  # combat.qc T_Damage: armor can absorb the whole hit (take 0) but th_pain
  # still runs, so the pain animation and PainSound trigger
  def test_armor_absorbed_player_damage_still_triggers_quake_pain_reaction
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.armor = 100
    player_state.armor_type = 3
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 2.0, pain_sound: true) }

    assert_equal 100, player_state.health
    assert_equal 98, player_state.armor
    assert_equal 35, player.instance_variable_get(:@frame)
    assert_equal [:pain1], sound_events.player_events
  end

  # player.qc player_pain: the invisibility ring skips the whole pain
  # reaction (eyes have no pain frames), including PainSound
  def test_ring_powerup_blocks_quake_pain_reaction_sound
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:ring, game_time: 1.0)
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 5.0, pain_sound: true) }

    assert_equal 95, player_state.health
    assert_empty sound_events.player_events
  end

  # player.qc player_pain returns while a weapon animation is running, so
  # neither the pain frames nor PainSound trigger
  def test_active_weaponframe_blocks_quake_pain_reaction_sound
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@weaponframe, 3)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 5.0, pain_sound: true) }

    assert_equal 95, player_state.health
    assert_empty sound_events.player_events
  end

  def test_player_pain_animation_advances_quake_frames
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.current_weapon = :axe
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.game_time = 2.0

    engine.send(:select_player_pain_animation)

    assert_equal 29, player.instance_variable_get(:@frame)
    (30..34).each do |frame|
      engine.game_time = player.instance_variable_get(:@pain_nextthink)
      engine.send(:update_player_pain_animation)
      assert_equal frame, player.instance_variable_get(:@frame)
    end
    engine.game_time = player.instance_variable_get(:@pain_nextthink)
    engine.send(:update_player_pain_animation)
    assert_nil player.instance_variable_get(:@pain_animation_frames)
    assert_nil player.instance_variable_get(:@pain_nextthink)
  end

  def test_player_pain_animation_skips_active_weaponframe_and_invisibility
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.game_time = 4.0

    player.instance_variable_set(:@weaponframe, 3)
    engine.send(:select_player_pain_animation)
    assert_nil player.instance_variable_get(:@pain_animation_frames)

    player.instance_variable_set(:@weaponframe, 0)
    player_state.add_powerup(:ring, game_time: 4.0)
    engine.send(:select_player_pain_animation)
    assert_nil player.instance_variable_get(:@pain_animation_frames)
  end

  def test_trigger_hurt_underwater_uses_quake_water_pain_sound
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 3
    player.water_type = Quake::Physics::CONTENTS_WATER
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    trigger = Quake::Entity.new("classname" => "trigger_hurt")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@entities, [])
    engine.game_time = 1.0

    engine.stub(:rand, 0.6) { engine.send(:hurt_trigger, trigger) }

    assert_equal 95, player_state.health
    assert_equal [:drown1], sound_events.player_events
    spawner = engine.entities.fetch(0)
    assert_equal Quake::Math::Vec3::ORIGIN, spawner.position
    assert_equal Quake::Game::Engine::MOVETYPE_NONE, spawner.instance_variable_get(:@movetype)
    assert_equal Quake::Game::Engine::SOLID_NOT, spawner.instance_variable_get(:@solid)
    assert_equal :death_bubbles_spawn, spawner.instance_variable_get(:@think)
    assert_in_delta 1.1, spawner.think_time, 0.001
    assert_same player, spawner.instance_variable_get(:@owner)
    assert_equal 1, spawner.instance_variable_get(:@bubble_count)
  end

  def test_trigger_hurt_in_lava_uses_quake_burn_pain_without_generic_pain
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 1
    player.water_type = Quake::Physics::CONTENTS_LAVA
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    trigger = Quake::Entity.new("classname" => "trigger_hurt")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.4) { engine.send(:hurt_trigger, trigger) }

    assert_equal 95, player_state.health
    assert_equal [:burn2], sound_events.player_events
  end

  def test_noclip_skips_quake_watermove_environment_effects
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.noclip = true
    player.water_level = 3
    player.water_type = Quake::Physics::CONTENTS_LAVA
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@environment_damage_time, 0.0)
    engine.game_time = 20.0

    engine.send(:apply_environment_damage)

    assert_equal 100, player_state.health
    assert_empty sound_events.player_events
    assert_equal 0.0, engine.instance_variable_get(:@environment_damage_time)
    assert_nil engine.instance_variable_get(:@player_in_water)
  end

  def test_biosuit_does_not_block_quake_drowning_damage
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 3
    player.water_type = Quake::Physics::CONTENTS_WATER
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:biosuit, game_time: 0.0)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@drown_damage, 2.0)
    engine.instance_variable_set(:@drown_pain_finished, 0.0)
    engine.instance_variable_set(:@environment_damage_time, 0.0)
    engine.game_time = 13.0

    engine.stub(:rand, 0.6) { engine.send(:apply_environment_damage) }

    assert_equal 96, player_state.health
    assert_equal 4.0, engine.instance_variable_get(:@drown_damage)
    assert_equal [:drown1, :water_enter], sound_events.player_events
  end

  def test_drowning_damage_wraps_to_quake_ten_after_fifteen
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 3
    player.water_type = Quake::Physics::CONTENTS_WATER
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@drown_damage, 14.0)
    engine.instance_variable_set(:@drown_pain_finished, 0.0)
    engine.game_time = 20.0

    engine.stub(:rand, 0.6) { engine.send(:apply_drowning) }

    assert_equal 10.0, engine.instance_variable_get(:@drown_damage)
    assert_equal 90, player_state.health
    assert_equal [:drown1], sound_events.player_events
    assert_in_delta 21.0, engine.instance_variable_get(:@drown_pain_finished)
  end

  def test_leaving_full_submersion_uses_quake_gasp_thresholds
    cases = {
      9.9 => :gasp_deep,
      10.0 => :gasp,
      18.9 => :gasp,
      19.0 => nil
    }

    cases.each do |air_finished, expected_sound|
      engine = Quake::Game::Engine.allocate
      player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
      player.water_level = 2
      player_state = Quake::Game::PlayerState.new
      sound_events = FakeSoundEvents.new
      engine.instance_variable_set(:@player, player)
      engine.instance_variable_set(:@player_state, player_state)
      engine.instance_variable_set(:@sound_events, sound_events)
      engine.instance_variable_set(:@air_finished, air_finished)
      engine.instance_variable_set(:@drown_damage, 8.0)
      engine.game_time = 10.0

      engine.send(:apply_drowning)

      assert_equal [expected_sound].compact, sound_events.player_events
      assert_in_delta 22.0, engine.instance_variable_get(:@air_finished)
      assert_equal 2.0, engine.instance_variable_get(:@drown_damage)
    end
  end

  def test_biosuit_checkpowerups_refreshes_quake_air_finished
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.game_time = 12.0

    engine.send(:refresh_biosuit_air)

    assert_equal 24.0, engine.instance_variable_get(:@air_finished)
  end

  def test_negative_health_skips_quake_watermove_environment_effects
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.water_level = 3
    player.water_type = Quake::Physics::CONTENTS_SLIME
    player_state = Quake::Game::PlayerState.new
    player_state.health = -5
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@environment_damage_time, 0.0)
    engine.game_time = 20.0

    engine.send(:apply_environment_damage)

    assert_equal(-5, player_state.health)
    assert_empty sound_events.player_events
    assert_equal 0.0, engine.instance_variable_get(:@environment_damage_time)
    assert_nil engine.instance_variable_get(:@player_in_water)
  end

  def test_player_death_sound_matches_quake_selection
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100) }

    assert_equal 0, player_state.health
    assert_equal [:death1], sound_events.player_events
  end

  def test_player_death_sound_reaches_quake_high_random_selection
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.99) { engine.send(:damage_player, 100) }

    assert_equal 0, player_state.health
    assert_equal [:death5], sound_events.player_events
  end

  def test_player_obituary_penalizes_quake_environment_death_frag
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.frags = 3
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100) }

    assert_equal 2, player_state.frags
  end

  def test_player_obituary_awards_quake_player_attacker_frag
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    attacker = Quake::Game::PlayerState.new
    attacker.frags = 4
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: attacker) }

    assert_equal 5, attacker.frags
    assert_equal 0, player_state.frags
  end

  def test_player_obituary_penalizes_quake_self_kill_frag
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.frags = 3
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: player_state) }

    assert_equal 2, player_state.frags
  end

  def test_player_obituary_penalizes_quake_teamplay_two_team_kill
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    attacker = Quake::Game::PlayerState.new
    player_state.instance_variable_set(:@team, "red")
    attacker.instance_variable_set(:@team, "red")
    attacker.frags = 4
    engine.teamplay = 2
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: attacker) }

    assert_equal 3, attacker.frags
    assert_equal 0, player_state.frags
  end

  def test_player_obituary_squish_awards_quake_player_attacker_frag
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    attacker = Quake::Game::PlayerState.new
    attacker.frags = 4
    player_state.deathtype = "squish"
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: attacker) }

    assert_equal 5, attacker.frags
    assert_equal 0, player_state.frags
  end

  def test_player_obituary_squish_penalizes_quake_teammate_for_any_teamplay
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    attacker = Quake::Game::PlayerState.new
    player_state.instance_variable_set(:@team, "red")
    attacker.instance_variable_set(:@team, "red")
    attacker.frags = 4
    player_state.deathtype = "squish"
    engine.teamplay = 1
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: attacker) }

    assert_equal 3, attacker.frags
    assert_equal 0, player_state.frags
  end

  def test_player_obituary_matches_quake_telefrag_frag_cases
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    owner = Quake::Game::PlayerState.new
    owner.frags = 4
    teledeath = Quake::Entity.new("classname" => "teledeath")
    teledeath.instance_variable_set(:@owner, owner)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: teledeath) }

    assert_equal 5, owner.frags
    assert_equal 0, player_state.frags

    player_state = Quake::Game::PlayerState.new
    player_state.frags = 3
    teledeath2 = Quake::Entity.new("classname" => "teledeath2")
    engine.instance_variable_set(:@player_state, player_state)

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: teledeath2) }

    assert_equal 2, player_state.frags
  end

  def test_player_obituary_penalizes_quake_selfwater_frag_before_attacker_credit
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    attacker = Quake::Game::PlayerState.new
    player_state.frags = 3
    attacker.frags = 4
    player_state.deathtype = "selfwater"
    engine.deathmatch = 4
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100, attacker: attacker) }

    assert_equal 2, player_state.frags
    assert_equal 4, attacker.frags
  end

  def test_player_death_animation_high_roll_uses_quake_deathe_sequence
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 10
    player_state.current_weapon = :shotgun
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 3.0

    engine.stub(:rand, 0.99) { engine.send(:damage_player, 10) }

    assert_equal 94, player.instance_variable_get(:@frame)
    assert_equal (94..102).to_a, player.instance_variable_get(:@death_animation_frames)
    assert_in_delta 3.1, player.instance_variable_get(:@nextthink)
    assert_equal Quake::Game::PlayerState::DEAD_DYING, player_state.deadflag
    assert_equal [:death5], sound_events.player_events
  end

  def test_player_death_animation_random_rolls_match_quake_frame_sequences
    sequences = {
      0.00 => (50..60).to_a,
      0.20 => (61..69).to_a,
      0.40 => (70..84).to_a,
      0.55 => (85..93).to_a,
      0.80 => (94..102).to_a
    }

    sequences.each do |roll, frames|
      engine = Quake::Game::Engine.allocate
      player_state = Quake::Game::PlayerState.new
      player_state.health = 1
      player_state.current_weapon = :shotgun
      player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
      engine.instance_variable_set(:@player_state, player_state)
      engine.instance_variable_set(:@player, player)
      engine.game_time = 7.0

      engine.stub(:rand, roll) { engine.send(:select_player_death_animation) }

      assert_equal frames.fetch(0), player.instance_variable_get(:@frame)
      assert_equal frames, player.instance_variable_get(:@death_animation_frames)
      assert_equal 0, player.instance_variable_get(:@death_animation_index)
      assert_in_delta 7.1, player.instance_variable_get(:@nextthink)
    end
  end

  def test_player_death_animation_honors_quake_temp1_cvar_sequence
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 1
    player_state.current_weapon = :shotgun
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.temp1 = 3
    engine.game_time = 9.0

    engine.stub(:rand, proc { raise "temp1 should bypass random death sequence" }) do
      engine.send(:select_player_death_animation)
    end

    assert_equal 70, player.instance_variable_get(:@frame)
    assert_equal (70..84).to_a, player.instance_variable_get(:@death_animation_frames)
    assert_in_delta 9.1, player.instance_variable_get(:@nextthink)
  end

  def test_player_death_animation_temp1_outside_quake_named_sequences_uses_deathe
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.health = 1
    player_state.current_weapon = :shotgun
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.temp1 = 6
    engine.game_time = 10.0

    engine.send(:select_player_death_animation)

    assert_equal 94, player.instance_variable_get(:@frame)
    assert_equal (94..102).to_a, player.instance_variable_get(:@death_animation_frames)
  end

  def test_axe_death_starts_quake_axdeth_sequence
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.current_weapon = :axe
    player_state.health = 10
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 3.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 10) }

    assert_equal "progs/player.mdl", player.instance_variable_get(:@model)
    assert_equal 41, player.instance_variable_get(:@frame)
    assert_in_delta 3.1, player.instance_variable_get(:@nextthink)
    assert_equal Quake::Game::PlayerState::DEAD_DYING, player_state.deadflag
    assert_equal [:death1], sound_events.player_events
  end

  def test_set_suicide_frame_matches_quake_clientkill_state
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@model, "progs/player.mdl")
    player.instance_variable_set(:@solid, 3)
    player.instance_variable_set(:@movetype, 3)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)

    engine.send(:set_suicide_frame)

    assert_equal 60, player.instance_variable_get(:@frame)
    assert_equal 0, player.instance_variable_get(:@solid)
    assert_equal 6, player.instance_variable_get(:@movetype)
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_equal(-1, player.instance_variable_get(:@nextthink))
  end

  def test_set_suicide_frame_ignores_already_gibbed_player_like_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.instance_variable_set(:@model, "progs/h_player.mdl")
    player.instance_variable_set(:@frame, 0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)

    engine.send(:set_suicide_frame)

    assert_equal 0, player.instance_variable_get(:@frame)
    assert_nil player.instance_variable_get(:@walkframe)
    assert_nil player.instance_variable_get(:@weaponframe)
    assert_equal Quake::Game::PlayerState::DEAD_NO, player_state.deadflag
    assert_nil player.instance_variable_get(:@nextthink)
  end

  def test_client_kill_applies_quake_extra_frag_penalty_and_respawns
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.frags = 5
    player_state.health = 80
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0), yaw: 90.0)
    player.instance_variable_set(:@model, "progs/player.mdl")
    player.instance_variable_set(:@solid, 3)
    player.instance_variable_set(:@movetype, 3)
    player.instance_variable_set(:@mins, Quake::Math::Vec3.new(-16.0, -16.0, 0.0))
    player.instance_variable_set(:@maxs, Quake::Math::Vec3.new(16.0, 16.0, 56.0))
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.game_time = 9.0

    engine.send(:client_kill)

    assert_equal 3, player_state.frags
    assert_equal 100, player_state.health
    assert_equal Quake::Game::PlayerState::DEAD_NO, player_state.deadflag
    assert_equal Quake::Math::Vec3.new(100.0, 200.0, 301.0), player.position
    body = engine.entities.find { |ent| ent.classname == "bodyque" }
    refute_nil body
    assert_equal "progs/player.mdl", body["model"]
    assert_equal 60, body.frame
    assert_equal 6, body.instance_variable_get(:@movetype)
  end

  def test_dying_player_skips_quake_normal_movement
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_DYING
    player_state.deathtype = "rocket"
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.velocity = Quake::Math::Vec3.new(100.0, 0.0, 0.0)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_W => true })

    engine.send(:update_player_control, 1.0, [])

    assert_equal Quake::Math::Vec3::ORIGIN, player.position
    assert_equal Quake::Math::Vec3.new(100.0, 0.0, 0.0), player.velocity
    assert_equal "", player_state.deathtype
  end

  def test_zero_view_offset_skips_quake_player_prethink
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.view_offset = Quake::Math::Vec3::ORIGIN
    player_state.deadflag = Quake::Game::PlayerState::DEAD_DEAD
    player_state.deathtype = "rocket"
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.velocity = Quake::Math::Vec3.new(30.0, 40.0, 0.0)
    player.on_ground = true
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, {})
    engine.attack_pressed = false

    engine.send(:update_player_control, 0.1, [])

    assert_equal "rocket", player_state.deathtype
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_equal Quake::Math::Vec3.new(30.0, 40.0, 0.0), player.velocity
  end

  def test_zero_view_offset_skips_quake_player_postthink_powerups
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.view_offset = Quake::Math::Vec3::ORIGIN
    player_state.add_powerup(:quad, game_time: 0.0)
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@enable_render, false)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@item_pickups, Quake::Game::ItemPickups.new([]))
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, {})
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@attack_finished, 0.0)
    engine.game_time = 30.0

    engine.tick(0.1)

    assert_equal 30.0, player_state.powerup_finished[:quad]
    assert_empty sound_events.player_events
  end

  def test_dead_player_think_applies_quake_friction_and_release_gate
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_DEAD
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player.velocity = Quake::Math::Vec3.new(30.0, 40.0, 0.0)
    player.on_ground = true
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.attack_pressed = true

    engine.send(:update_player_control, 0.1, [])

    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_in_delta 18.0, player.velocity.x, 0.001
    assert_in_delta 24.0, player.velocity.y, 0.001

    engine.attack_pressed = false
    engine.instance_variable_set(:@keys, {})
    engine.send(:update_player_control, 0.1, [])

    assert_equal Quake::Game::PlayerState::DEAD_RESPAWNABLE, player_state.deadflag
    assert_in_delta 6.0, player.velocity.x, 0.001
    assert_in_delta 8.0, player.velocity.y, 0.001
  end

  def test_respawnable_player_button_down_resets_quake_spawn_state
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_RESPAWNABLE
    player_state.health = -20
    player_state.armor = 50
    player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 3)
    player_state.weapon_model = ""
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(50.0, 60.0, 70.0), yaw: 90.0)
    player.velocity = Quake::Math::Vec3.new(10.0, 20.0, 30.0)
    player.on_ground = true
    player.water_level = 3
    player.water_type = Quake::Physics::CONTENTS_WATER
    player.instance_variable_set(:@model, "progs/player.mdl")
    player.instance_variable_set(:@model_index, 17)
    player.instance_variable_set(:@colormap, 4)
    player.instance_variable_set(:@frame, 60)
    player.instance_variable_set(:@movetype, 6)
    player.instance_variable_set(:@mins, Quake::Math::Vec3.new(-16.0, -16.0, 0.0))
    player.instance_variable_set(:@maxs, Quake::Math::Vec3.new(16.0, 16.0, 56.0))
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.instance_variable_set(:@player_yaw, 45.0)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.attack_pressed = true
    engine.game_time = 9.0

    engine.send(:update_player_control, 0.1, [])

    assert_equal 100, player_state.health
    assert_equal 0, player_state.armor
    assert_equal :shotgun, player_state.current_weapon
    assert_equal 25, player_state.ammo[:shells]
    assert_equal Quake::Game::PlayerState::DEAD_NO, player_state.deadflag
    assert_equal Quake::Math::Vec3.new(100.0, 200.0, 301.0), player.position
    assert_equal Quake::Math::Vec3::ORIGIN, player.velocity
    refute player.on_ground
    assert_equal 0, player.water_level
    assert_equal Quake::Physics::CONTENTS_EMPTY, player.water_type
    assert_equal 45.0, player.yaw
    assert_equal "progs/player.mdl", player.instance_variable_get(:@model)
    assert_equal 12, player.instance_variable_get(:@frame)
    assert_equal 1, player.instance_variable_get(:@walkframe)
    assert_equal 0, player.instance_variable_get(:@weaponframe)
    assert_equal 3, player.instance_variable_get(:@solid)
    assert_equal 3, player.instance_variable_get(:@movetype)
    assert_equal 2, player.instance_variable_get(:@takedamage)
    assert_equal 0.0, player.instance_variable_get(:@pausetime)
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, -24.0), player.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 32.0), player.instance_variable_get(:@maxs)
    assert_nil player.instance_variable_get(:@nextthink)
    bodies = engine.entities.select { |ent| ent.classname == "bodyque" }
    assert_equal 4, bodies.length
    body = bodies.fetch(0)
    assert_equal Quake::Math::Vec3.new(0.0, 90.0, 0.0), body.angles
    assert_equal "progs/player.mdl", body["model"]
    assert_equal 17, body.model_index
    assert_equal 60, body.frame
    assert_equal 4, body.instance_variable_get(:@colormap)
    assert_equal 6, body.instance_variable_get(:@movetype)
    assert_in_delta 4.6548, body.velocity.x, 0.001
    assert_in_delta 9.3096, body.velocity.y, 0.001
    assert_in_delta 13.9643, body.velocity.z, 0.001
    assert_equal 0, body.flags
    assert_equal Quake::Math::Vec3.new(50.0, 60.0, 70.0), body.position
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, 0.0), body.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 56.0), body.instance_variable_get(:@maxs)
    assert_equal 9.0, engine.instance_variable_get(:@attack_finished)
    refute engine.instance_variable_get(:@attack_pressed)
    refute engine.keys.key?(SDL::SCANCODE_SPACE)
  end

  def test_deathmatch_four_respawn_applies_quake_spawn_parms
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_RESPAWNABLE
    player_state.health = -20
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(50.0, 60.0, 70.0), yaw: 90.0)
    engine.deathmatch = 4
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.instance_variable_set(:@player_yaw, 45.0)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.attack_pressed = true
    engine.game_time = 9.0

    engine.send(:update_player_control, 0.1, [])

    assert_equal 250, player_state.health
    assert_equal 200, player_state.armor
    assert_equal 3, player_state.armor_type
    assert_equal({ shells: 255, nails: 255, rockets: 255, cells: 255 }, player_state.ammo)
    %i[nailgun super_nailgun super_shotgun rocket_launcher lightning_gun].each do |weapon|
      assert_includes player_state.weapons_owned, weapon
    end
    refute_includes player_state.weapons_owned, :grenade_launcher
    assert_equal :shotgun, player_state.current_weapon
    assert_equal 12.0, player_state.powerup_finished[:pentagram]
  end

  def test_respawn_sets_quake_fixangle_for_forced_spawn_yaw
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_RESPAWNABLE
    player_state.health = -20
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(50.0, 60.0, 70.0), yaw: 90.0)
    player.instance_variable_set(:@fixangle, false)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.instance_variable_set(:@player_yaw, 45.0)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.attack_pressed = true
    engine.game_time = 9.0

    engine.send(:update_player_control, 0.1, [])

    assert_in_delta 45.0, player.yaw
    assert player.instance_variable_get(:@fixangle)
  end

  def test_respawn_spawns_quake_teleport_fog_before_spawn_teledeath
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_RESPAWNABLE
    player_state.health = -20
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(50.0, 60.0, 70.0))
    particles = FakeParticles.new
    victim = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 200 328",
      "health" => "30"
    )
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [victim])
    engine.instance_variable_set(:@particles, particles)
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.instance_variable_set(:@player_yaw, 90.0)
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.attack_pressed = true
    engine.game_time = 9.0

    engine.send(:update_player_control, 0.1, [])

    assert_equal [Quake::Math::Vec3.new(100.0, 220.0, 301.0)], particles.teleport_splashes
    fog = engine.entities.find { |ent| ent.classname == "teleport_fog" }
    refute_nil fog
    assert_equal Quake::Math::Vec3.new(100.0, 220.0, 301.0), fog.position
    assert_in_delta 9.2, fog.think_time
    assert victim.removed?
  end

  def test_deathmatch_four_axe_mode_skips_quake_weapon_and_ammo_spawn_grant
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.deathmatch = 4
    engine.axe = 1
    engine.game_time = 4.0
    engine.instance_variable_set(:@player_state, player_state)

    engine.send(:apply_deathmatch_spawn_parms)

    assert_equal 250, player_state.health
    assert_equal 200, player_state.armor
    assert_equal 3, player_state.armor_type
    assert_equal({ shells: 0, nails: 0, rockets: 0, cells: 0 }, player_state.ammo)
    assert_equal Set[:axe, :shotgun], player_state.weapons_owned
    assert_equal 7.0, player_state.powerup_finished[:pentagram]
  end

  def test_deathmatch_four_worldspawn_axe_key_skips_quake_weapon_and_ammo_spawn_grant
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.deathmatch = 4
    engine.axe = 0
    engine.game_time = 4.0
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@entities, [Quake::Entity.new("classname" => "worldspawn", "axe" => "1")])

    engine.send(:apply_deathmatch_spawn_parms)

    assert_equal 250, player_state.health
    assert_equal({ shells: 0, nails: 0, rockets: 0, cells: 0 }, player_state.ammo)
    assert_equal Set[:axe, :shotgun], player_state.weapons_owned
  end

  def test_putclientinserver_applies_quake_worldspawn_rj_modifier
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    engine.rj = 1.0
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [Quake::Entity.new("classname" => "worldspawn", "rj" => "2.5")])

    engine.send(:apply_put_client_in_server_spawn_effects)

    assert_equal 2.5, engine.rj
  end

  def test_respawn_applies_quake_spawn_telefrag_damage
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_RESPAWNABLE
    player_state.health = -20
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(50.0, 60.0, 70.0))
    victim = Quake::Entity.new(
      "classname" => "monster_army",
      "origin" => "100 200 328",
      "health" => "30"
    )
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [victim])
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.attack_pressed = true
    engine.game_time = 9.0

    engine.send(:update_player_control, 0.1, [])

    assert victim.removed?
    assert_equal(-99.0, victim.health)
    assert_equal "teledeath", victim.instance_variable_get(:@enemy).classname
    assert_same player_state, victim.instance_variable_get(:@enemy).instance_variable_get(:@owner)
    assert_equal 100, player_state.health
    assert_equal Quake::Game::PlayerState::DEAD_NO, player_state.deadflag
  end

  def test_deathmatch_four_spawn_telefrag_runs_before_spawn_invulnerability_like_quake
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player_state.deadflag = Quake::Game::PlayerState::DEAD_RESPAWNABLE
    player_state.health = -20
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(50.0, 60.0, 70.0))
    occupant = Quake::Entity.new(
      "classname" => "player",
      "origin" => "100 200 328",
      "health" => "100",
      "takedamage" => "2",
      "invincible_finished" => "20"
    )
    engine.deathmatch = 4
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@entities, [occupant])
    engine.instance_variable_set(:@player_start, Quake::Math::Vec3.new(100.0, 200.0, 300.0))
    engine.instance_variable_set(:@keys, { SDL::SCANCODE_SPACE => true })
    engine.attack_pressed = true
    engine.game_time = 9.0

    engine.send(:update_player_control, 0.1, [])

    assert_equal "teledeath2", player_state.deathtype
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    refute player_state.powerup_finished.key?(:pentagram)
    assert_equal 20.0, occupant.invincible_finished
    refute occupant.removed?
  end

  def test_putclientinserver_spawn_effects_run_quake_teledeath_before_deathmatch_grants
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(100.0, 200.0, 301.0))
    occupant = Quake::Entity.new(
      "classname" => "player",
      "origin" => "100 200 328",
      "health" => "100",
      "takedamage" => "2",
      "invincible_finished" => "20"
    )
    engine.deathmatch = 4
    engine.game_time = 9.0
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_yaw, 90.0)
    engine.instance_variable_set(:@entities, [occupant])
    engine.instance_variable_set(:@particles, FakeParticles.new)

    engine.send(:apply_put_client_in_server_spawn_effects)

    fog = engine.entities.find { |ent| ent.classname == "teleport_fog" }
    refute_nil fog
    assert_equal Quake::Math::Vec3.new(100.0, 220.0, 301.0), fog.position
    assert_equal "teledeath2", player_state.deathtype
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    refute player_state.powerup_finished.key?(:pentagram)
    refute occupant.removed?
    assert_equal 20.0, occupant.invincible_finished
  end

  def test_deathmatch_five_respawn_applies_quake_spawn_parms
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.deathmatch = 5
    engine.game_time = 4.0
    engine.instance_variable_set(:@player_state, player_state)

    engine.send(:apply_deathmatch_spawn_parms)

    assert_equal 200, player_state.health
    assert_equal 200, player_state.armor
    assert_equal 3, player_state.armor_type
    assert_equal({ shells: 30, nails: 80, rockets: 10, cells: 30 }, player_state.ammo)
    %i[nailgun super_nailgun super_shotgun rocket_launcher grenade_launcher lightning_gun].each do |weapon|
      assert_includes player_state.weapons_owned, weapon
    end
    assert_equal 7.0, player_state.powerup_finished[:pentagram]
  end

  def test_killing_trigger_hurt_plays_death_sound_without_pain_sound
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    trigger = Quake::Entity.new("classname" => "trigger_hurt", "dmg" => "100")
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:hurt_trigger, trigger) }

    assert_equal 0, player_state.health
    assert_equal [:death1], sound_events.player_events
  end

  def test_player_water_death_sound_takes_priority_over_normal_death
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player.water_level = 3
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.instance_variable_set(:@entities, [])
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 100) }

    assert_equal 0, player_state.health
    assert_equal [:water_death], sound_events.player_events
    spawner = engine.entities.fetch(0)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 30.0), spawner.position
    assert_equal Quake::Game::Engine::MOVETYPE_NONE, spawner.instance_variable_get(:@movetype)
    assert_equal Quake::Game::Engine::SOLID_NOT, spawner.instance_variable_get(:@solid)
    assert_equal :death_bubbles_spawn, spawner.instance_variable_get(:@think)
    assert_in_delta 1.1, spawner.think_time, 0.001
    assert_equal 0, spawner.instance_variable_get(:@air_finished)
    assert_same player, spawner.instance_variable_get(:@owner)
    assert_equal 5, spawner.instance_variable_get(:@bubble_count)
  end

  def test_water_death_bubble_spawner_emits_quake_bubbles
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player.water_level = 3
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@sound_events, FakeSoundEvents.new)
    engine.instance_variable_set(:@entities, [])
    engine.game_time = 1.0

    engine.send(:damage_player, 100)
    engine.game_time = 1.1
    engine.send(:update_temporary_entities)

    spawner = engine.entities.find { |ent| ent.instance_variable_get(:@think) == :death_bubbles_spawn }
    bubble = engine.entities.find { |ent| ent.classname == "bubble" }
    refute_nil spawner
    refute_nil bubble
    assert_equal 1, spawner.instance_variable_get(:@air_finished)
    assert_in_delta 1.2, spawner.think_time, 0.001
    assert_equal "progs/s_bubble.spr", bubble["model"]
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 54.0), bubble.position
    assert_equal Quake::Game::Engine::MOVETYPE_NOCLIP, bubble.instance_variable_get(:@movetype)
    assert_equal Quake::Game::Engine::SOLID_NOT, bubble.instance_variable_get(:@solid)
    assert_equal Quake::Math::Vec3.new(0.0, 0.0, 15.0), bubble.velocity
    assert_equal :bubble_bob, bubble.instance_variable_get(:@think)
    assert_nil bubble.instance_variable_get(:@touch)
    assert_in_delta 1.6, bubble.think_time, 0.001
    assert_equal 0, bubble.frame
    assert_equal 0, bubble.instance_variable_get(:@cnt)
    assert_equal 3, bubble.instance_variable_get(:@waterlevel)
    assert_equal Quake::Math::Vec3.new(-8.0, -8.0, -8.0), bubble.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(8.0, 8.0, 8.0), bubble.instance_variable_get(:@maxs)

    [1.2001, 1.3001, 1.4001, 1.5001, 1.6001].each do |time|
      engine.game_time = time
      engine.send(:update_temporary_entities)
    end

    assert spawner.removed?
    assert_equal 5, engine.entities.count { |ent| ent.classname == "bubble" }
  end

  def test_bubble_bob_splits_on_quake_count
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@entities, [])
    engine.game_time = 2.0
    bubble = engine.send(
      :spawn_bubble,
      origin: Quake::Math::Vec3.new(1.0, 2.0, 3.0),
      velocity: Quake::Math::Vec3.new(0.0, 0.0, 15.0),
      frame: 0,
      cnt: 0,
      waterlevel: 3
    )

    [2.5, 3.0, 3.5, 4.0].each do |time|
      engine.game_time = time
      engine.stub(:rand, 0.5) { engine.send(:update_temporary_entities) }
    end

    split = engine.entities.find { |ent| ent.classname == "bubble" && !ent.equal?(bubble) }
    refute_nil split
    refute bubble.removed?
    assert_equal 1, bubble.frame
    assert_equal 10, bubble.instance_variable_get(:@cnt)
    assert_equal :bubble_remove, bubble.instance_variable_get(:@touch)
    assert_equal 1, split.frame
    assert_equal 10, split.instance_variable_get(:@cnt)
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), split.position
    assert_equal Quake::Game::Engine::MOVETYPE_NOCLIP, split.instance_variable_get(:@movetype)
    assert_equal Quake::Game::Engine::SOLID_NOT, split.instance_variable_get(:@solid)
    assert_equal :bubble_bob, split.instance_variable_get(:@think)
    assert_equal :bubble_remove, split.instance_variable_get(:@touch)
    assert_equal 3, split.instance_variable_get(:@waterlevel)
    assert_in_delta 4.5, split.think_time, 0.001
  end

  def test_bubble_bob_removes_original_when_split_outside_full_water_like_quake
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@entities, [])
    engine.game_time = 2.0
    bubble = engine.send(
      :spawn_bubble,
      origin: Quake::Math::Vec3.new(1.0, 2.0, 3.0),
      velocity: Quake::Math::Vec3.new(0.0, 0.0, 15.0),
      frame: 0,
      cnt: 3,
      waterlevel: 2
    )

    engine.game_time = 2.5
    engine.stub(:rand, 0.5) { engine.send(:update_temporary_entities) }

    split = engine.entities.find { |ent| ent.classname == "bubble" && !ent.equal?(bubble) }
    refute_nil split
    assert bubble.removed?
    assert_equal 1, bubble.frame
    assert_equal 10, bubble.instance_variable_get(:@cnt)
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), split.position
    assert_equal 1, split.frame
    assert_equal 10, split.instance_variable_get(:@cnt)
    assert_equal 2, split.instance_variable_get(:@waterlevel)
  end

  def test_player_gib_sound_matches_quake_overkill_threshold
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player.water_level = 3
    player.velocity = Quake::Math::Vec3.new(1.0, 2.0, 5.0)
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    camera = Quake::Camera.new
    engine.instance_variable_set(:@camera, camera)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.6) { engine.send(:damage_player, 141) }

    assert_equal(-41, player_state.health)
    assert_equal Quake::Game::PlayerState::DEAD_DEAD, player_state.deadflag
    assert_equal Quake::Game::PlayerState::GIB_VIEW_OFFSET, player_state.view_offset
    assert_equal 0, player.instance_variable_get(:@solid)
    assert_equal 10, player.instance_variable_get(:@movetype)
    assert_equal 0, player.instance_variable_get(:@takedamage)
    assert_equal "progs/h_player.mdl", player.instance_variable_get(:@model)
    assert_equal 0, player.instance_variable_get(:@frame)
    assert_equal(-1, player.instance_variable_get(:@nextthink))
    assert_equal Quake::Math::Vec3.new(-16.0, -16.0, 0.0), player.instance_variable_get(:@mins)
    assert_equal Quake::Math::Vec3.new(16.0, 16.0, 56.0), player.instance_variable_get(:@maxs)
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 6.0), player.position
    assert_in_delta 14.0, player.velocity.x, 0.001
    assert_in_delta 14.0, player.velocity.y, 0.001
    assert_in_delta 182.0, player.velocity.z, 0.001
    avelocity = player.instance_variable_get(:@avelocity)
    assert_in_delta 0.0, avelocity.x, 0.001
    assert_in_delta 120.0, avelocity.y, 0.001
    assert_in_delta 0.0, avelocity.z, 0.001
    engine.send(:sync_camera)
    assert_equal Quake::Math::Vec3.new(10.03125, 20.03125, 14.03125), camera.position
    gibs = engine.entities
    assert_equal ["progs/gib1.mdl", "progs/gib2.mdl", "progs/gib3.mdl"], gibs.map { |gib| gib["model"] }
    gibs.each do |gib|
      assert_equal "", gib.classname
      assert_equal Quake::Math::Vec3.new(10.0, 20.0, 6.0), gib.position
      assert_equal Quake::Math::Vec3::ORIGIN, gib.instance_variable_get(:@mins)
      assert_equal Quake::Math::Vec3::ORIGIN, gib.instance_variable_get(:@maxs)
      assert_in_delta 14.0, gib.velocity.x, 0.001
      assert_in_delta 14.0, gib.velocity.y, 0.001
      assert_in_delta 182.0, gib.velocity.z, 0.001
      assert_equal 10, gib.instance_variable_get(:@movetype)
      assert_equal 0, gib.instance_variable_get(:@solid)
      assert_equal Quake::Math::Vec3.new(360.0, 360.0, 360.0), gib.instance_variable_get(:@avelocity)
      assert_equal :sub_remove, gib.instance_variable_get(:@think)
      assert_in_delta 17.0, gib.think_time
      assert_equal 0, gib.frame
      assert_equal 0, gib.flags
    end
    engine.game_time = 16.999
    engine.send(:update_temporary_entities)
    assert gibs.none?(&:removed?)
    engine.game_time = 17.0
    engine.send(:update_temporary_entities)
    assert gibs.all?(&:removed?)
    assert_equal [:udeath], sound_events.player_events
  end

  def test_player_gib_sound_uses_quake_teledeath_attacker_classname
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3.new(10.0, 20.0, 30.0))
    player_state = Quake::Game::PlayerState.new
    sound_events = FakeSoundEvents.new
    teledeath = Quake::Entity.new("classname" => "teledeath")
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.game_time = 1.0

    engine.stub(:rand, 0.0) { engine.send(:damage_player, 141, inflictor: teledeath) }

    assert_equal(-41, player_state.health)
    assert_equal "", player_state.deathtype
    assert_equal [:teledeath], sound_events.player_events
  end

  def test_gib_velocity_uses_quake_moving_damage_inflictor_branch
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    inflictor = Struct.new(:position, :velocity).new(
      Quake::Math::Vec3.new(10.0, 0.0, 0.0),
      Quake::Math::Vec3.new(100.0, 20.0, 0.0)
    )
    engine.instance_variable_set(:@player, player)
    random_values = [0.25, 0.75, 0.5]

    velocity = engine.stub(:rand, proc { random_values.shift }) do
      engine.send(:gib_velocity_for_damage, -60, inflictor: inflictor)
    end

    assert_equal Quake::Math::Vec3.new(250.0, 20.0, 320.0), velocity
    assert_empty random_values
  end

  def test_player_gib_death_uses_moving_damage_inflictor_velocity
    engine = Quake::Game::Engine.allocate
    player = Quake::Physics::Player.new(position: Quake::Math::Vec3::ORIGIN)
    player_state = Quake::Game::PlayerState.new
    player_state.ammo.each_key { |type| player_state.ammo[type] = 0 }
    inflictor = Struct.new(:position, :velocity).new(
      Quake::Math::Vec3.new(10.0, 0.0, 0.0),
      Quake::Math::Vec3.new(100.0, 20.0, 0.0)
    )
    engine.instance_variable_set(:@player, player)
    engine.instance_variable_set(:@player_state, player_state)
    engine.instance_variable_set(:@entities, [])
    random_values = [0.5, 0.25, 0.75, 0.5] + Array.new(30, 0.5)

    engine.stub(:rand, proc { random_values.shift }) do
      engine.send(:damage_player, 160, inflictor: inflictor)
    end

    assert_equal(-60, player_state.health)
    assert_equal Quake::Math::Vec3.new(250.0, 20.0, 320.0), player.velocity
  end

  private

  def build_engine
    pak_path = File.join(__dir__, "../../data/id1/pak0.pak")
    return nil unless File.exist?(pak_path)

    Quake::Game::Engine.new(
      pak_path: pak_path,
      window: FakeWindow.new,
      enable_sound: false,
      enable_render: false
    )
  end

  def render_engine_with_viewmodel
    engine = Quake::Game::Engine.allocate
    player_state = Quake::Game::PlayerState.new
    engine.instance_variable_set(:@world_renderer, FakeWorldRenderer.new)
    engine.instance_variable_set(:@brush_renderer, FakeBrushRenderer.new)
    engine.instance_variable_set(:@item_pickups, FakeItemPickups.new)
    engine.instance_variable_set(:@entities, [])
    engine.instance_variable_set(:@mdl_renderers, {})
    engine.instance_variable_set(:@mdl_cache, {})
    engine.instance_variable_set(:@camera, Quake::Camera.new)
    engine.instance_variable_set(:@window, FakeWindow.new)
    engine.instance_variable_set(:@game_time, 1.0)
    engine.instance_variable_set(:@projectiles, [])
    engine.instance_variable_set(:@viewmodel, FakeViewmodel.new)
    engine.instance_variable_set(:@hud, nil)
    engine.instance_variable_set(:@player_state, player_state)
    engine
  end

  def light_point_level(styles: [0, 255, 255, 255])
    Quake::Bsp::Level.new(
      vertices: [],
      edges: [],
      faces: [
        Quake::Bsp::Face.new(
          plane_index: 0,
          side: 0,
          first_edge: 0,
          num_edges: 0,
          texinfo_index: 0,
          styles: styles,
          light_offset: 0,
          flags: 0,
          texture_mins: [0, 0],
          extents: [16, 16]
        )
      ],
      surfedges: [],
      planes: [
        Quake::Bsp::Plane.new(
          normal: Quake::Math::Vec3.new(0.0, 0.0, 1.0),
          dist: 0.0,
          type: 0
        )
      ],
      nodes: [
        Quake::Bsp::Node.new(
          plane_index: 0,
          children: [-1, -1],
          mins: Quake::Math::Vec3::ORIGIN,
          maxs: Quake::Math::Vec3::ORIGIN,
          first_face: 0,
          num_faces: 1
        )
      ],
      leafs: [],
      clipnodes: [],
      texinfo: [
        Quake::Bsp::TexInfo.new(
          s_vec: Quake::Math::Vec3.new(1.0, 0.0, 0.0),
          s_offset: 0.0,
          t_vec: Quake::Math::Vec3.new(0.0, 1.0, 0.0),
          t_offset: 0.0,
          miptex_index: 0,
          flags: 0
        )
      ],
      models: [],
      marksurfaces: [],
      entities: [],
      visibility: "",
      lighting: [64, 128, 192, 255].pack("C*"),
      textures: []
    )
  end

  class FakeWindow
    attr_reader :width, :height

    def initialize
      @width = 320
      @height = 200
    end

    def aspect_ratio = @width.to_f / @height
  end

  class FakeWorldRenderer
    attr_reader :camera_pitches

    def initialize
      @camera_pitches = []
    end

    def render(camera, _aspect_ratio, time: 0.0)
      @camera_pitches << camera.pitch
    end

    def render_water(alpha: 1.0); end
  end

  class FakeBrushRenderer
    def render(_entities, view_origin: nil, time: 0.0, frustum: nil); end
  end

  class FakeItemPickups
    def initialize(picked_up: false)
      @picked_up = picked_up
    end

    def picked_up?(_entity) = @picked_up
  end

  class FakeAliasRenderer
    attr_reader :calls

    def initialize
      @calls = []
    end

    def random_sync?
      false
    end

    def render(**kwargs)
      @calls << kwargs
    end
  end

  class FakeViewmodel
    attr_reader :visible_calls, :camera_pitches, :camera_positions, :camera_yaws
    attr_reader :ambient_lights, :shade_lights
    attr_reader :bob

    def initialize
      @visible_calls = []
      @camera_pitches = []
      @camera_positions = []
      @camera_yaws = []
      @ambient_lights = []
      @shade_lights = []
      @bob = 0.0
    end

    def render(camera, _aspect, visible:, ambient_light: nil, shade_light: nil)
      @visible_calls << visible
      @camera_pitches << camera.pitch
      @camera_positions << camera.position
      @camera_yaws << camera.yaw
      @ambient_lights << ambient_light
      @shade_lights << shade_light
    end
  end

  class OrderedViewBlend
    attr_reader :blends

    def initialize(log)
      @log = log
      @blends = []
    end

    def render(blend)
      @log << :view_blend
      @blends << blend
    end
  end

  class OrderedHud
    def initialize(log)
      @log = log
    end

    def render(_player_state, time: nil, stats: nil)
      @log << :hud
    end
  end

  class FakeSoundEvents
    attr_reader :ambient_entities, :trigger_push_players, :player_events, :teleport_fog_sounds,
                :weapon_sounds, :pickup_sounds

    def initialize
      @ambient_entities = []
      @trigger_push_players = 0
      @player_events = []
      @teleport_fog_sounds = []
      @weapon_sounds = []
      @pickup_sounds = []
    end

    def on_ambient_entity(entity)
      @ambient_entities << entity
    end

    def on_trigger_push_player
      @trigger_push_players += 1
    end

    def on_player(event)
      @player_events << event
    end

    def on_pickup(event)
      @pickup_sounds << event[:sound]
    end

    def on_teleport_fog(sound)
      @teleport_fog_sounds << sound
    end

    def on_weapon_fire(event)
      @weapon_sounds << event.sound
    end
  end

  class FakeParticles
    attr_reader :teleport_splashes, :entity_particle_calls

    def initialize
      @teleport_splashes = []
      @entity_particle_calls = []
    end

    def teleport_splash(pos)
      @teleport_splashes << pos
    end

    def entity_particles(position, time:)
      @entity_particle_calls << { position: position, time: time }
    end

    def render(camera: nil)
      @render_camera = camera
    end
  end

  class RecordingBrushGame
    attr_reader :touched, :used

    def touch_trigger(trigger, activator:)
      @touched = [trigger, activator]
    end

    def use_targets(source, activator:)
      @used = [source, activator]
    end
  end

  class OrderedSoundEvents
    def initialize(log)
      @log = log
    end

    def on_pickup(_event)
      @log << :pickup
    end

    def on_player(event)
      @log << event
    end
  end

  class OrderedBrushGame
    def initialize(log, target)
      @log = log
      @target = target
    end

    def update(*, **); end

    def check_triggers(*, **); end

    def snap_to_platform(*, **); end

    def use_targets(source, activator:)
      @log << :targets
      source.instance_variable_set(:@ordered_activator, activator)
      @target.instance_variable_set(:@triggered, true)
    end
  end
end
