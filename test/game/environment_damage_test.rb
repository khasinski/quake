# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/physics/player"
require_relative "../../lib/quake/game/engine"

class EnvironmentDamageTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_lava_applies_quake_damage_by_water_level
    engine = build_engine
    engine.player.water_level = 2
    engine.player.water_type = Quake::Physics::CONTENTS_LAVA
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal 80, engine.player_state.health
  end

  def test_lava_damage_repeats_after_quake_interval_without_biosuit
    engine = build_engine
    engine.player.water_level = 1
    engine.player.water_type = Quake::Physics::CONTENTS_LAVA

    engine.game_time = 1.0
    engine.send(:apply_environment_damage)
    engine.game_time = 1.1
    engine.send(:apply_environment_damage)
    engine.game_time = 1.21
    engine.send(:apply_environment_damage)

    assert_equal 80, engine.player_state.health
  end

  def test_lava_entry_resets_quake_damage_time_after_first_damage
    engine = build_engine
    engine.player.water_level = 1
    engine.player.water_type = Quake::Physics::CONTENTS_LAVA

    engine.game_time = 1.0
    engine.send(:apply_environment_damage)

    assert_equal 90, engine.player_state.health
    assert_equal 0.0, engine.instance_variable_get(:@environment_damage_time)

    engine.game_time = 1.01
    engine.send(:apply_environment_damage)

    assert_equal 80, engine.player_state.health
    assert_in_delta 1.21, engine.instance_variable_get(:@environment_damage_time)
  end

  def test_biosuit_slows_lava_damage_to_quake_one_second_interval
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 1
    engine.player.water_type = Quake::Physics::CONTENTS_LAVA

    engine.game_time = 1.0
    engine.send(:apply_environment_damage)
    engine.game_time = 1.5
    engine.send(:apply_environment_damage)
    engine.game_time = 2.01
    engine.send(:apply_environment_damage)

    assert_equal 80, engine.player_state.health
  end

  def test_biosuit_finish_frame_uses_quake_fast_lava_damage_interval
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 1
    engine.player.water_type = Quake::Physics::CONTENTS_LAVA
    engine.instance_variable_set(:@player_in_water, true)

    engine.game_time = 30.0
    engine.send(:apply_environment_damage)

    assert_equal 90, engine.player_state.health
    assert_in_delta 30.2, engine.instance_variable_get(:@environment_damage_time)
  end

  def test_slime_damage_is_blocked_by_active_biosuit
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal 100, engine.player_state.health
  end

  def test_slime_damage_is_blocked_at_quake_biosuit_finish_time
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.instance_variable_set(:@air_finished, 42.0)
    engine.game_time = 30.0

    engine.send(:apply_environment_damage)

    assert_equal 100, engine.player_state.health
  end

  def test_slime_damage_resumes_after_quake_biosuit_finish_time
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.instance_variable_set(:@air_finished, 42.0)
    engine.game_time = 30.01

    engine.send(:apply_environment_damage)

    assert_equal 88, engine.player_state.health
  end

  def test_slime_applies_quake_damage_without_biosuit
    engine = build_engine
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal 88, engine.player_state.health
  end

  def test_not_fully_underwater_resets_quake_air_timer
    engine = build_engine
    engine.player.water_level = 2
    engine.game_time = 5.0

    engine.send(:apply_environment_damage)

    assert_equal 17.0, engine.instance_variable_get(:@air_finished)
  end

  def test_drowning_starts_after_quake_air_time_and_escalates_each_second
    engine = build_engine
    engine.player.water_level = 3
    engine.instance_variable_set(:@air_finished, 0.0)

    engine.game_time = 1.0
    engine.send(:apply_environment_damage)
    engine.game_time = 1.5
    engine.send(:apply_environment_damage)
    engine.game_time = 2.01
    engine.send(:apply_environment_damage)

    assert_equal 90, engine.player_state.health
  end

  def test_drowning_damage_wraps_to_quake_ten_after_fifteen
    engine = build_engine
    engine.player.water_level = 3
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@drown_damage, 14.0)
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal 90, engine.player_state.health
  end

  def test_drowning_damage_plays_quake_drowning_pain_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@player_in_water, true)
    engine.game_time = 1.0

    engine.stub(:rand, 0.6) { engine.send(:apply_environment_damage) }

    assert_equal [:drown1], sound_events.player_events
  end

  # player.qc PainSound: the drown branch requires watertype water, so
  # drowning inside slime plays the lburn sounds instead
  def test_drowning_damage_in_slime_plays_quake_burn_pain_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@player_in_water, true)
    engine.game_time = 1.0

    engine.stub(:rand, 0.6) { engine.send(:apply_environment_damage) }

    assert_equal 96, engine.player_state.health
    assert_equal [:burn1], sound_events.player_events
  end

  # client.qc WaterMove drown damage reaches player.qc PainSound, which
  # spawns a single death bubble each drowning tick
  def test_drowning_damage_spawns_quake_death_bubble
    engine = build_engine
    engine.instance_variable_set(:@entities, [])
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    spawner = engine.entities.fetch(0)
    assert_equal :death_bubbles_spawn, spawner.instance_variable_get(:@think)
    assert_equal 1, spawner.instance_variable_get(:@bubble_count)
  end

  # combat.qc T_Damage: armor absorbs drown damage (take 0) but th_pain
  # still runs, so the drown sound plays
  def test_armor_absorbed_drowning_damage_still_plays_quake_drown_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.player_state.armor = 100
    engine.player_state.armor_type = 3
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@player_in_water, true)
    engine.game_time = 1.0

    engine.stub(:rand, 0.4) { engine.send(:apply_environment_damage) }

    assert_equal 100, engine.player_state.health
    assert_equal 96, engine.player_state.armor
    assert_equal [:drown2], sound_events.player_events
  end

  def test_killing_drowning_damage_plays_quake_water_death_without_drowning_pain
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.player_state.health = 4
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.instance_variable_set(:@player_in_water, true)
    engine.game_time = 1.0

    engine.stub(:rand, 0.6) { engine.send(:apply_environment_damage) }

    assert_equal 0, engine.player_state.health
    assert_equal [:water_death], sound_events.player_events
  end

  def test_surfacing_after_low_air_plays_quake_gasp_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.player.water_level = 2
    engine.instance_variable_set(:@air_finished, 5.0)
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal [:gasp], sound_events.player_events
    assert_equal 13.0, engine.instance_variable_get(:@air_finished)
  end

  def test_surfacing_after_drowning_plays_quake_deep_gasp_sound
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)
    engine.player.water_level = 2
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal [:gasp_deep], sound_events.player_events
    assert_equal 13.0, engine.instance_variable_get(:@air_finished)
  end

  def test_biosuit_does_not_block_quake_drowning
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 3
    engine.instance_variable_set(:@air_finished, 0.0)
    engine.game_time = 20.0

    engine.send(:apply_environment_damage)

    assert_equal 96, engine.player_state.health
    assert_equal 0.0, engine.instance_variable_get(:@air_finished)
    assert_equal 4.0, engine.instance_variable_get(:@drown_damage)
  end

  def test_water_transitions_play_quake_enter_and_exit_sounds
    engine = build_engine
    sound_events = FakeSoundEvents.new
    engine.instance_variable_set(:@sound_events, sound_events)

    engine.player.water_level = 1
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.send(:apply_environment_damage)
    engine.send(:apply_environment_damage)

    engine.player.water_level = 0
    engine.player.water_type = Quake::Physics::CONTENTS_EMPTY
    engine.send(:apply_environment_damage)

    assert_equal [:water_enter, :water_exit], sound_events.player_events
  end

  def test_water_move_applies_quake_velocity_drag_by_water_level_and_frametime
    engine = build_engine
    engine.player.water_level = 2
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.player.velocity = Vec3.new(100.0, -50.0, 25.0)

    engine.send(:apply_environment_damage, 0.1)

    assert_equal Vec3.new(84.0, -42.0, 21.0), engine.player.velocity
  end

  def test_feet_in_water_still_applies_quake_water_velocity_drag
    engine = build_engine
    engine.player.water_level = 1
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.player.velocity = Vec3.new(100.0, 0.0, 0.0)

    engine.send(:apply_environment_damage, 0.1)

    assert_equal Vec3.new(92.0, 0.0, 0.0), engine.player.velocity
  end

  def test_quake_waterjump_suppresses_water_velocity_drag
    engine = build_engine
    engine.player.water_level = 2
    engine.player.water_type = Quake::Physics::CONTENTS_WATER
    engine.player.velocity = Vec3.new(100.0, -50.0, 25.0)
    engine.player_state.flags |= Quake::Game::PlayerState::FL_WATERJUMP

    engine.send(:apply_environment_damage, 0.1)

    assert_equal Vec3.new(100.0, -50.0, 25.0), engine.player.velocity
  end

  def test_lava_and_slime_entries_use_quake_specific_sounds
    lava = build_engine
    slime = build_engine
    lava_events = FakeSoundEvents.new
    slime_events = FakeSoundEvents.new
    lava.instance_variable_set(:@sound_events, lava_events)
    slime.instance_variable_set(:@sound_events, slime_events)
    lava.instance_variable_set(:@environment_damage_time, 1.0)
    slime.instance_variable_set(:@environment_damage_time, 1.0)

    lava.player.water_level = 1
    lava.player.water_type = Quake::Physics::CONTENTS_LAVA
    lava.send(:apply_environment_damage)

    slime.player.water_level = 1
    slime.player.water_type = Quake::Physics::CONTENTS_SLIME
    slime.send(:apply_environment_damage)

    assert_equal [:lava_enter], lava_events.player_events
    assert_equal [:slime_enter], slime_events.player_events
  end

  def test_lava_and_slime_damage_play_quake_burn_pain_sounds
    lava = build_engine
    slime = build_engine
    lava_events = FakeSoundEvents.new
    slime_events = FakeSoundEvents.new
    lava.instance_variable_set(:@sound_events, lava_events)
    slime.instance_variable_set(:@sound_events, slime_events)
    lava.player.water_level = 1
    lava.player.water_type = Quake::Physics::CONTENTS_LAVA
    slime.player.water_level = 1
    slime.player.water_type = Quake::Physics::CONTENTS_SLIME
    lava.game_time = 1.0
    slime.game_time = 1.0

    lava.stub(:rand, 0.6) { lava.send(:apply_environment_damage) }
    slime.stub(:rand, 0.4) { slime.send(:apply_environment_damage) }

    assert_equal [:burn1, :lava_enter], lava_events.player_events
    assert_equal [:burn2, :slime_enter], slime_events.player_events
  end

  private

  def build_engine
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@environment_damage_time, 0.0)
    engine.instance_variable_set(:@air_finished, 12.0)
    engine.instance_variable_set(:@drown_damage, 2.0)
    engine.instance_variable_set(:@drown_pain_finished, 0.0)
    engine.game_time = 0.0
    engine
  end

  class FakeSoundEvents
    attr_reader :player_events

    def initialize
      @player_events = []
    end

    def on_player(event)
      @player_events << event
    end
  end
end
