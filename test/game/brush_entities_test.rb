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
    assert_equal 4, button.instance_variable_get(:@solid)
    assert_equal 7, button.instance_variable_get(:@movetype)
    assert_equal :button_blocked, button.instance_variable_get(:@blocked)
    assert_equal :button_use, button.instance_variable_get(:@use)
    assert_equal :button_touch, button.instance_variable_get(:@touch)
    assert_vec3 Vec3.new(60.0, 0.0, 0.0), button.instance_variable_get(:@open_pos)
  end

  def test_button_setmovedir_clears_quake_angles_after_spawn
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "90"
    )

    Quake::Game::BrushEntities.new([button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_vec3 Vec3.new(0.0, 1.0, 0.0), button.move_dir
    assert_equal 0.0, button.angle
    assert_equal Vec3::ORIGIN, button.angles
    assert_vec3 Vec3.new(0.0, 12.0, 0.0), button.instance_variable_get(:@open_pos)
  end

  def test_shootable_button_sets_quake_damageable_state
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "10"
    )

    Quake::Game::BrushEntities.new([button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal 10.0, button.instance_variable_get(:@max_health)
    assert_equal 1, button.instance_variable_get(:@takedamage)
    assert_equal :button_killed, button.instance_variable_get(:@th_die)
    assert_nil button.instance_variable_get(:@touch)
  end

  def test_button_uses_quake_sounds_key_for_noise
    default_button = entity("classname" => "func_button", "model" => "*1")
    wood_button = entity("classname" => "func_button", "model" => "*2", "sounds" => "1")
    metal_button = entity("classname" => "func_button", "model" => "*3", "sounds" => "2")
    inout_button = entity("classname" => "func_button", "model" => "*4", "sounds" => "3")
    Quake::Game::BrushEntities.new(
      [default_button, wood_button, metal_button, inout_button],
      level_with_models(4, size: Vec3.new(64.0, 16.0, 16.0)),
      {}
    )

    assert_equal "buttons/airbut1.wav", default_button.instance_variable_get(:@noise)
    assert_equal "buttons/switch21.wav", wood_button.instance_variable_get(:@noise)
    assert_equal "buttons/switch02.wav", metal_button.instance_variable_get(:@noise)
    assert_equal "buttons/switch04.wav", inout_button.instance_variable_get(:@noise)
  end

  def test_button_touch_plays_quake_selected_noise_when_fired
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "sounds" => "2"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0))
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0))

    assert_equal ["buttons/switch02.wav"], sound_events.trigger_sounds
  end

  def test_button_fires_targets_after_reaching_pressed_position
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "target" => "door1",
      "angle" => "0",
      "speed" => "60"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [button, door], level_with_models(2, size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([button, door])
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0))
    refute door.instance_variable_get(:@triggered)

    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0))

    assert_equal :opening, door.state
    assert_equal :open, button.state
    assert_equal 1, button.frame
  end

  def test_button_short_move_holds_then_snaps_like_quake_sub_calcmove
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "0",
      "speed" => "100"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(5.0, 16.0, 16.0)), {}
    )

    button.instance_variable_set(:@triggered, true)
    brush.update(0.0, Vec3::ORIGIN)
    brush.update(0.05, Vec3::ORIGIN)

    # subs.qc SUB_CalcMove: traveltime < 0.1 keeps velocity zero and
    # SUB_CalcMoveDone snaps the mover to the destination at ltime + 0.1
    assert_equal :opening, button.state
    assert_vec3 Vec3::ORIGIN, button.position

    brush.update(0.05, Vec3::ORIGIN)

    assert_equal :open, button.state
    assert_vec3 Vec3.new(1.0, 0.0, 0.0), button.position
  end

  def test_button_same_origin_move_uses_quake_sub_calcmove_done_delay
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "0"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(4.0, 16.0, 16.0)), {}
    )

    button.instance_variable_set(:@triggered, true)
    brush.update(0.0, Vec3::ORIGIN)
    brush.update(0.099, Vec3::ORIGIN)

    assert_equal :opening, button.state
    assert_equal 0.0, button.instance_variable_get(:@move_fraction)

    brush.update(0.001, Vec3::ORIGIN)

    assert_equal :open, button.state
    assert_vec3 Vec3::ORIGIN, button.position
  end

  def test_button_touch_uses_quake_player_activator_for_targets
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "target" => "button_message",
      "angle" => "0",
      "speed" => "60"
    )
    message = entity(
      "classname" => "trigger_relay",
      "targetname" => "button_message",
      "message" => "Button pressed"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [button, message], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([button, message])
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)
    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal "Button pressed", player_state.instance_variable_get(:@centerprint)
  end

  def test_button_resets_frame_when_returning_like_quake
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "0",
      "speed" => "60",
      "wait" => "0.5"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0))
    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0))
    assert_equal 1, button.frame

    brush.update(0.5, Vec3.new(128.0, 128.0, 128.0))

    assert_equal :closing, button.state
    assert_equal 0, button.frame
  end

  def test_button_wait_minus_one_returns_immediately_like_quake_button_wait
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "0",
      "speed" => "60",
      "wait" => "-1"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0))
    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0))
    brush.update(10.0, Vec3.new(128.0, 128.0, 128.0))
    brush.update(10.0, Vec3.new(128.0, 128.0, 128.0))

    # QC button_wait schedules the return even with wait -1 (nextthink is
    # already in the past), so the button pops back out
    assert_equal :closed, button.state
    assert_equal 0, button.frame
  end

  def test_button_use_reopens_while_returning_like_quake_button_fire
    relay = entity("classname" => "trigger_relay", "target" => "button1")
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "targetname" => "button1",
      "angle" => "0",
      "speed" => "60",
      "wait" => "0.1"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([relay, button])
    )

    brush.use_targets(relay, activator: relay)
    brush.update(1.0, Vec3.new(128.0, 128.0, 128.0))
    brush.update(0.1, Vec3.new(128.0, 128.0, 128.0))

    assert_equal :closing, button.state

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, button.state
    assert_equal 0.0, button.instance_variable_get(:@move_fraction)
  end

  def test_button_use_plays_quake_selected_noise_when_fired
    relay = entity("classname" => "trigger_relay", "target" => "button1")
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "targetname" => "button1",
      "sounds" => "1"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay, button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([relay, button]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: relay)
    brush.use_targets(relay, activator: relay)

    assert_equal ["buttons/switch21.wav"], sound_events.trigger_sounds
  end

  def test_button_touch_reopens_while_returning_like_quake_button_fire
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "angle" => "0",
      "speed" => "60",
      "wait" => "0.1"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0))
    brush.update(1.0, Vec3.new(128.0, 128.0, 128.0))
    brush.update(0.1, Vec3.new(128.0, 128.0, 128.0))

    assert_equal :closing, button.state

    # The button has travelled toward its open position; touching means
    # contacting the brush where it currently is (button_touch), not a
    # radius around its spawn spot
    brush.update(0.1, Vec3.new(96.0, 8.0, 8.0))

    assert_equal :opening, button.state
    assert_equal 0.0, button.instance_variable_get(:@move_fraction)
  end

  def test_health_button_does_not_fire_by_touch_like_quake
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "target" => "door1",
      "health" => "4"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [button, door], level_with_models(2, size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([button, door])
    )

    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0))

    assert_equal :idle, button.state
    refute door.instance_variable_get(:@triggered)
  end

  def test_shootable_button_uses_damage_attacker_as_quake_activator
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "4",
      "message" => "Button fired"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(button, 4.0, activator: player)
    brush.update(2.0, Vec3.new(128.0, 128.0, 128.0))

    assert_equal "Button fired", player.instance_variable_get(:@centerprint)
  end

  def test_shootable_button_disables_and_restores_quake_takedamage
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "4",
      "angle" => "0",
      "speed" => "60",
      "wait" => "0.1"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(button, 4.0, activator: button)

    assert_equal 4.0, button.health
    assert_equal 0, button.instance_variable_get(:@takedamage)

    brush.update(1.0, Vec3.new(128.0, 128.0, 128.0))
    brush.update(0.1, Vec3.new(128.0, 128.0, 128.0))
    brush.update(1.0, Vec3.new(128.0, 128.0, 128.0))

    assert_equal :closed, button.state
    assert_equal 1, button.instance_variable_get(:@takedamage)
  end

  def test_shootable_button_can_be_shot_again_while_returning_like_quake
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "4",
      "angle" => "0",
      "speed" => "60",
      "wait" => "0.1"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(button, 4.0, activator: button)
    brush.update(1.0, Vec3.new(128.0, 128.0, 128.0))
    brush.update(0.1, Vec3.new(128.0, 128.0, 128.0))

    assert_equal :closing, button.state
    assert_equal 1, button.instance_variable_get(:@takedamage)

    assert brush.damage_brush_entity(button, 4.0, activator: button)

    assert_equal :opening, button.state
    assert_equal 4.0, button.health
    assert_equal 0, button.instance_variable_get(:@takedamage)
  end

  def test_shootable_button_uses_quake_ceiled_damage
    button = entity(
      "classname" => "func_button",
      "model" => "*1",
      "health" => "4"
    )
    brush = Quake::Game::BrushEntities.new(
      [button], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(button, 3.1, activator: button)

    assert_equal 4.0, button.health
    assert_equal :opening, button.state
    assert_equal 0, button.instance_variable_get(:@takedamage)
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
    assert_equal "door", door.classname
    assert_equal 4, door.instance_variable_get(:@solid)
    assert_equal 7, door.instance_variable_get(:@movetype)
    assert_equal :door_blocked, door.instance_variable_get(:@blocked)
    assert_equal :door_use, door.instance_variable_get(:@use)
    assert_equal :door_touch, door.instance_variable_get(:@touch)
    assert_equal :LinkDoors, door.instance_variable_get(:@think)
    assert_in_delta 0.1, door.instance_variable_get(:@nextthink)
    assert_equal "2", door["dmg"]
    assert_vec3 Vec3.new(56.0, 0.0, 0.0), door.instance_variable_get(:@open_pos)
  end

  def test_door_setmovedir_clears_quake_angles_after_spawn
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angles" => "0 90 0"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_vec3 Vec3.new(0.0, 1.0, 0.0), door.move_dir
    assert_equal 0.0, door.angle
    assert_equal Vec3::ORIGIN, door.angles
    assert_vec3 Vec3.new(0.0, 8.0, 0.0), door.instance_variable_get(:@open_pos)
  end

  def test_door_zero_damage_uses_quake_default_on_spawn
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "dmg" => "0"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal "2", door["dmg"]
  end

  def test_touching_doors_link_and_open_together_like_quake
    relay = entity("classname" => "trigger_relay", "target" => "pair")
    named = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "pair",
      "angle" => "90"
    )
    linked = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "16 0 0",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, named, linked], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, named, linked])
    )

    assert_equal [named, linked], named.instance_variable_get(:@door_group)
    assert_equal named, linked.instance_variable_get(:@owner)
    assert_equal named, linked.instance_variable_get(:@enemy)

    brush.use_targets(relay, activator: relay)
    brush.update(0.1, Vec3::ORIGIN)

    assert_equal :open, named.state
    assert_equal :open, linked.state
  end

  def test_linked_targetname_door_does_not_touch_open_from_unnamed_member
    named = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "pair",
      "angle" => "90"
    )
    linked = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "16 0 0",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [named, linked], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([named, linked])
    )

    brush.update(0.1, Vec3.new(24.0, 8.0, 8.0))

    assert_equal :idle, named.state
    assert_equal :idle, linked.state
  end

  def test_cross_connected_doors_raise_quake_linkdoors_error
    first = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angle" => "90"
    )
    middle = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "32 0 0",
      "angle" => "90"
    )
    last = entity(
      "classname" => "func_door",
      "model" => "*3",
      "origin" => "16 0 0",
      "angle" => "90"
    )

    error = assert_raises(RuntimeError) do
      Quake::Game::BrushEntities.new(
        [first, middle, last], level_with_models(3, size: Vec3.new(16.0, 16.0, 16.0)),
        target_map([first, middle, last])
      )
    end

    assert_equal "cross connected doors", error.message
  end

  def test_linked_door_touch_uses_quake_owner_message
    named = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "pair",
      "angle" => "90"
    )
    linked = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "16 0 0",
      "angle" => "90",
      "message" => "Find the switch"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [named, linked], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([named, linked])
    )

    brush.update(0.1, Vec3.new(8.0, 8.0, 8.0), player_state: player_state)

    assert_equal "Find the switch", named.message
    assert_equal "Find the switch", player_state.instance_variable_get(:@centerprint)
    assert_equal :idle, named.state
    assert_equal :idle, linked.state
  end

  def test_used_linked_door_clears_quake_owner_message
    relay = entity("classname" => "trigger_relay", "target" => "pair")
    named = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "pair",
      "angle" => "90"
    )
    linked = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "16 0 0",
      "angle" => "90",
      "message" => "Find the switch"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, named, linked], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, named, linked])
    )

    brush.use_targets(relay, activator: relay)
    brush.update(0.1, Vec3::ORIGIN)

    assert_nil named.message
    assert_nil linked.message
  end

  def test_linked_doors_fire_each_member_targets_like_quake_door_fire
    relay = entity("classname" => "trigger_relay", "target" => "pair")
    named = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "pair",
      "angle" => "90",
      "target" => "named_message"
    )
    linked = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "16 0 0",
      "angle" => "90",
      "target" => "linked_message"
    )
    named_message = entity(
      "classname" => "trigger_relay",
      "targetname" => "named_message",
      "target" => "named_counter"
    )
    linked_message = entity(
      "classname" => "trigger_relay",
      "targetname" => "linked_message",
      "target" => "linked_counter"
    )
    named_counter = entity("classname" => "trigger_counter", "targetname" => "named_counter", "count" => "1")
    linked_counter = entity("classname" => "trigger_counter", "targetname" => "linked_counter", "count" => "1")
    brush = Quake::Game::BrushEntities.new(
      [relay, named, linked, named_message, linked_message, named_counter, linked_counter],
      level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, named, linked, named_message, linked_message, named_counter, linked_counter])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, named.state
    assert_equal :opening, linked.state
    assert_equal 0, named_counter.count
    assert_equal 0, linked_counter.count
  end

  def test_shooting_linked_door_opens_quake_door_group
    target_door = entity(
      "classname" => "func_door",
      "model" => "*3",
      "targetname" => "opened",
      "origin" => "128 0 0"
    )
    shootable = entity(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "5",
      "target" => "opened",
      "angle" => "90"
    )
    linked = entity(
      "classname" => "func_door",
      "model" => "*2",
      "origin" => "16 0 0",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [target_door, shootable, linked], level_with_models(3, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([target_door, shootable, linked])
    )

    assert brush.damage_brush_entity(shootable, 5.0, activator: shootable)

    assert_equal :opening, shootable.state
    assert_equal :opening, linked.state
    assert_equal :opening, target_door.state
    refute target_door.instance_variable_get(:@triggered)
    assert_equal 0, shootable.instance_variable_get(:@takedamage)
    assert shootable.instance_variable_get(:@shot_disabled)
  end

  def test_shootable_door_sets_quake_damageable_state
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "25"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal 25.0, door.instance_variable_get(:@max_health)
    assert_equal 1, door.instance_variable_get(:@takedamage)
    assert_equal :door_killed, door.instance_variable_get(:@th_die)
  end

  def test_shootable_door_disables_and_restores_quake_takedamage
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "10",
      "angle" => "0",
      "wait" => "0.5"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 10.0, activator: door)

    assert_equal 10.0, door.health
    assert_equal 0, door.instance_variable_get(:@takedamage)
    assert door.instance_variable_get(:@shot_disabled)

    brush.update(0.56, Vec3::ORIGIN)
    assert_equal :open, door.state

    brush.update(0.5, Vec3::ORIGIN)

    assert_equal :closing, door.state
    assert_equal 10.0, door.health
    assert_equal 1, door.instance_variable_get(:@takedamage)
    refute door.instance_variable_get(:@shot_disabled)
  end

  def test_shootable_door_uses_quake_ceiled_damage
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "4",
      "angle" => "0"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 3.1, activator: door)

    assert_equal 4.0, door.health
    assert_equal :opening, door.state
    assert_equal 0, door.instance_variable_get(:@takedamage)
  end

  def test_door_uses_quake_sounds_key_for_move_noises
    silent = entity("classname" => "func_door", "model" => "*1")
    stone = entity("classname" => "func_door", "model" => "*2", "sounds" => "1")
    base = entity("classname" => "func_door", "model" => "*3", "sounds" => "2")
    stone_chain = entity("classname" => "func_door", "model" => "*4", "sounds" => "3")
    base_chain = entity("classname" => "func_door", "model" => "*5", "sounds" => "4")
    Quake::Game::BrushEntities.new(
      [silent, stone, base, stone_chain, base_chain],
      level_with_models(5, size: Vec3.new(64.0, 16.0, 16.0)),
      {}
    )

    assert_equal ["misc/null.wav", "misc/null.wav"],
                 [silent.instance_variable_get(:@noise1), silent.instance_variable_get(:@noise2)]
    assert_equal ["doors/drclos4.wav", "doors/doormv1.wav"],
                 [stone.instance_variable_get(:@noise1), stone.instance_variable_get(:@noise2)]
    assert_equal ["doors/hydro2.wav", "doors/hydro1.wav"],
                 [base.instance_variable_get(:@noise1), base.instance_variable_get(:@noise2)]
    assert_equal ["doors/stndr2.wav", "doors/stndr1.wav"],
                 [stone_chain.instance_variable_get(:@noise1), stone_chain.instance_variable_get(:@noise2)]
    assert_equal ["doors/ddoor2.wav", "doors/ddoor1.wav"],
                 [base_chain.instance_variable_get(:@noise1), base_chain.instance_variable_get(:@noise2)]
  end

  def test_door_plays_quake_move_and_stop_noises
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "sounds" => "1",
      "speed" => "56",
      "wait" => "0.25"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [opener, door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door]), sound_events: sound_events
    )

    brush.use_targets(opener, activator: opener)
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))
    brush.update(0.25, Vec3.new(256.0, 256.0, 256.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal [
      "doors/doormv1.wav",
      "doors/drclos4.wav",
      "doors/doormv1.wav",
      "doors/drclos4.wav"
    ], sound_events.trigger_sounds
  end

  def test_door_uses_quake_worldtype_for_key_try_and_use_noises
    medieval = entity("classname" => "func_door", "model" => "*1")
    metal = entity("classname" => "func_door", "model" => "*1")
    base = entity("classname" => "func_door", "model" => "*1")

    level = level_with_model(size: Vec3.new(64.0, 16.0, 16.0))
    Quake::Game::BrushEntities.new([medieval], level, {}, worldtype: 0)
    Quake::Game::BrushEntities.new([metal], level, {}, worldtype: 1)
    Quake::Game::BrushEntities.new([base], level, {}, worldtype: 2)

    assert_equal ["doors/medtry.wav", "doors/meduse.wav"],
                 [medieval.instance_variable_get(:@noise3), medieval.instance_variable_get(:@noise4)]
    assert_equal ["doors/runetry.wav", "doors/runeuse.wav"],
                 [metal.instance_variable_get(:@noise3), metal.instance_variable_get(:@noise4)]
    assert_equal ["doors/basetry.wav", "doors/baseuse.wav"],
                 [base.instance_variable_get(:@noise3), base.instance_variable_get(:@noise4)]
  end

  def test_health_door_does_not_open_by_touch_like_quake
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "4"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0))

    assert_equal :idle, door.state
  end

  def test_untargeted_door_uses_quake_expanded_trigger_field_instead_of_radius
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(400.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(450.0, 8.0, 8.0))

    assert_equal :opening, door.state
  end

  def test_untargeted_door_trigger_field_uses_quake_one_second_cooldown
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(100.0, 8.0, 8.0), player_state: Quake::Game::PlayerState.new)

    assert_equal :opening, door.state
    assert_in_delta 1.1, door.instance_variable_get(:@trigger_attack_finished)
    assert_nil door.instance_variable_get(:@attack_finished)
  end

  def test_untargeted_door_does_not_open_above_quake_trigger_field
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 120.0))

    assert_equal :idle, door.state
  end

  def test_dead_player_does_not_open_quake_door_trigger_field
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "angle" => "90"
    )
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    # doors.qc door_trigger_touch: "if (other.health <= 0) return;"
    brush.update(0.1, Vec3.new(100.0, 8.0, 8.0), player_state: player_state)

    assert_equal :idle, door.state
  end

  def test_targetnamed_door_does_not_open_by_touch_like_quake
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(1.0, Vec3.new(32.0, 8.0, 8.0))

    assert_equal :idle, door.state

    door.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :opening, door.state
  end

  def test_targetnamed_door_touch_prints_quake_message_without_opening
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "message" => "Find another way"
    )
    player_state = Quake::Game::PlayerState.new
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal :idle, door.state
    assert_equal "Find another way", player_state.instance_variable_get(:@centerprint)
    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_used_door_clears_quake_touch_message
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "message" => "Find another way"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    door.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0), player_state: player_state)

    assert_equal :opening, door.state
    assert_nil door.message
  end

  def test_door_fires_targets_with_quake_activator_when_opening
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "target" => "door_message"
    )
    message = entity(
      "classname" => "trigger_relay",
      "targetname" => "door_message",
      "message" => "Door opened"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [opener, door, message], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door, message])
    )

    brush.use_targets(opener, activator: player)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :opening, door.state
    assert_equal "Door opened", player.instance_variable_get(:@centerprint)
  end

  def test_door_use_starts_opening_immediately_like_quake
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [opener, door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door])
    )

    brush.use_targets(opener, activator: opener)

    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
  end

  def test_door_targets_treat_negative_delay_as_quake_delayed_use
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "target" => "door_message",
      "delay" => "-0.25"
    )
    message = entity(
      "classname" => "trigger_relay",
      "targetname" => "door_message",
      "message" => "Door opened"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [opener, door, message], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door, message])
    )

    brush.use_targets(opener, activator: player)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))

    assert_equal "Door opened", player.instance_variable_get(:@centerprint)
  end

  def test_open_door_use_resets_quake_top_wait_without_refiring_targets
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "target" => "door_message",
      "speed" => "56",
      "wait" => "1"
    )
    message = entity(
      "classname" => "trigger_relay",
      "targetname" => "door_message",
      "message" => "Door opened"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [opener, door, message], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door, message])
    )

    brush.use_targets(opener, activator: player)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))
    assert_equal :open, door.state
    assert_equal "Door opened", player.instance_variable_get(:@centerprint)

    player.instance_variable_set(:@centerprint, nil)
    brush.update(0.6, Vec3.new(256.0, 256.0, 256.0))
    brush.use_targets(opener, activator: player)
    brush.update(0.3, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :open, door.state
    assert_nil player.instance_variable_get(:@centerprint)

    brush.update(0.7, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :closing, door.state
  end

  def test_key_door_sets_quake_wait_and_required_key
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "16"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal(-1.0, door.wait)
    assert_equal :silver, door.instance_variable_get(:@required_key)
  end

  def test_key_door_gold_flag_overrides_silver_flag_like_quake
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "24"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal(-1.0, door.wait)
    assert_equal :gold, door.instance_variable_get(:@required_key)
  end

  def test_secret_door_uses_quake_spawn_defaults_and_is_shootable_without_targetname
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal 3, door.sounds
    assert_equal 50.0, door.speed
    assert_equal 5.0, door.wait
    assert_equal "door", door.classname
    assert_equal 4, door.instance_variable_get(:@solid)
    assert_equal 7, door.instance_variable_get(:@movetype)
    assert_equal Vec3::ORIGIN, door.angles
    assert_equal :secret_touch, door.instance_variable_get(:@touch)
    assert_equal :secret_blocked, door.instance_variable_get(:@blocked)
    assert_equal :fd_secret_use, door.instance_variable_get(:@use)
    assert_equal 10_000.0, door.health
    assert_equal 1, door.instance_variable_get(:@takedamage)
    assert_equal :fd_secret_use, door.instance_variable_get(:@th_pain)
    assert_equal :fd_secret_use, door.instance_variable_get(:@th_die)
    assert_equal 2.0, door.instance_variable_get(:@dmg)
    assert_equal "2", door["dmg"]
    assert_equal Vec3::ORIGIN, door.instance_variable_get(:@oldorigin)
    assert door.instance_variable_get(:@secret_door)
  end

  def test_secret_door_zero_damage_uses_quake_default_on_spawn
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "dmg" => "0"
    )

    Quake::Game::BrushEntities.new([door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {})

    assert_equal "2", door["dmg"]
    assert_equal 2.0, door.instance_variable_get(:@dmg)
  end

  def test_secret_door_preserves_quake_mangle_when_clearing_angles
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angles" => "0 90 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert_equal Vec3::ORIGIN, door.angles
    assert_vec3 Vec3.new(0.0, 90.0, 0.0), door.instance_variable_get(:@mangle)

    assert brush.damage_brush_entity(door, 1.0, activator: door)

    assert_vec3 Vec3.new(64.0, 0.0, 0.0), door.instance_variable_get(:@secret_dest1)
    assert_vec3 Vec3.new(64.0, 16.0, 0.0), door.instance_variable_get(:@secret_dest2)
  end

  def test_secret_door_uses_quake_sounds_key_for_noises
    latch = entity("classname" => "func_door_secret", "model" => "*1", "sounds" => "1")
    air = entity("classname" => "func_door_secret", "model" => "*2", "sounds" => "2")
    base = entity("classname" => "func_door_secret", "model" => "*3")
    Quake::Game::BrushEntities.new(
      [latch, air, base], level_with_models(3, size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert_equal ["doors/latch2.wav", "doors/winch2.wav", "doors/drclos4.wav"],
                 [latch.instance_variable_get(:@noise1),
                  latch.instance_variable_get(:@noise2),
                  latch.instance_variable_get(:@noise3)]
    assert_equal ["doors/airdoor2.wav", "doors/airdoor1.wav", "doors/airdoor2.wav"],
                 [air.instance_variable_get(:@noise1),
                  air.instance_variable_get(:@noise2),
                  air.instance_variable_get(:@noise3)]
    assert_equal ["doors/basesec2.wav", "doors/basesec1.wav", "doors/basesec2.wav"],
                 [base.instance_variable_get(:@noise1),
                  base.instance_variable_get(:@noise2),
                  base.instance_variable_get(:@noise3)]
  end

  def test_targetnamed_secret_door_is_not_shootable_without_quake_always_shoot_flag
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "targetname" => "secret"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    refute brush.damage_brush_entity(door, 1.0, activator: door)
    assert_equal 0.0, door.health
    assert_equal :idle, door.state
  end

  def test_targetnamed_secret_door_with_always_shoot_activates_from_damage
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "targetname" => "secret",
      "spawnflags" => "16"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)

    assert_equal 10_000.0, door.health
    assert_equal :opening, door.state
    assert door.instance_variable_get(:@shot_disabled)
  end

  def test_secret_door_disables_quake_damage_while_active
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)

    assert_equal 0, door.instance_variable_get(:@takedamage)
    assert_equal :sub_null, door.instance_variable_get(:@th_pain)
    refute brush.damage_brush_entity(door, 1.0, activator: door)
  end

  def test_secret_door_no_shoot_flag_keeps_quake_damage_enabled_while_active
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "spawnflags" => "8"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)

    assert_equal :opening, door.state
    assert_equal 10_000.0, door.health
    assert_equal 1, door.instance_variable_get(:@takedamage)
    assert_equal :fd_secret_use, door.instance_variable_get(:@th_pain)
    refute door.instance_variable_get(:@shot_disabled)
  end

  def test_secret_door_target_activation_clears_message_and_fires_targets
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "targetname" => "secret",
      "target" => "relay",
      "message" => "You found a secret"
    )
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "relay"
    )
    brush = Quake::Game::BrushEntities.new(
      [door, counter], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([door, counter])
    )

    door.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3::ORIGIN)

    assert_nil door.message
    assert_equal :opening, door.state
    assert_equal 1, counter.count
  end

  def test_secret_door_use_starts_immediately_like_quake
    opener = entity("classname" => "trigger_relay", "target" => "secret")
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "targetname" => "secret"
    )
    brush = Quake::Game::BrushEntities.new(
      [opener, door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door])
    )

    brush.use_targets(opener, activator: opener)

    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
  end

  def test_secret_door_targets_keep_quake_activator_from_use
    opener = entity("classname" => "trigger_relay", "target" => "secret")
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "targetname" => "secret",
      "target" => "secret_message"
    )
    message = entity(
      "classname" => "trigger_relay",
      "targetname" => "secret_message",
      "message" => "Secret opened"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [opener, door, message], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door, message])
    )

    brush.use_targets(opener, activator: player)

    assert_equal "Secret opened", player.instance_variable_get(:@centerprint)
  end

  def test_secret_door_touch_prints_quake_message_without_opening
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "message" => "A secret door opens"
    )
    player_state = Quake::Game::PlayerState.new
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal :idle, door.state
    assert_equal "A secret door opens", player_state.instance_variable_get(:@centerprint)
    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_secret_door_touch_message_uses_quake_two_second_throttle
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "message" => "A secret door opens"
    )
    player_state = Quake::Game::PlayerState.new
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )

    # doors.qc secret_touch: self.attack_finished = time + 2 throttles
    # repeat touches, so staying next to the door does not spam talk.wav
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds

    brush.update(2.0, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal ["misc/talk.wav", "misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_secret_door_calculates_quake_destinations_from_angle_and_size
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)

    assert_vec3 Vec3.new(0.0, -16.0, 0.0), door.instance_variable_get(:@secret_dest1)
    assert_vec3 Vec3.new(64.0, -16.0, 0.0), door.instance_variable_get(:@secret_dest2)
  end

  def test_secret_door_honors_quake_left_and_down_spawnflags
    left = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0",
      "spawnflags" => "2"
    )
    down = entity(
      "classname" => "func_door_secret",
      "model" => "*2",
      "angle" => "0",
      "spawnflags" => "4"
    )
    brush = Quake::Game::BrushEntities.new(
      [left, down], level_with_models(2, size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([left, down])
    )

    assert brush.damage_brush_entity(left, 1.0, activator: left)
    assert brush.damage_brush_entity(down, 1.0, activator: down)

    assert_vec3 Vec3.new(0.0, 16.0, 0.0), left.instance_variable_get(:@secret_dest1)
    assert_vec3 Vec3.new(0.0, 0.0, -16.0), down.instance_variable_get(:@secret_dest1)
  end

  def test_secret_door_honors_quake_width_and_length_overrides
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0",
      "t_width" => "5",
      "t_length" => "10"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)

    assert_vec3 Vec3.new(0.0, -5.0, 0.0), door.instance_variable_get(:@secret_dest1)
    assert_vec3 Vec3.new(10.0, -5.0, 0.0), door.instance_variable_get(:@secret_dest2)
  end

  def test_secret_door_moves_through_quake_stages_and_returns
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0",
      "wait" => "0.5"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)
    brush.update(0.32, Vec3::ORIGIN)
    assert_equal :secret_pause1, door.state
    assert_vec3 Vec3.new(0.0, -16.0, 0.0), door.position

    brush.update(1.0, Vec3::ORIGIN)
    assert_equal :opening, door.state
    brush.update(1.28, Vec3::ORIGIN)
    assert_equal :open, door.state
    assert_vec3 Vec3.new(64.0, -16.0, 0.0), door.position

    brush.update(0.5, Vec3::ORIGIN)
    assert_equal :opening, door.state
    brush.update(1.28, Vec3::ORIGIN)
    assert_equal :secret_pause2, door.state
    assert_vec3 Vec3.new(0.0, -16.0, 0.0), door.position

    brush.update(1.0, Vec3::ORIGIN)
    brush.update(0.32, Vec3::ORIGIN)
    assert_equal :closed, door.state
    assert_vec3 Vec3::ORIGIN, door.position
    refute door.instance_variable_get(:@shot_disabled)
    assert_equal 10_000.0, door.health
    assert_equal 1, door.instance_variable_get(:@takedamage)
    assert_equal :fd_secret_use, door.instance_variable_get(:@th_pain)
    assert_equal :fd_secret_use, door.instance_variable_get(:@th_die)
  end

  def test_secret_door_plays_quake_latch_winch_and_close_noises
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0",
      "sounds" => "1",
      "wait" => "0.5"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)
    brush.update(0.32, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)
    brush.update(1.28, Vec3::ORIGIN)
    brush.update(0.5, Vec3::ORIGIN)
    brush.update(1.28, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)
    brush.update(0.32, Vec3::ORIGIN)

    assert_equal [
      "doors/latch2.wav",
      "doors/winch2.wav",
      "doors/drclos4.wav",
      "doors/winch2.wav",
      "doors/drclos4.wav",
      "doors/winch2.wav",
      "doors/drclos4.wav",
      "doors/winch2.wav",
      "doors/drclos4.wav"
    ], sound_events.trigger_sounds
  end

  def test_secret_door_blocked_applies_quake_damage_without_reversing
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0",
      "dmg" => "7"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal 93, player_state.health
    assert_equal "squish", player_state.deathtype
    assert_equal :opening, door.state
    assert_equal :move1, door.instance_variable_get(:@secret_phase)

    brush.update(0.1, Vec3.new(32.0, 0.0, 8.0), player_state: player_state)
    assert_equal 93, player_state.health

    brush.update(0.4, Vec3.new(32.0, 0.0, 8.0), player_state: player_state)
    assert_equal 86, player_state.health
  end

  def test_secret_door_open_once_stays_at_second_destination
    door = entity(
      "classname" => "func_door_secret",
      "model" => "*1",
      "angle" => "0",
      "spawnflags" => "1",
      "wait" => "0.1"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 1.0, activator: door)
    brush.update(0.32, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)
    brush.update(1.28, Vec3::ORIGIN)
    brush.update(5.0, Vec3::ORIGIN)

    assert_equal :open, door.state
    assert_vec3 Vec3.new(64.0, -16.0, 0.0), door.position
  end

  def test_key_door_requires_and_consumes_matching_key_before_opening
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "8"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)
    assert_equal :idle, door.state

    player_state.add_key(:gold)
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal :idle, door.state
    assert player_state.has_key?(:gold)

    brush.update(2.0, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal :opening, door.state
    refute player_state.has_key?(:gold)
    assert_equal :sub_null, door.instance_variable_get(:@touch)
  end

  def test_key_door_does_not_use_quake_expanded_trigger_field
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "8"
    )
    player_state = Quake::Game::PlayerState.new
    player_state.add_key(:gold)
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(100.0, 8.0, 8.0), player_state: player_state)

    assert_equal :idle, door.state
    assert player_state.has_key?(:gold)
    assert_equal :door_touch, door.instance_variable_get(:@touch)

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal :opening, door.state
    refute player_state.has_key?(:gold)
  end

  def test_key_door_centerprints_quake_worldtype_required_key_message
    silver = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "16"
    )
    gold = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "8"
    )
    silver_state = Quake::Game::PlayerState.new
    gold_state = Quake::Game::PlayerState.new

    Quake::Game::BrushEntities.new(
      [silver],
      level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      {},
      worldtype: 2
    ).update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: silver_state)
    Quake::Game::BrushEntities.new(
      [gold],
      level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      {},
      worldtype: 1
    ).update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: gold_state)

    assert_equal "You need the silver keycard", silver_state.instance_variable_get(:@centerprint)
    assert_equal "You need the gold runekey", gold_state.instance_variable_get(:@centerprint)
  end

  def test_key_door_missing_key_plays_quake_try_sound
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "16"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {},
      worldtype: 2, sound_events: sound_events
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: Quake::Game::PlayerState.new)

    assert_equal ["doors/basetry.wav"], sound_events.trigger_sounds
  end

  def test_triggered_key_door_opens_without_consuming_key_like_quake_use
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "8"
    )
    player_state = Quake::Game::PlayerState.new
    player_state.add_key(:gold)
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )
    door.instance_variable_set(:@triggered, true)

    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0), player_state: player_state)

    assert_equal :opening, door.state
    assert player_state.has_key?(:gold)
  end

  def test_triggered_key_door_plays_quake_use_sound
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "spawnflags" => "8"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [opener, door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door]), worldtype: 1, sound_events: sound_events
    )

    brush.use_targets(opener, activator: opener)

    assert_equal ["doors/runeuse.wav"], sound_events.trigger_sounds
  end

  def test_triggered_key_door_opens_without_key_like_quake_use
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "8"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )
    door.instance_variable_set(:@triggered, true)

    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0), player_state: player_state)

    assert_equal :opening, door.state
  end

  def test_toggle_door_waits_open_until_triggered_again_like_quake
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "toggle",
      "spawnflags" => "32",
      "speed" => "56"
    )
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    door.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :open, door.state

    brush.update(10.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :open, door.state

    door.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :closing, door.state
  end

  def test_toggle_door_reopens_from_closing_like_quake
    opener = entity("classname" => "trigger_relay", "target" => "toggle")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "toggle",
      "target" => "door_message",
      "spawnflags" => "32",
      "speed" => "56"
    )
    message = entity(
      "classname" => "trigger_relay",
      "targetname" => "door_message",
      "message" => "Door moved"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [opener, door, message], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door, message])
    )

    brush.use_targets(opener, activator: player)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))
    assert_equal :open, door.state

    player.instance_variable_set(:@centerprint, nil)
    brush.use_targets(opener, activator: player)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))
    assert_equal :closing, door.state
    assert_nil player.instance_variable_get(:@centerprint)

    brush.use_targets(opener, activator: player)
    brush.update(0.1, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :opening, door.state
    assert_equal "Door moved", player.instance_variable_get(:@centerprint)
  end

  def test_blocked_door_applies_quake_damage_and_reverses
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "dmg" => "6"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal 94, player_state.health
    assert_equal "squish", player_state.deathtype
    assert_equal :closing, door.state
  end

  def test_blocked_closing_door_refires_targets_like_quake_door_go_up
    opener = entity("classname" => "trigger_relay", "target" => "door1")
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1",
      "target" => "fire_count",
      "angle" => "0",
      "speed" => "56",
      "wait" => "0.5"
    )
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "fire_count",
      "count" => "2",
      "spawnflags" => "1"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [opener, door, counter], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)),
      target_map([opener, door, counter])
    )

    brush.use_targets(opener, activator: opener)
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))
    assert_equal :open, door.state
    assert_equal 1, counter.count

    brush.update(0.5, Vec3.new(256.0, 256.0, 256.0))
    assert_equal :closing, door.state

    # doors.qc door_blocked -> door_go_up: the reversal path always calls
    # SUB_UseTargets again
    brush.update(0.1, Vec3.new(60.0, 8.0, 8.0), player_state: player_state)

    assert_equal :opening, door.state
    assert_equal 98, player_state.health
    assert_equal 0, counter.count
  end

  def test_blocked_opening_shootable_door_restores_quake_takedamage
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "health" => "10",
      "angle" => "0"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    assert brush.damage_brush_entity(door, 10.0, activator: door)
    assert_equal 0, door.instance_variable_get(:@takedamage)

    # doors.qc door_blocked -> door_go_down: resets health and takedamage
    # for shootable doors as soon as the door starts back down
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal :closing, door.state
    assert_equal 10.0, door.health
    assert_equal 1, door.instance_variable_get(:@takedamage)
    refute door.instance_variable_get(:@shot_disabled)
  end

  def test_blocked_key_door_with_negative_wait_does_not_reverse
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "spawnflags" => "8"
    )
    player_state = Quake::Game::PlayerState.new
    player_state.add_key(:gold)
    brush = Quake::Game::BrushEntities.new(
      [door], level_with_model(size: Vec3.new(64.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)
    brush.update(0.1, Vec3.new(32.0, 8.0, 8.0), player_state: player_state)

    assert_equal 98, player_state.health
    assert_equal :opening, door.state
  end

  def test_blocked_platform_applies_quake_crush_damage_and_reverses
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 64"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {}
    )
    plat.instance_variable_set(:@triggered, true)

    brush.update(0.1, Vec3.new(32.0, 32.0, 32.0), player_state: player_state)
    brush.update(0.1, Vec3.new(32.0, 32.0, 32.0), player_state: player_state)

    assert_equal 99, player_state.health
    assert_equal "squish", player_state.deathtype
    assert_equal :closing, plat.state
  end

  def test_untargeted_platform_starts_at_bottom_using_model_height_minus_lip
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128"
    )

    Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_equal "plat", plat.classname
    assert_equal 150.0, plat.speed
    assert_equal 4, plat.instance_variable_get(:@solid)
    assert_equal 7, plat.instance_variable_get(:@movetype)
    assert_equal Vec3::ORIGIN, plat.instance_variable_get(:@mangle)
    assert_equal Vec3::ORIGIN, plat.angles
    assert_equal :plat_crush, plat.instance_variable_get(:@blocked)
    assert_equal :plat_trigger_use, plat.instance_variable_get(:@use)
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position
    assert_vec3 Vec3.new(0.0, 0.0, 128.0), plat.instance_variable_get(:@open_pos)
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.instance_variable_get(:@closed_pos)
  end

  def test_untargeted_platform_edge_does_not_hit_quake_center_trigger
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(10.0, 32.0, 136.0))

    assert_equal :idle, plat.state
  end

  def test_untargeted_platform_center_hits_quake_center_trigger
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))

    assert_equal :opening, plat.state
  end

  def test_untargeted_platform_center_touch_ignores_dead_player_like_quake
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128"
    )
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0), player_state: player_state)

    assert_equal :idle, plat.state
  end

  def test_untargeted_platform_center_trigger_spans_bottom_to_top_like_quake
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 190.0))

    assert_equal :opening, plat.state
  end

  def test_low_trigger_platform_uses_quake_eight_unit_center_height
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "spawnflags" => "1"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 145.0))

    assert_equal :idle, plat.state
  end

  def test_low_trigger_platform_accepts_quake_low_center_touch
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "spawnflags" => "1"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 144.0))

    assert_equal :opening, plat.state
  end

  def test_platform_ignores_authored_wait_and_uses_quake_top_delay
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "wait" => "9"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_equal 3.0, plat.wait

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))
    brush.update(1.0, Vec3.new(32.0, 32.0, 136.0))

    assert_equal :open, plat.state
    assert_equal 3.0, plat.think_time
  end

  def test_platform_delays_going_down_while_player_stands_on_top_like_quake
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "speed" => "56"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))
    brush.update(1.0, Vec3.new(32.0, 32.0, 136.0))
    assert_equal :open, plat.state

    # A settled rider's origin sits 24 above the 192 top surface
    brush.update(2.5, Vec3.new(32.0, 32.0, 216.5))

    assert_equal :open, plat.state
    assert_in_delta 1.0, plat.think_time

    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :closing, plat.state
  end

  def test_platform_center_touch_raises_again_after_reaching_bottom_like_quake
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "speed" => "56"
    )
    brush = Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))
    brush.update(3.0, Vec3.new(256.0, 256.0, 256.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :closed, plat.state
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))

    assert_equal :opening, plat.state
  end

  def test_platform_uses_quake_sounds_key_for_noises
    default_plat = entity("classname" => "func_plat", "model" => "*1")
    base_plat = entity("classname" => "func_plat", "model" => "*2", "sounds" => "1")
    medieval_plat = entity("classname" => "func_plat", "model" => "*3", "sounds" => "2")
    Quake::Game::BrushEntities.new(
      [default_plat, base_plat, medieval_plat],
      level_with_models(3, size: Vec3.new(64.0, 64.0, 64.0)),
      {}
    )

    assert_equal 2, default_plat.sounds
    assert_equal ["plats/medplat1.wav", "plats/medplat2.wav"],
                 [default_plat.instance_variable_get(:@noise), default_plat.instance_variable_get(:@noise1)]
    assert_equal ["plats/plat1.wav", "plats/plat2.wav"],
                 [base_plat.instance_variable_get(:@noise), base_plat.instance_variable_get(:@noise1)]
    assert_equal ["plats/medplat1.wav", "plats/medplat2.wav"],
                 [medieval_plat.instance_variable_get(:@noise), medieval_plat.instance_variable_get(:@noise1)]
  end

  def test_platform_plays_quake_move_and_stop_noises
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "sounds" => "1",
      "speed" => "56"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {},
      sound_events: sound_events
    )

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))
    brush.update(3.0, Vec3.new(256.0, 256.0, 256.0))
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal [
      "plats/plat1.wav",
      "plats/plat2.wav",
      "plats/plat1.wav",
      "plats/plat2.wav"
    ], sound_events.trigger_sounds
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

  def test_platform_zero_height_uses_implicit_model_height_like_quake
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "height" => "0"
    )

    Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.instance_variable_get(:@closed_pos)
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
    assert_equal :plat_use, plat.instance_variable_get(:@use)
  end

  def test_targeted_platform_use_starts_down_immediately_like_quake
    relay = entity("classname" => "trigger_relay", "target" => "lower_me")
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "targetname" => "lower_me"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)),
      target_map([relay, plat])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, plat.state
    refute plat.instance_variable_get(:@triggered)
  end

  def test_targeted_platform_becomes_normal_after_lowering_like_quake
    relay = entity("classname" => "trigger_relay", "target" => "lower_me")
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "targetname" => "lower_me",
      "speed" => "56"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)),
      target_map([relay, plat])
    )

    brush.use_targets(relay, activator: relay)
    brush.update(1.0, Vec3.new(256.0, 256.0, 256.0))

    assert_equal :closed, plat.state
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.instance_variable_get(:@closed_pos)
    assert_vec3 Vec3.new(0.0, 0.0, 128.0), plat.instance_variable_get(:@open_pos)
    refute plat.instance_variable_get(:@targeted_platform)

    brush.update(0.1, Vec3.new(32.0, 32.0, 136.0))

    assert_equal :opening, plat.state
  end

  def test_platform_preserves_quake_mangle_and_clears_angles
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "angles" => "0 90 0"
    )

    Quake::Game::BrushEntities.new([plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)), {})

    assert_vec3 Vec3.new(0.0, 90.0, 0.0), plat.instance_variable_get(:@mangle)
    assert_equal Vec3::ORIGIN, plat.angles
  end

  def test_targeted_platform_second_target_use_is_ignored_after_quake_sub_null
    relay = entity("classname" => "trigger_relay", "target" => "lower_me")
    plat = entity(
      "classname" => "func_plat",
      "model" => "*1",
      "origin" => "0 0 128",
      "targetname" => "lower_me",
      "speed" => "100"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, plat], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)),
      target_map([relay, plat])
    )

    brush.use_targets(relay, activator: relay)
    brush.update(1.0, Vec3::ORIGIN)

    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position
    assert_equal :closed, plat.state

    brush.use_targets(relay, activator: relay)

    assert_equal :closed, plat.state
    assert_vec3 Vec3.new(0.0, 0.0, 72.0), plat.position
  end

  def test_train_uses_quake_delayed_find_before_starting_if_untargeted
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )

    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    assert_vec3 Vec3::ORIGIN, train.position
    assert_equal "train", train.classname
    assert_equal 4, train.instance_variable_get(:@solid)
    assert_equal 7, train.instance_variable_get(:@movetype)
    assert_equal 1, train.instance_variable_get(:@cnt)
    assert_equal :train_blocked, train.instance_variable_get(:@blocked)
    assert_equal :train_use, train.instance_variable_get(:@use)
    assert_equal "corner1", train.target
    assert_equal :idle, train.state
    assert_equal :func_train_find, train.instance_variable_get(:@think)
    assert_in_delta 0.1, train.think_time

    brush.update(0.1, Vec3::ORIGIN)

    assert_vec3 Vec3.new(100.0, 0.0, 0.0), train.position
    assert_equal "corner2", train.target
    assert_equal :idle, train.state
    assert_equal :train_next, train.instance_variable_get(:@think)
    assert_in_delta 0.1, train.think_time

    brush.update(0.1, Vec3::ORIGIN)

    assert_equal :opening, train.state
    assert_vec3 Vec3.new(200.0, 0.0, 0.0), train.instance_variable_get(:@open_pos)
  end

  def test_train_uses_quake_sounds_key_for_noises
    silent = entity("classname" => "func_train", "model" => "*1", "target" => "corner1")
    ratchet = entity("classname" => "func_train", "model" => "*2", "target" => "corner1", "sounds" => "1")
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )

    Quake::Game::BrushEntities.new(
      [silent, ratchet, corner1, corner2], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([silent, ratchet, corner1, corner2])
    )

    assert_equal ["misc/null.wav", "misc/null.wav"],
                 [silent.instance_variable_get(:@noise), silent.instance_variable_get(:@noise1)]
    assert_equal ["plats/train2.wav", "plats/train1.wav"],
                 [ratchet.instance_variable_get(:@noise), ratchet.instance_variable_get(:@noise1)]
  end

  def test_train_plays_quake_start_and_wait_noises
    relay = entity("classname" => "trigger_relay", "target" => "train1")
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "targetname" => "train1",
      "sounds" => "1",
      "speed" => "100"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "0 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "100 0 0",
      "wait" => "2"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay, train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, train, corner1, corner2]), sound_events: sound_events
    )

    brush.update(0.1, Vec3::ORIGIN)
    brush.use_targets(relay, activator: relay)
    brush.update(1.0, Vec3::ORIGIN)
    brush.update(2.0, Vec3::ORIGIN)

    assert_equal [
      "plats/train1.wav",
      "plats/train2.wav",
      "plats/train1.wav"
    ], sound_events.trigger_sounds
  end

  def test_func_train_requires_quake_target_on_spawn
    train = entity(
      "classname" => "func_train",
      "model" => "*1"
    )

    error = assert_raises(RuntimeError) do
      Quake::Game::BrushEntities.new(
        [train], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
      )
    end

    assert_equal "func_train without a target", error.message
  end

  def test_func_train_zero_damage_uses_quake_default_on_spawn
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "dmg" => "0"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )

    Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    assert_equal "2", train["dmg"]
  end

  def test_func_train_requires_quake_path_corner_next_target
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "origin" => "100 0 0"
    )

    brush = Quake::Game::BrushEntities.new(
      [train, corner1], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1])
    )

    brush.update(0.1, Vec3::ORIGIN)
    error = assert_raises(RuntimeError) { brush.update(0.1, Vec3::ORIGIN) }

    assert_equal "train_next: no next target", error.message
  end

  def test_func_train_missing_quake_path_corner_errors_in_train_next
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "missing_corner"
    )

    brush = Quake::Game::BrushEntities.new(
      [train], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3::ORIGIN)
    error = assert_raises(RuntimeError) { brush.update(0.1, Vec3::ORIGIN) }

    assert_equal "train_next: no next target", error.message
  end

  def test_misc_teleporttrain_missing_quake_path_corner_errors_in_train_next
    train = entity(
      "classname" => "misc_teleporttrain",
      "target" => "missing_corner"
    )

    brush = Quake::Game::BrushEntities.new(
      [train], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    brush.update(0.1, Vec3::ORIGIN)
    error = assert_raises(RuntimeError) { brush.update(0.1, Vec3::ORIGIN) }

    assert_equal "train_next: no next target", error.message
  end

  def test_targeted_train_waits_until_triggered
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "targetname" => "train1"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    assert_equal :idle, train.state
    assert_vec3 Vec3.new(100.0, 0.0, 0.0), train.position

    train.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3::ORIGIN)

    assert_equal :opening, train.state
    assert_vec3 Vec3.new(200.0, 0.0, 0.0), train.instance_variable_get(:@open_pos)
  end

  def test_targeted_train_use_before_find_moves_to_first_corner_like_quake_train_use
    relay = entity("classname" => "trigger_relay", "target" => "train1")
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "targetname" => "train1"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, train, corner1, corner2])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, train.state
    refute train.instance_variable_get(:@triggered)
    assert_vec3 Vec3.new(100.0, 0.0, 0.0), train.instance_variable_get(:@open_pos)
  end

  def test_moving_train_repeated_use_is_ignored_like_quake_train_use
    relay = entity("classname" => "trigger_relay", "target" => "train1")
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "targetname" => "train1",
      "speed" => "100"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "0 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "100 0 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    brush.use_targets(relay, activator: relay)
    brush.update(0.25, Vec3::ORIGIN)
    assert_vec3 Vec3.new(25.0, 0.0, 0.0), train.position

    brush.use_targets(relay, activator: relay)

    refute train.instance_variable_get(:@triggered)
    assert_equal :opening, train.state

    brush.update(0.25, Vec3::ORIGIN)

    assert_vec3 Vec3.new(50.0, 0.0, 0.0), train.position
  end

  def test_train_uses_path_corner_wait_before_next_move
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "speed" => "100"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "0 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "100 0 0",
      "wait" => "2"
    )
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    brush.update(0.1, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)

    assert_equal :open, train.state
    assert_equal 2.0, train.think_time
  end

  def test_train_path_corner_without_wait_continues_like_quake
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "speed" => "100"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "0 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "100 0 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    brush.update(0.1, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)

    assert_equal :open, train.state
    assert_in_delta 0.1, train.think_time

    brush.update(0.09, Vec3::ORIGIN)

    assert_equal :open, train.state

    brush.update(0.011, Vec3::ORIGIN)

    assert_equal :opening, train.state
    assert_vec3 Vec3.new(0.0, 0.0, 0.0), train.instance_variable_get(:@open_pos)
  end

  def test_train_preserves_negative_path_corner_wait_like_quake
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "speed" => "100"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "0 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "100 0 0",
      "wait" => "-1"
    )
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    brush.update(0.1, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)

    assert_equal :open, train.state
    assert_equal(-1.0, train.wait)
    assert_equal(-1.0, train.think_time)

    brush.update(0.01, Vec3::ORIGIN)

    assert_equal :opening, train.state
    assert_vec3 Vec3.new(0.0, 0.0, 0.0), train.instance_variable_get(:@open_pos)
  end

  def test_blocked_train_applies_quake_default_damage_without_reversing
    train = entity(
      "classname" => "func_train",
      "model" => "*1",
      "target" => "corner1",
      "speed" => "10"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "0 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "100 0 0"
    )
    player_state = Quake::Game::PlayerState.new
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(64.0, 64.0, 64.0)),
      target_map([train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    brush.update(0.1, Vec3::ORIGIN)
    brush.update(0.1, Vec3.new(32.0, 32.0, 32.0), player_state: player_state)

    assert_equal 98, player_state.health
    assert_equal "squish", player_state.deathtype
    assert_equal :opening, train.state
  end

  def test_misc_teleporttrain_uses_quake_train_path_and_spin
    train = entity(
      "classname" => "misc_teleporttrain",
      "target" => "corner1",
      "model" => "progs/stale.mdl"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    assert_vec3 Vec3::ORIGIN, train.position
    assert_equal 0, train.instance_variable_get(:@solid)
    assert_equal 7, train.instance_variable_get(:@movetype)
    assert_equal 1, train.instance_variable_get(:@cnt)
    assert_equal :train_blocked, train.instance_variable_get(:@blocked)
    assert_equal :train_use, train.instance_variable_get(:@use)
    assert_equal :idle, train.state
    assert_equal :func_train_find, train.instance_variable_get(:@think)
    assert_vec3 Vec3.new(100.0, 200.0, 300.0), train.instance_variable_get(:@avelocity)
    assert_equal "progs/teleport.mdl", train["model"]
    assert_equal ["misc/null.wav", "misc/null.wav"],
                 [train.instance_variable_get(:@noise), train.instance_variable_get(:@noise1)]

    brush.update(0.1, Vec3::ORIGIN)

    assert_vec3 Vec3.new(100.0, 0.0, 0.0), train.position
    assert_equal :train_next, train.instance_variable_get(:@think)

    brush.update(0.1, Vec3::ORIGIN)
    brush.update(1.0, Vec3::ORIGIN)

    assert_vec3 Vec3.new(200.0, 0.0, 0.0), train.position
    assert_equal :open, train.state
  end

  def test_misc_teleporttrain_requires_quake_target_on_spawn
    train = entity("classname" => "misc_teleporttrain")

    error = assert_raises(RuntimeError) do
      Quake::Game::BrushEntities.new(
        [train], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
      )
    end

    assert_equal "func_train without a target", error.message
  end

  def test_targeted_misc_teleporttrain_waits_for_trigger_like_quake
    train = entity(
      "classname" => "misc_teleporttrain",
      "target" => "corner1",
      "targetname" => "train1"
    )
    corner1 = entity(
      "classname" => "path_corner",
      "targetname" => "corner1",
      "target" => "corner2",
      "origin" => "100 0 0"
    )
    corner2 = entity(
      "classname" => "path_corner",
      "targetname" => "corner2",
      "target" => "corner1",
      "origin" => "200 0 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [train, corner1, corner2], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([train, corner1, corner2])
    )

    brush.update(0.1, Vec3::ORIGIN)
    assert_equal :idle, train.state
    assert_vec3 Vec3.new(100.0, 0.0, 0.0), train.position

    train.instance_variable_set(:@triggered, true)
    brush.update(0.1, Vec3::ORIGIN)

    assert_equal :opening, train.state
    assert_vec3 Vec3.new(200.0, 0.0, 0.0), train.instance_variable_get(:@open_pos)
  end

  def test_trigger_once_fires_targets_and_disables_touch
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)

    assert trigger.instance_variable_get(:@touch_disabled)
    refute trigger.instance_variable_get(:@removed)
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
    assert_in_delta 0.1, trigger.think_time
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)

    brush.update(0.1, Vec3::ORIGIN)

    assert trigger.instance_variable_get(:@removed)
  end

  def test_trigger_once_overrides_authored_wait_like_quake
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "wait" => "5"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )
    player = entity("classname" => "player")

    # triggers.qc trigger_once: self.wait = -1 before trigger_multiple,
    # so an authored wait never turns it into a repeatable trigger
    assert_equal(-1.0, trigger.wait)

    assert brush.touch_trigger(trigger, activator: player)

    assert trigger.instance_variable_get(:@touch_disabled)
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
  end

  def test_notouch_trigger_once_is_not_fired_by_touch
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "spawnflags" => "1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )

    touched = []
    brush.check_triggers(Vec3.new(8.0, 8.0, 8.0)) { |ent| touched << ent }

    assert_empty touched
    refute door.instance_variable_get(:@triggered)
  end

  def test_notouch_trigger_once_can_still_be_fired_by_use_targets
    relay = entity("classname" => "trigger_relay", "target" => "once")
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "once",
      "target" => "door1",
      "spawnflags" => "1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, trigger, door])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
  end

  def test_trigger_once_touch_ignores_non_player_like_quake_multi_touch
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    monster = entity("classname" => "monster_army")
    brush = Quake::Game::BrushEntities.new(
      [trigger, door, monster], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door, monster])
    )

    refute brush.touch_trigger(trigger, activator: monster)

    refute door.instance_variable_get(:@triggered)
    refute trigger.instance_variable_get(:@touch_disabled)
    refute trigger.instance_variable_get(:@removed)
  end

  def test_trigger_multiple_touch_ignores_non_player_like_quake_multi_touch
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    monster = entity("classname" => "monster_army")
    brush = Quake::Game::BrushEntities.new(
      [trigger, door, monster], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door, monster])
    )

    refute brush.touch_trigger(trigger, activator: monster)

    refute door.instance_variable_get(:@triggered)
    assert_equal 0.0, trigger.think_time
    refute trigger.instance_variable_get(:@touch_disabled)
  end

  def test_angled_trigger_requires_player_facing_quake_movedir
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "angle" => "90"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    touched = []
    brush.check_triggers(
      Vec3.new(8.0, 8.0, 8.0),
      player_forward: Vec3.new(0.0, -1.0, 0.0)
    ) { |ent| touched << ent }
    assert_empty touched

    brush.check_triggers(
      Vec3.new(8.0, 8.0, 8.0),
      player_forward: Vec3.new(0.0, 1.0, 0.0)
    ) { |ent| touched << ent }
    assert_equal [trigger], touched
  end

  def test_angles_trigger_uses_quake_movedir_for_facing
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "angles" => "0 90 0"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    touched = []
    brush.check_triggers(
      Vec3.new(8.0, 8.0, 8.0),
      player_forward: Vec3.new(0.0, -1.0, 0.0)
    ) { |ent| touched << ent }
    assert_empty touched

    brush.check_triggers(
      Vec3.new(8.0, 8.0, 8.0),
      player_forward: Vec3.new(0.0, 1.0, 0.0)
    ) { |ent| touched << ent }
    assert_equal [trigger], touched
  end

  def test_touch_trigger_honors_quake_multi_touch_facing_gate
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1",
      "angles" => "0 90 0"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )
    wrong_way = entity("classname" => "player", "angles" => "0 270 0")
    right_way = entity("classname" => "player", "angles" => "0 90 0")

    refute brush.touch_trigger(trigger, activator: wrong_way)
    refute door.instance_variable_get(:@triggered)
    assert_equal 0.0, trigger.think_time

    assert brush.touch_trigger(trigger, activator: right_way)
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    assert_in_delta 0.2, trigger.think_time
  end

  def test_trigger_angle_zero_has_no_facing_restriction
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "angle" => "0"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    touched = []
    brush.check_triggers(
      Vec3.new(8.0, 8.0, 8.0),
      player_forward: Vec3.new(-1.0, 0.0, 0.0)
    ) { |ent| touched << ent }

    assert_equal [trigger], touched
  end

  def test_trigger_angle_360_restricts_east_facing_like_quake
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "target" => "door1",
      "angle" => "360"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    touched = []
    brush.check_triggers(
      Vec3.new(8.0, 8.0, 8.0),
      player_forward: Vec3.new(-1.0, 0.0, 0.0)
    ) { |ent| touched << ent }

    assert_empty touched
  end

  def test_trigger_multiple_uses_quakec_default_wait
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)

    assert_in_delta 0.2, trigger.think_time
    assert_equal :multi_wait, trigger.instance_variable_get(:@think)
    refute trigger.instance_variable_get(:@touch_disabled)
  end

  def test_trigger_multiple_uses_quake_sounds_key_for_noise
    secret = entity("classname" => "trigger_multiple", "model" => "*1", "sounds" => "1")
    talk = entity("classname" => "trigger_multiple", "model" => "*2", "sounds" => "2")
    large_switch = entity("classname" => "trigger_multiple", "model" => "*3", "sounds" => "3")
    silent = entity("classname" => "trigger_multiple", "model" => "*4")
    Quake::Game::BrushEntities.new(
      [secret, talk, large_switch, silent],
      level_with_models(4, size: Vec3.new(16.0, 16.0, 16.0)),
      {}
    )

    assert_equal "misc/secret.wav", secret.instance_variable_get(:@noise)
    assert_equal "misc/talk.wav", talk.instance_variable_get(:@noise)
    assert_equal "misc/trigger1.wav", large_switch.instance_variable_get(:@noise)
    assert_nil silent.instance_variable_get(:@noise)
  end

  def test_trigger_multiple_plays_quake_selected_noise_when_fired
    trigger = entity("classname" => "trigger_multiple", "model" => "*1", "sounds" => "3")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)

    assert_equal ["misc/trigger1.wav"], sound_events.trigger_sounds
  end

  def test_trigger_once_uses_quake_sounds_key_for_noise
    trigger = entity("classname" => "trigger_once", "model" => "*1", "sounds" => "3")
    Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal "misc/trigger1.wav", trigger.instance_variable_get(:@noise)
  end

  def test_trigger_once_plays_quake_selected_noise_when_fired
    trigger = entity("classname" => "trigger_once", "model" => "*1", "sounds" => "2")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)

    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_targeted_trigger_multiple_fires_like_quake_multi_use
    relay = entity("classname" => "trigger_relay", "target" => "multi")
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "targetname" => "multi",
      "target" => "door1",
      "sounds" => "3"
    )
    door = entity("classname" => "func_door", "model" => "*2", "targetname" => "door1")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay, trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, trigger, door]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    assert_equal ["misc/trigger1.wav"], sound_events.trigger_sounds
    assert_in_delta 0.2, trigger.think_time
  end

  def test_targeted_trigger_multiple_does_not_refire_during_quake_wait
    relay = entity("classname" => "trigger_relay", "target" => "multi")
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "targetname" => "multi",
      "sounds" => "3",
      "wait" => "1"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay, trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, trigger]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: relay)
    brush.use_targets(relay, activator: relay)

    assert_equal ["misc/trigger1.wav"], sound_events.trigger_sounds
    assert_in_delta 1.0, trigger.think_time
  end

  def test_targeted_trigger_once_removes_after_quake_multi_use
    relay = entity("classname" => "trigger_relay", "target" => "once")
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "once",
      "target" => "door1"
    )
    door = entity("classname" => "func_door", "model" => "*2", "targetname" => "door1")
    brush = Quake::Game::BrushEntities.new(
      [relay, trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, trigger, door])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    refute trigger.removed?
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
    assert_in_delta 0.1, trigger.think_time

    brush.update(0.1, Vec3::ORIGIN)

    assert trigger.removed?
  end

  def test_targeted_trigger_once_does_not_refire_before_quake_remove_think
    relay = entity("classname" => "trigger_relay", "target" => "once")
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "once",
      "sounds" => "2"
    )
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay, trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, trigger]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: relay)
    brush.use_targets(relay, activator: relay)

    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
    refute trigger.removed?
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
    assert_in_delta 0.1, trigger.think_time
  end

  def test_trigger_multiple_treats_zero_wait_as_quake_default_wait
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "wait" => "0"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)

    assert_in_delta 0.2, trigger.think_time
    refute trigger.instance_variable_get(:@touch_disabled)
  end

  def test_trigger_multiple_does_not_refire_during_quake_wait
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1",
      "wait" => "1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)
    door.instance_variable_set(:@triggered, false)

    refute brush.touch_trigger(trigger, activator: player)

    refute door.instance_variable_get(:@triggered)
    assert_in_delta 1.0, trigger.think_time
  end

  def test_trigger_multiple_with_negative_wait_removes_after_firing_like_quake
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1",
      "wait" => "-1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )
    player = entity("classname" => "player")

    assert brush.touch_trigger(trigger, activator: player)

    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    assert trigger.instance_variable_get(:@touch_disabled)
    refute trigger.instance_variable_get(:@removed)
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
    assert_in_delta 0.1, trigger.think_time

    brush.update(0.1, Vec3::ORIGIN)

    assert trigger.instance_variable_get(:@removed)
  end

  def test_trigger_brushes_apply_quake_inittrigger_state
    triggers = [
      entity("classname" => "trigger_once", "model" => "*1"),
      entity("classname" => "trigger_multiple", "model" => "*2"),
      entity("classname" => "trigger_secret", "model" => "*3"),
      entity("classname" => "trigger_teleport", "model" => "*4", "target" => "dest"),
      entity("classname" => "trigger_changelevel", "model" => "*5", "map" => "e1m2"),
      entity("classname" => "trigger_hurt", "model" => "*6"),
      entity("classname" => "trigger_push", "model" => "*7"),
      entity("classname" => "trigger_monsterjump", "model" => "*8"),
      entity("classname" => "trigger_onlyregistered", "model" => "*9")
    ]

    Quake::Game::BrushEntities.new(
      triggers, level_with_models(9, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    triggers.each do |trigger|
      assert_equal 1, trigger.instance_variable_get(:@solid)
      assert_equal 0, trigger.instance_variable_get(:@movetype)
      assert_equal "", trigger["model"]
      assert_nil trigger.model_index
      refute trigger.brush_entity?
    end

    assert_equal :teleport_touch, triggers[3].instance_variable_get(:@touch)
    assert_equal :teleport_use, triggers[3].instance_variable_get(:@use)
    assert_equal :changelevel_touch, triggers[4].instance_variable_get(:@touch)
    assert_equal :hurt_touch, triggers[5].instance_variable_get(:@touch)
    assert_equal :trigger_push_touch, triggers[6].instance_variable_get(:@touch)
    assert_equal :trigger_monsterjump_touch, triggers[7].instance_variable_get(:@touch)
    assert_equal :trigger_onlyregistered_touch, triggers[8].instance_variable_get(:@touch)
  end

  def test_inittrigger_sets_quake_movedir_and_clears_angles
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "angles" => "0 90 0"
    )

    Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_vec3 Vec3.new(0.0, 1.0, 0.0), trigger.move_dir
    assert_equal Vec3::ORIGIN, trigger.angles
    assert_nil trigger.model_index
  end

  def test_trigger_setskill_removes_itself_on_spawn_like_quake
    trigger = entity(
      "classname" => "trigger_setskill",
      "model" => "*1",
      "message" => "2"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    touched = []
    brush.check_triggers(Vec3.new(8.0, 8.0, 8.0)) { |ent| touched << ent }

    assert trigger.instance_variable_get(:@removed)
    assert trigger.instance_variable_get(:@touch_disabled)
    assert_empty touched
  end

  def test_trigger_secret_sets_quake_defaults_and_counts_total
    trigger = entity(
      "classname" => "trigger_secret",
      "model" => "*1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal 1, brush.total_secrets
    assert_equal(-1.0, trigger.wait)
    assert_equal "You found a secret area!", trigger.message
    assert_equal 1, trigger.sounds
    assert_equal "misc/secret.wav", trigger.instance_variable_get(:@noise)
    assert_equal :multi_use, trigger.instance_variable_get(:@use)
    assert_equal :multi_touch, trigger.instance_variable_get(:@touch)
  end

  def test_trigger_once_sets_quake_multi_use_and_touch_callbacks
    trigger = entity(
      "classname" => "trigger_once",
      "model" => "*1"
    )

    Quake::Game::BrushEntities.new(
      [trigger], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal(-1.0, trigger.wait)
    assert_equal :multi_use, trigger.instance_variable_get(:@use)
    assert_equal :multi_touch, trigger.instance_variable_get(:@touch)
  end

  def test_trigger_secret_touch_counts_found_fires_targets_and_removes
    trigger = entity(
      "classname" => "trigger_secret",
      "model" => "*1",
      "target" => "door1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    sound_events = SecretSoundEvents.new
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door]),
      sound_events: sound_events
    )

    assert brush.touch_trigger(trigger, activator: player)

    assert_equal 1, brush.found_secrets
    assert_equal [trigger], sound_events.secret_entities
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    assert trigger.instance_variable_get(:@touch_disabled)
    refute trigger.instance_variable_get(:@removed)
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
    assert_in_delta 0.1, trigger.think_time

    brush.update(0.1, Vec3::ORIGIN)

    assert trigger.instance_variable_get(:@removed)
  end

  def test_trigger_secret_does_not_refire_before_quake_remove_think
    trigger = entity(
      "classname" => "trigger_secret",
      "model" => "*1"
    )
    sound_events = SecretSoundEvents.new
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {},
      sound_events: sound_events
    )

    assert brush.touch_trigger(trigger, activator: player)
    refute brush.touch_trigger(trigger, activator: player)

    assert_equal 1, brush.found_secrets
    assert_equal [trigger], sound_events.secret_entities
    assert trigger.instance_variable_get(:@touch_disabled)
    assert_equal :sub_remove, trigger.instance_variable_get(:@think)
  end

  def test_notouch_trigger_secret_is_not_fired_by_touch_like_quake_multi
    trigger = entity(
      "classname" => "trigger_secret",
      "model" => "*1",
      "target" => "door1",
      "spawnflags" => "1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )

    touched = []
    brush.check_triggers(Vec3.new(8.0, 8.0, 8.0)) { |ent| touched << ent }

    assert_nil trigger.instance_variable_get(:@touch)
    assert_empty touched
    assert_equal 0, brush.found_secrets
    refute door.instance_variable_get(:@triggered)
  end

  def test_trigger_secret_ignores_non_player_activator_like_quake
    trigger = entity(
      "classname" => "trigger_secret",
      "model" => "*1",
      "target" => "door1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    monster = entity("classname" => "monster_army", "health" => "30")
    brush = Quake::Game::BrushEntities.new(
      [trigger, door, monster], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door, monster])
    )

    refute brush.touch_trigger(trigger, activator: monster)

    assert_equal 0, brush.found_secrets
    refute door.instance_variable_get(:@triggered)
    refute trigger.instance_variable_get(:@touch_disabled)
    refute trigger.instance_variable_get(:@removed)
  end

  def test_trigger_secret_sounds_two_uses_quake_talk_sound
    trigger = entity(
      "classname" => "trigger_secret",
      "model" => "*1",
      "sounds" => "2"
    )

    Quake::Game::BrushEntities.new(
      [trigger], level_with_model(size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal "misc/talk.wav", trigger.instance_variable_get(:@noise)
  end

  def test_trigger_onlyregistered_does_not_fire_targets_when_unregistered
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "target" => "door1",
      "message" => "You need the registered version"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [trigger, door, player], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door, player])
    )

    assert brush.touch_trigger(trigger, activator: player)

    refute door.instance_variable_get(:@triggered)
    refute trigger.instance_variable_get(:@removed)
    assert_equal "You need the registered version", trigger.message
    assert_in_delta 2.0, trigger.instance_variable_get(:@attack_finished)
  end

  def test_trigger_onlyregistered_centerprints_unregistered_message_to_player_like_quake
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "message" => "You need the registered version"
    )
    player = entity("classname" => "player")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger]), sound_events: sound_events
    )

    assert brush.touch_trigger(trigger, activator: player)

    assert_equal "You need the registered version", player.instance_variable_get(:@centerprint)
    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_trigger_onlyregistered_empty_message_does_not_play_quake_talk_sound
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "message" => ""
    )
    player = entity("classname" => "player")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger]), sound_events: sound_events
    )

    assert brush.touch_trigger(trigger, activator: player)

    assert_nil player.instance_variable_get(:@centerprint)
    assert_empty sound_events.trigger_sounds
  end

  def test_trigger_onlyregistered_ignores_non_player_activator_like_quake
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "message" => "You need the registered version"
    )
    monster = entity("classname" => "monster_army")
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    refute brush.touch_trigger(trigger, activator: monster)

    assert_nil monster.instance_variable_get(:@centerprint)
    assert_nil trigger.instance_variable_get(:@attack_finished)
  end

  def test_trigger_onlyregistered_throttles_unregistered_touches_like_quake
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "message" => "You need the registered version"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [trigger, player], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, player])
    )

    assert brush.touch_trigger(trigger, activator: player)
    first_finished = trigger.instance_variable_get(:@attack_finished)
    brush.update(1.0, Vec3::ORIGIN)
    assert brush.touch_trigger(trigger, activator: player)

    assert_equal first_finished, trigger.instance_variable_get(:@attack_finished)
  end

  def test_trigger_onlyregistered_reactivates_at_quake_attack_finished_boundary
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "message" => "You need the registered version"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [trigger, player], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, player])
    )

    assert brush.touch_trigger(trigger, activator: player)
    assert_in_delta 2.0, trigger.instance_variable_get(:@attack_finished)

    brush.update(2.0, Vec3::ORIGIN)
    assert brush.touch_trigger(trigger, activator: player)

    assert_in_delta 4.0, trigger.instance_variable_get(:@attack_finished)
  end

  def test_trigger_onlyregistered_fires_targets_and_removes_when_registered
    trigger = entity(
      "classname" => "trigger_onlyregistered",
      "model" => "*1",
      "target" => "door1",
      "message" => "Registered only"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [trigger, door, player], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door, player]),
      registered: true
    )

    assert brush.touch_trigger(trigger, activator: player)

    assert_equal "", trigger.message
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    assert trigger.instance_variable_get(:@removed)
    assert trigger.instance_variable_get(:@touch_disabled)
  end

  def test_trigger_monsterjump_launches_grounded_walk_monster_like_quake
    trigger = entity(
      "classname" => "trigger_monsterjump",
      "model" => "*1",
      "angle" => "90",
      "speed" => "320",
      "height" => "480"
    )
    monster = entity(
      "classname" => "monster_army",
      "flags" => Quake::Game::BrushEntities::FL_ONGROUND.to_s,
      "velocity" => "1 2 3"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert brush.touch_trigger(trigger, activator: monster)

    assert_in_delta 0.0, monster.velocity.x
    assert_in_delta 320.0, monster.velocity.y
    assert_in_delta 480.0, monster.velocity.z
    assert_equal Quake::Game::BrushEntities::FL_MONSTER, monster.flags
  end

  def test_trigger_monsterjump_defaults_speed_and_height_like_quake
    trigger = entity(
      "classname" => "trigger_monsterjump",
      "model" => "*1",
      "angle" => "90"
    )
    monster = entity(
      "classname" => "monster_army",
      "flags" => Quake::Game::BrushEntities::FL_ONGROUND.to_s
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert_equal 200.0, trigger.speed
    assert_equal 200.0, trigger.height
    assert brush.touch_trigger(trigger, activator: monster)
    assert_in_delta 0.0, monster.velocity.x
    assert_in_delta 200.0, monster.velocity.y
    assert_in_delta 200.0, monster.velocity.z
  end

  def test_trigger_monsterjump_treats_zero_speed_and_height_as_quake_defaults
    trigger = entity(
      "classname" => "trigger_monsterjump",
      "model" => "*1",
      "angle" => "90",
      "speed" => "0",
      "height" => "0"
    )
    monster = entity(
      "classname" => "monster_army",
      "flags" => Quake::Game::BrushEntities::FL_ONGROUND.to_s
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert_equal 200.0, trigger.speed
    assert_equal 200.0, trigger.height
    assert brush.touch_trigger(trigger, activator: monster)
    assert_in_delta 200.0, monster.velocity.y
    assert_in_delta 200.0, monster.velocity.z
  end

  def test_trigger_monsterjump_airborne_monster_keeps_z_velocity_like_quake
    trigger = entity(
      "classname" => "trigger_monsterjump",
      "model" => "*1",
      "angle" => "0",
      "speed" => "320",
      "height" => "480"
    )
    monster = entity(
      "classname" => "monster_army",
      "velocity" => "1 2 -90"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert brush.touch_trigger(trigger, activator: monster)

    assert_in_delta 320.0, monster.velocity.x
    assert_in_delta 0.0, monster.velocity.y
    assert_in_delta(-90.0, monster.velocity.z)
    assert_equal Quake::Game::BrushEntities::FL_MONSTER, monster.flags
  end

  def test_trigger_monsterjump_uses_quake_angles_movedir
    trigger = entity(
      "classname" => "trigger_monsterjump",
      "model" => "*1",
      "angles" => "0 90 0",
      "speed" => "320",
      "height" => "480"
    )
    monster = entity(
      "classname" => "monster_army",
      "flags" => Quake::Game::BrushEntities::FL_ONGROUND.to_s,
      "velocity" => "1 2 3"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert brush.touch_trigger(trigger, activator: monster)

    assert_in_delta 0.0, monster.velocity.x
    assert_in_delta 320.0, monster.velocity.y
    assert_in_delta 480.0, monster.velocity.z
  end

  def test_trigger_monsterjump_ignores_non_walking_monsters_like_quake
    trigger = entity(
      "classname" => "trigger_monsterjump",
      "model" => "*1",
      "angle" => "0"
    )
    player = entity("classname" => "player", "flags" => "0", "velocity" => "1 2 3")
    flying_monster = entity(
      "classname" => "monster_wizard",
      "velocity" => "4 5 6"
    )
    swimming_monster = entity(
      "classname" => "monster_fish",
      "velocity" => "7 8 9"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, player, flying_monster, swimming_monster],
      level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, player, flying_monster, swimming_monster])
    )

    refute brush.touch_trigger(trigger, activator: player)
    refute brush.touch_trigger(trigger, activator: flying_monster)
    refute brush.touch_trigger(trigger, activator: swimming_monster)

    assert_equal Vec3.new(1.0, 2.0, 3.0), player.velocity
    assert_equal Vec3.new(4.0, 5.0, 6.0), flying_monster.velocity
    assert_equal Vec3.new(7.0, 8.0, 9.0), swimming_monster.velocity
  end

  def test_trigger_push_pushes_grenade_without_health_like_quake
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "90",
      "speed" => "500"
    )
    grenade = entity("classname" => "grenade")
    brush = Quake::Game::BrushEntities.new(
      [trigger, grenade], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, grenade])
    )

    assert brush.touch_trigger(trigger, activator: grenade)

    assert_in_delta 0.0, grenade.velocity.x
    assert_in_delta 5000.0, grenade.velocity.y
    assert_in_delta 0.0, grenade.velocity.z
  end

  def test_trigger_push_defaults_speed_like_quake
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "90"
    )
    grenade = entity("classname" => "grenade")
    brush = Quake::Game::BrushEntities.new(
      [trigger, grenade], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, grenade])
    )

    assert_equal 1000.0, trigger.speed
    assert brush.touch_trigger(trigger, activator: grenade)
    assert_in_delta 0.0, grenade.velocity.x
    assert_in_delta 10_000.0, grenade.velocity.y
    assert_in_delta 0.0, grenade.velocity.z
  end

  def test_trigger_push_treats_zero_speed_as_quake_default
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "90",
      "speed" => "0"
    )
    grenade = entity("classname" => "grenade")
    brush = Quake::Game::BrushEntities.new(
      [trigger, grenade], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, grenade])
    )

    assert_equal 1000.0, trigger.speed
    assert brush.touch_trigger(trigger, activator: grenade)
    assert_in_delta 10_000.0, grenade.velocity.y
  end

  def test_trigger_push_without_authored_direction_uses_quake_zero_movedir
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "speed" => "500"
    )
    grenade = entity("classname" => "grenade", "velocity" => "1 2 3")
    brush = Quake::Game::BrushEntities.new(
      [trigger, grenade], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, grenade])
    )

    assert brush.touch_trigger(trigger, activator: grenade)

    assert_equal Vec3::ORIGIN, grenade.velocity
  end

  def test_trigger_push_pushes_living_entity_and_removes_push_once_like_quake
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "90",
      "speed" => "300",
      "spawnflags" => "1"
    )
    monster = entity("classname" => "monster_army", "health" => "30")
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert brush.touch_trigger(trigger, activator: monster)

    assert_in_delta 0.0, monster.velocity.x
    assert_in_delta 3000.0, monster.velocity.y
    assert_in_delta 0.0, monster.velocity.z
    assert trigger.removed?
    assert trigger.instance_variable_get(:@touch_disabled)
  end

  def test_trigger_push_player_windfly_sound_uses_quake_fly_sound_cooldown
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "90",
      "speed" => "300"
    )
    player = entity("classname" => "player", "health" => "100")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [trigger, player], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, player]),
      sound_events: sound_events
    )

    brush.instance_variable_set(:@time, 1.0)
    assert brush.touch_trigger(trigger, activator: player)
    brush.instance_variable_set(:@time, 2.49)
    assert brush.touch_trigger(trigger, activator: player)
    brush.instance_variable_set(:@time, 2.51)
    assert brush.touch_trigger(trigger, activator: player)

    assert_equal 2, sound_events.trigger_push_players
    assert_in_delta 4.01, player.instance_variable_get(:@fly_sound)
  end

  def test_trigger_push_ignores_dead_non_grenade_entity_like_quake
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "0",
      "speed" => "300"
    )
    corpse = entity("classname" => "monster_army", "health" => "0", "velocity" => "1 2 3")
    brush = Quake::Game::BrushEntities.new(
      [trigger, corpse], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, corpse])
    )

    refute brush.touch_trigger(trigger, activator: corpse)

    assert_equal Vec3.new(1.0, 2.0, 3.0), corpse.velocity
    refute trigger.removed?
  end

  def test_trigger_push_once_removes_even_when_quake_touch_does_not_push
    trigger = entity(
      "classname" => "trigger_push",
      "model" => "*1",
      "angle" => "0",
      "speed" => "300",
      "spawnflags" => "1"
    )
    corpse = entity("classname" => "monster_army", "health" => "0", "velocity" => "1 2 3")
    brush = Quake::Game::BrushEntities.new(
      [trigger, corpse], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, corpse])
    )

    refute brush.touch_trigger(trigger, activator: corpse)

    assert_equal Vec3.new(1.0, 2.0, 3.0), corpse.velocity
    assert trigger.removed?
    assert trigger.instance_variable_get(:@touch_disabled)
  end

  def test_trigger_hurt_damages_damageable_entity_like_quake
    trigger = entity(
      "classname" => "trigger_hurt",
      "model" => "*1",
      "dmg" => "12"
    )
    monster = entity("classname" => "monster_army", "health" => "30")
    brush = Quake::Game::BrushEntities.new(
      [trigger, monster], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, monster])
    )

    assert brush.touch_trigger(trigger, activator: monster)

    assert_equal 18.0, monster.health
    assert_equal 0, trigger.instance_variable_get(:@solid)
    assert_equal :hurt_on, trigger.instance_variable_get(:@think)
    assert trigger.instance_variable_get(:@touch_disabled)
    assert_in_delta 1.0, trigger.think_time
  end

  def test_trigger_hurt_ignores_non_damageable_entity_like_quake
    trigger = entity(
      "classname" => "trigger_hurt",
      "model" => "*1"
    )
    notnull = entity("classname" => "info_notnull", "health" => "30")
    brush = Quake::Game::BrushEntities.new(
      [trigger, notnull], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, notnull])
    )

    refute brush.touch_trigger(trigger, activator: notnull)

    assert_equal 30.0, notnull.health
    assert_equal 1, trigger.instance_variable_get(:@solid)
    refute trigger.instance_variable_get(:@touch_disabled)
    assert_equal 0.0, trigger.think_time
  end

  def test_trigger_hurt_uses_quake_takedamage_gate_even_without_positive_health
    trigger = entity(
      "classname" => "trigger_hurt",
      "model" => "*1",
      "dmg" => "12"
    )
    target = entity("classname" => "info_notnull", "health" => "0", "takedamage" => "1")
    brush = Quake::Game::BrushEntities.new(
      [trigger, target], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, target])
    )

    assert brush.touch_trigger(trigger, activator: target)

    assert_equal(-12.0, target.health)
    assert_equal 0, trigger.instance_variable_get(:@solid)
    assert_equal :hurt_on, trigger.instance_variable_get(:@think)
    assert trigger.instance_variable_get(:@touch_disabled)
    assert_in_delta 1.0, trigger.think_time
  end

  def test_trigger_hurt_reenables_touch_after_quake_hurt_on_delay
    trigger = entity(
      "classname" => "trigger_hurt",
      "model" => "*1"
    )
    trigger.think_time = 1.0
    trigger.instance_variable_set(:@touch_disabled, true)
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    brush.update(0.99, Vec3::ORIGIN)

    assert trigger.instance_variable_get(:@touch_disabled)

    brush.update(0.01, Vec3::ORIGIN)

    refute trigger.instance_variable_get(:@touch_disabled)
    assert_equal 1, trigger.instance_variable_get(:@solid)
    assert_equal(-1.0, trigger.think_time)
  end

  def test_trigger_hurt_zero_damage_uses_quake_default_on_spawn
    trigger = entity(
      "classname" => "trigger_hurt",
      "model" => "*1",
      "dmg" => "0"
    )

    Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal "5", trigger["dmg"]
  end

  def test_health_trigger_multiple_is_not_fired_by_touch
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1",
      "health" => "10"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )

    touched = []
    brush.check_triggers(Vec3.new(8.0, 8.0, 8.0)) { |ent| touched << ent }

    assert_empty touched
    refute door.instance_variable_get(:@triggered)
    assert_equal :multi_use, trigger.instance_variable_get(:@use)
    assert_nil trigger.instance_variable_get(:@touch)
    assert_equal 10.0, trigger.instance_variable_get(:@max_health)
    assert_equal :multi_killed, trigger.instance_variable_get(:@th_die)
  end

  def test_health_notouch_trigger_multiple_raises_quake_spawn_error
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "health" => "10",
      "spawnflags" => "1"
    )

    error = assert_raises(RuntimeError) do
      Quake::Game::BrushEntities.new(
        [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
      )
    end

    assert_equal "health and notouch don't make sense", error.message
  end

  def test_health_trigger_multiple_fires_when_killed_and_restores_after_wait
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1",
      "health" => "10",
      "wait" => "0.5"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )

    assert_equal 2, trigger.instance_variable_get(:@solid)
    assert_equal 1, trigger.instance_variable_get(:@takedamage)

    assert brush.damage_trigger(trigger, 10.0, activator: trigger)

    assert_equal 0.0, trigger.health
    assert_equal 0, trigger.instance_variable_get(:@takedamage)
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)

    brush.update(0.5, Vec3::ORIGIN)

    assert_equal 10.0, trigger.health
    assert_equal 2, trigger.instance_variable_get(:@solid)
    assert_equal 1, trigger.instance_variable_get(:@takedamage)
  end

  def test_health_trigger_multiple_keeps_quake_overkill_health_until_wait
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "target" => "door1",
      "health" => "10",
      "wait" => "0.5"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, door])
    )

    assert brush.damage_trigger(trigger, 15.0, activator: trigger)

    assert_equal(-5.0, trigger.health)
    assert_equal 0, trigger.instance_variable_get(:@takedamage)
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)

    brush.update(0.5, Vec3::ORIGIN)

    assert_equal 10.0, trigger.health
    assert_equal 1, trigger.instance_variable_get(:@takedamage)
  end

  def test_health_trigger_multiple_clamps_quake_overkill_health
    trigger = entity(
      "classname" => "trigger_multiple",
      "model" => "*1",
      "health" => "10",
      "wait" => "0.5"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    assert brush.damage_trigger(trigger, 150.0, activator: trigger)

    assert_equal(-99.0, trigger.health)
  end

  def test_use_targets_honors_killtarget
    trigger = entity(
      "classname" => "trigger_relay",
      "killtarget" => "remove_me"
    )
    victim = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "remove_me"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, victim], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, victim])
    )

    brush.use_targets(trigger, activator: trigger)

    assert victim.instance_variable_get(:@removed)
    assert victim.instance_variable_get(:@touch_disabled)
  end

  def test_use_targets_with_killtarget_returns_before_firing_target_like_quake
    trigger = entity(
      "classname" => "trigger_relay",
      "killtarget" => "remove_me",
      "target" => "door1"
    )
    victim = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "remove_me"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*2",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, victim, door], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, victim, door])
    )

    brush.use_targets(trigger, activator: trigger)

    assert victim.instance_variable_get(:@removed)
    refute door.instance_variable_get(:@triggered)
    assert_equal :idle, door.state
  end

  def test_use_targets_with_missing_target_returns_like_quake
    trigger = entity(
      "classname" => "trigger_relay",
      "target" => "missing"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger])
    )

    brush.use_targets(trigger, activator: trigger)

    refute trigger.removed?
  end

  def test_use_targets_ignores_target_without_quake_use_function
    trigger = entity(
      "classname" => "trigger_relay",
      "target" => "inert"
    )
    inert = entity(
      "classname" => "info_notnull",
      "targetname" => "inert"
    )
    brush = Quake::Game::BrushEntities.new(
      [trigger, inert], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([trigger, inert])
    )

    brush.use_targets(trigger, activator: trigger)

    refute inert.instance_variable_get(:@triggered)
    refute inert.removed?
  end

  def test_trigger_relay_records_quake_sub_use_targets_callback
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "door1"
    )

    Quake::Game::BrushEntities.new(
      [relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal :SUB_UseTargets, relay.instance_variable_get(:@use)
  end

  def test_use_targets_centerprints_quake_message_to_player_activator
    relay = entity(
      "classname" => "trigger_relay",
      "message" => "A secret door opens"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay])
    )

    brush.use_targets(relay, activator: player)

    assert_equal "A secret door opens", player.instance_variable_get(:@centerprint)
  end

  def test_use_targets_message_plays_quake_default_talk_sound_without_source_noise
    relay = entity(
      "classname" => "trigger_relay",
      "message" => "A secret door opens"
    )
    player = entity("classname" => "player")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: player)

    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_use_targets_message_does_not_play_default_talk_sound_with_source_noise
    relay = entity(
      "classname" => "trigger_relay",
      "message" => "A secret door opens"
    )
    relay.instance_variable_set(:@noise, "misc/secret.wav")
    player = entity("classname" => "player")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: player)

    assert_empty sound_events.trigger_sounds
  end

  def test_use_targets_delays_quake_message_until_delayed_use_fires
    relay = entity(
      "classname" => "trigger_relay",
      "message" => "Delayed message",
      "delay" => "0.25"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay])
    )

    brush.use_targets(relay, activator: player)
    brush.update(0.24, Vec3::ORIGIN)

    assert_nil player.instance_variable_get(:@centerprint)

    brush.update(0.01, Vec3::ORIGIN)

    assert_equal "Delayed message", player.instance_variable_get(:@centerprint)
  end

  def test_delayed_use_message_plays_quake_default_talk_sound_even_when_source_had_noise
    relay = entity(
      "classname" => "trigger_relay",
      "message" => "Delayed message",
      "delay" => "0.25"
    )
    relay.instance_variable_set(:@noise, "misc/secret.wav")
    player = entity("classname" => "player")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay]), sound_events: sound_events
    )

    brush.use_targets(relay, activator: player)
    brush.update(0.25, Vec3::ORIGIN)

    assert_equal ["misc/talk.wav"], sound_events.trigger_sounds
  end

  def test_use_targets_honors_quake_delay_before_firing_targets
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "door1",
      "delay" => "0.5"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, door], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, door])
    )

    brush.use_targets(relay, activator: relay)
    brush.update(0.49, Vec3::ORIGIN)

    refute door.instance_variable_get(:@triggered)

    brush.update(0.01, Vec3::ORIGIN)

    assert_equal :opening, door.state
  end

  def test_use_targets_treats_negative_delay_as_quake_delayed_use
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "door1",
      "delay" => "-0.25"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, door], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, door])
    )

    brush.use_targets(relay, activator: relay)

    refute door.instance_variable_get(:@triggered)

    brush.update(0.0, Vec3::ORIGIN)

    assert_equal :opening, door.state
  end

  def test_use_targets_honors_quake_delay_before_killtarget
    relay = entity(
      "classname" => "trigger_relay",
      "killtarget" => "remove_me",
      "delay" => "0.25"
    )
    victim = entity(
      "classname" => "trigger_once",
      "model" => "*1",
      "targetname" => "remove_me"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, victim], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, victim])
    )

    brush.use_targets(relay, activator: relay)
    brush.update(0.24, Vec3::ORIGIN)

    refute victim.instance_variable_get(:@removed)
    refute victim.instance_variable_get(:@touch_disabled)

    brush.update(0.01, Vec3::ORIGIN)

    assert victim.instance_variable_get(:@removed)
    assert victim.instance_variable_get(:@touch_disabled)
  end

  def test_use_targets_toggles_func_wall_frame_like_quake
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "wall"
    )
    wall = entity(
      "classname" => "func_wall",
      "model" => "*1",
      "targetname" => "wall"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, wall], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, wall])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal 1, wall.frame
    refute wall.instance_variable_get(:@triggered)

    brush.use_targets(relay, activator: relay)

    assert_equal 0, wall.frame
  end

  def test_use_targets_ignores_inactive_quake_gate_without_use_callback
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "locked_episode"
    )
    gate = entity(
      "classname" => "func_episodegate",
      "model" => "*1",
      "targetname" => "locked_episode",
      "spawnflags" => "2"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, gate], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, gate]),
      serverflags: 0
    )

    brush.use_targets(relay, activator: relay)

    assert_equal 0, gate.frame
    assert_nil gate.instance_variable_get(:@use)
    refute gate.instance_variable_get(:@triggered)
  end

  def test_static_brush_models_clear_quake_angles_on_spawn
    wall = entity(
      "classname" => "func_wall",
      "model" => "*1",
      "angle" => "90",
      "angles" => "0 45 0"
    )
    illusionary = entity(
      "classname" => "func_illusionary",
      "model" => "*2",
      "angle" => "180",
      "angles" => "0 90 0"
    )

    Quake::Game::BrushEntities.new(
      [wall, illusionary], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)), {}
    )

    assert_equal 0.0, wall.angle
    assert_equal Vec3::ORIGIN, wall.angles
    assert_equal 0.0, illusionary.angle
    assert_equal Vec3::ORIGIN, illusionary.angles
    assert_equal 7, wall.instance_variable_get(:@movetype)
    assert_equal 4, wall.instance_variable_get(:@solid)
    assert_equal :func_wall_use, wall.instance_variable_get(:@use)
    assert_equal 0, illusionary.instance_variable_get(:@movetype)
    assert_equal 0, illusionary.instance_variable_get(:@solid)
    assert illusionary.instance_variable_get(:@static)
  end

  def test_use_targets_opens_named_teleporter_for_quake_retouch_window
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "teleporter"
    )
    teleporter = entity(
      "classname" => "trigger_teleport",
      "model" => "*1",
      "targetname" => "teleporter",
      "target" => "dest"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, teleporter], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, teleporter])
    )

    brush.update(1.0, Vec3::ORIGIN)
    brush.use_targets(relay, activator: relay)

    assert_in_delta 1.2, teleporter.think_time
    assert_equal :sub_null, teleporter.instance_variable_get(:@think)
    refute teleporter.instance_variable_get(:@triggered)
  end

  def test_trigger_teleport_requires_quake_target_on_spawn
    teleporter = entity(
      "classname" => "trigger_teleport",
      "model" => "*1"
    )

    assert_raises(RuntimeError) do
      Quake::Game::BrushEntities.new(
        [teleporter], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
      )
    end
  end

  def test_trigger_changelevel_requires_quake_map_on_spawn
    trigger = entity(
      "classname" => "trigger_changelevel",
      "model" => "*1"
    )

    error = assert_raises(RuntimeError) do
      Quake::Game::BrushEntities.new(
        [trigger], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)), {}
      )
    end

    assert_equal "chagnelevel trigger doesn't have map", error.message
  end

  def test_targeted_light_toggles_start_off_spawnflag_like_quake
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "light1"
    )
    light = entity(
      "classname" => "light",
      "targetname" => "light1",
      "style" => "32",
      "spawnflags" => "1"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, light], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, light])
    )
    light.lightstyle = "a"

    brush.use_targets(relay, activator: relay)

    assert_equal 0, light.spawnflags
    assert_equal "m", light.lightstyle
    assert_equal :light_use, light.instance_variable_get(:@use)
    refute light.instance_variable_get(:@triggered)

    brush.use_targets(relay, activator: relay)

    assert_equal 1, light.spawnflags
    assert_equal "a", light.lightstyle
    assert_equal :light_use, light.instance_variable_get(:@use)
  end

  def test_targeted_light_below_style_32_does_not_toggle_like_quake
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "light1"
    )
    light = entity(
      "classname" => "light",
      "targetname" => "light1",
      "style" => "10"
    )
    brush = Quake::Game::BrushEntities.new(
      [relay, light], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([relay, light])
    )

    brush.use_targets(relay, activator: relay)

    assert_equal 0, light.spawnflags
    assert_nil light.lightstyle
    refute light.instance_variable_get(:@triggered)
  end

  def test_episode_gate_stays_non_solid_until_matching_quake_serverflag_is_set
    open_gate = entity(
      "classname" => "func_episodegate",
      "model" => "*1",
      "angles" => "0 45 0",
      "spawnflags" => "2"
    )
    closed_gate = entity(
      "classname" => "func_episodegate",
      "model" => "*2",
      "spawnflags" => "2"
    )

    Quake::Game::BrushEntities.new(
      [open_gate], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)), {},
      serverflags: 0
    )
    Quake::Game::BrushEntities.new(
      [closed_gate], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)), {},
      serverflags: 2
    )

    refute open_gate.removed?
    assert_nil open_gate.model_index
    assert_equal 0, open_gate.instance_variable_get(:@movetype)
    assert_equal 0, open_gate.instance_variable_get(:@solid)
    assert_equal Vec3.new(0.0, 45.0, 0.0), open_gate.angles
    refute closed_gate.removed?
    assert_equal 2, closed_gate.model_index
  end

  def test_boss_gate_stays_non_solid_when_all_quake_episode_serverflags_are_set
    active_gate = entity(
      "classname" => "func_bossgate",
      "model" => "*1"
    )
    removed_gate = entity(
      "classname" => "func_bossgate",
      "model" => "*2",
      "angles" => "0 90 0"
    )

    Quake::Game::BrushEntities.new(
      [active_gate], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)), {},
      serverflags: 7
    )
    Quake::Game::BrushEntities.new(
      [removed_gate], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)), {},
      serverflags: 15
    )

    refute active_gate.removed?
    refute removed_gate.removed?
    assert_nil removed_gate.model_index
    assert_equal 0, removed_gate.instance_variable_get(:@movetype)
    assert_equal 0, removed_gate.instance_variable_get(:@solid)
    assert_equal Vec3.new(0.0, 90.0, 0.0), removed_gate.angles
  end

  def test_active_quake_gates_clear_angles_on_spawn
    episode = entity(
      "classname" => "func_episodegate",
      "model" => "*1",
      "spawnflags" => "2",
      "angle" => "90",
      "angles" => "0 45 0"
    )
    boss = entity(
      "classname" => "func_bossgate",
      "model" => "*2",
      "angle" => "180",
      "angles" => "0 90 0"
    )

    Quake::Game::BrushEntities.new(
      [episode, boss], level_with_models(2, size: Vec3.new(16.0, 16.0, 16.0)), {},
      serverflags: 2
    )

    assert_equal 0.0, episode.angle
    assert_equal Vec3::ORIGIN, episode.angles
    assert_equal 0.0, boss.angle
    assert_equal Vec3::ORIGIN, boss.angles
    assert_equal 7, episode.instance_variable_get(:@movetype)
    assert_equal 4, episode.instance_variable_get(:@solid)
    assert_equal :func_wall_use, episode.instance_variable_get(:@use)
    assert_equal 7, boss.instance_variable_get(:@movetype)
    assert_equal 4, boss.instance_variable_get(:@solid)
    assert_equal :func_wall_use, boss.instance_variable_get(:@use)
  end

  def test_trigger_counter_waits_for_default_two_uses
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "counter",
      "target" => "door1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "counter"
    )
    brush = Quake::Game::BrushEntities.new(
      [counter, door, relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([counter, door, relay])
    )

    assert_equal 2, counter.count
    assert_equal(-1.0, counter.wait)
    assert_equal :counter_use, counter.instance_variable_get(:@use)

    brush.use_targets(relay, activator: relay)
    refute door.instance_variable_get(:@triggered)
    assert_equal 1, counter.count

    brush.use_targets(relay, activator: relay)
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
    assert counter.instance_variable_get(:@touch_disabled)
    refute counter.instance_variable_get(:@removed)
    assert_equal :sub_remove, counter.instance_variable_get(:@think)
    assert_in_delta 0.1, counter.think_time

    brush.update(0.1, Vec3::ORIGIN)

    assert counter.instance_variable_get(:@removed)
  end

  def test_trigger_counter_prints_quake_remaining_and_complete_messages_to_player
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "counter",
      "target" => "door1",
      "count" => "3"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "counter"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [counter, door, relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([counter, door, relay])
    )

    brush.use_targets(relay, activator: player)
    assert_equal "Only 2 more to go...", player.instance_variable_get(:@centerprint)

    brush.use_targets(relay, activator: player)
    assert_equal "Only 1 more to go...", player.instance_variable_get(:@centerprint)

    brush.use_targets(relay, activator: player)
    assert_equal "Sequence completed!", player.instance_variable_get(:@centerprint)
    assert_equal :opening, door.state
    refute door.instance_variable_get(:@triggered)
  end

  def test_trigger_counter_remaining_message_for_four_or_more_matches_quake
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "counter",
      "count" => "5"
    )
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "counter"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [counter, relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([counter, relay])
    )

    brush.use_targets(relay, activator: player)

    assert_equal "There are more to go...", player.instance_variable_get(:@centerprint)
  end

  def test_trigger_counter_remaining_message_for_three_matches_quake
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "counter",
      "count" => "4"
    )
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "counter"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [counter, relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([counter, relay])
    )

    brush.use_targets(relay, activator: player)

    assert_equal "Only 3 more to go...", player.instance_variable_get(:@centerprint)
  end

  def test_trigger_counter_nomessage_spawnflag_suppresses_quake_messages
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "counter",
      "count" => "2",
      "spawnflags" => "1"
    )
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "counter"
    )
    player = entity("classname" => "player")
    brush = Quake::Game::BrushEntities.new(
      [counter, relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([counter, relay])
    )

    brush.use_targets(relay, activator: player)
    brush.use_targets(relay, activator: player)

    assert_nil player.instance_variable_get(:@centerprint)
  end

  def test_trigger_counter_completion_uses_quake_multi_trigger_path
    counter = entity(
      "classname" => "trigger_counter",
      "targetname" => "counter",
      "target" => "door1",
      "count" => "1"
    )
    door = entity(
      "classname" => "func_door",
      "model" => "*1",
      "targetname" => "door1"
    )
    relay = entity(
      "classname" => "trigger_relay",
      "target" => "counter"
    )
    player = entity("classname" => "player")
    sound_events = TriggerSoundEvents.new
    brush = Quake::Game::BrushEntities.new(
      [counter, door, relay], level_with_models(1, size: Vec3.new(16.0, 16.0, 16.0)),
      target_map([counter, door, relay]), sound_events: sound_events
    )
    counter.instance_variable_set(:@noise, "misc/trigger1.wav")

    brush.use_targets(relay, activator: player)

    assert_equal "Sequence completed!", player.instance_variable_get(:@centerprint)
    assert_same player, counter.instance_variable_get(:@enemy)
    assert_equal ["misc/trigger1.wav"], sound_events.trigger_sounds
    assert_equal :opening, door.state
    assert counter.instance_variable_get(:@touch_disabled)
    assert_equal :sub_remove, counter.instance_variable_get(:@think)
    assert_in_delta 0.1, counter.think_time
  end

  private

  def entity(properties)
    Quake::Entity.new(properties)
  end

  def level_with_model(size:)
    level_with_models(1, size: size)
  end

  def level_with_models(count, size:)
    mins = Vec3.new(0.0, 0.0, 0.0)
    maxs = size
    models = [nil]
    count.times do
      models << Model.new(
        mins: mins,
        maxs: maxs,
        origin: Vec3::ORIGIN,
        head_nodes: [0, 0, 0, 0],
        vis_leafs: 0,
        first_face: 0,
        num_faces: 0
      )
    end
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

  def target_map(entities)
    Quake::EntityParser.build_target_map(entities)
  end

  def assert_vec3(expected, actual)
    assert_in_delta expected.x, actual.x
    assert_in_delta expected.y, actual.y
    assert_in_delta expected.z, actual.z
  end

  class SecretSoundEvents
    attr_reader :secret_entities

    def initialize
      @secret_entities = []
    end

    def on_trigger_secret(entity)
      @secret_entities << entity
    end
  end

  class TriggerSoundEvents
    attr_reader :trigger_sounds, :trigger_push_players

    def initialize
      @trigger_sounds = []
      @trigger_push_players = 0
    end

    def on_trigger(entity)
      @trigger_sounds << entity.instance_variable_get(:@noise)
    end

    def on_trigger_push_player
      @trigger_push_players += 1
    end
  end
end
