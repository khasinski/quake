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

  def test_slime_damage_is_blocked_by_active_biosuit
    engine = build_engine
    engine.player_state.add_powerup(:biosuit, game_time: 0.0)
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal 100, engine.player_state.health
  end

  def test_slime_applies_quake_damage_without_biosuit
    engine = build_engine
    engine.player.water_level = 3
    engine.player.water_type = Quake::Physics::CONTENTS_SLIME
    engine.game_time = 1.0

    engine.send(:apply_environment_damage)

    assert_equal 88, engine.player_state.health
  end

  private

  def build_engine
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@player, Quake::Physics::Player.new(position: Vec3::ORIGIN))
    engine.instance_variable_set(:@player_state, Quake::Game::PlayerState.new)
    engine.instance_variable_set(:@environment_damage_time, 0.0)
    engine.game_time = 0.0
    engine
  end
end
