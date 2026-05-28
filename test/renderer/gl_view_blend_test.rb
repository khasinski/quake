# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/game/player_state"
require_relative "../../lib/quake/renderer/gl_view_blend"

class GLViewBlendTest < Minitest::Test
  def test_contents_cshift_matches_quake_view_contents_colors
    assert_equal Quake::Renderer::GLViewBlend::EMPTY_CSHIFT,
                 Quake::Renderer::GLViewBlend.contents_cshift(Quake::Physics::CONTENTS_EMPTY)
    assert_equal Quake::Renderer::GLViewBlend::EMPTY_CSHIFT,
                 Quake::Renderer::GLViewBlend.contents_cshift(Quake::Physics::CONTENTS_SOLID)
    assert_equal Quake::Renderer::GLViewBlend::LAVA_CSHIFT,
                 Quake::Renderer::GLViewBlend.contents_cshift(Quake::Physics::CONTENTS_LAVA)
    assert_equal Quake::Renderer::GLViewBlend::SLIME_CSHIFT,
                 Quake::Renderer::GLViewBlend.contents_cshift(Quake::Physics::CONTENTS_SLIME)
    assert_equal Quake::Renderer::GLViewBlend::WATER_CSHIFT,
                 Quake::Renderer::GLViewBlend.contents_cshift(Quake::Physics::CONTENTS_WATER)
  end

  def test_powerup_cshift_matches_quake_priority_and_values
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:pentagram, game_time: 1.0)
    player_state.add_powerup(:quad, game_time: 1.0)

    shift = Quake::Renderer::GLViewBlend.powerup_cshift(player_state, game_time: 2.0)

    assert_equal [0, 0, 255], shift.color
    assert_equal 30, shift.percent
  end

  def test_powerup_cshift_uses_quake_item_bit_at_finish_time
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 1.0)

    shift = Quake::Renderer::GLViewBlend.powerup_cshift(player_state, game_time: 31.0)

    assert_equal [0, 0, 255], shift.color
    assert_equal 30, shift.percent
  end

  def test_powerup_cshift_matches_quake_remaining_values
    player_state = Quake::Game::PlayerState.new
    cases = {
      biosuit: [[0, 255, 0], 20],
      ring: [[100, 100, 100], 100],
      pentagram: [[255, 255, 0], 30]
    }

    cases.each do |powerup, (color, percent)|
      player_state.powerup_finished.clear
      player_state.add_powerup(powerup, game_time: 1.0)
      shift = Quake::Renderer::GLViewBlend.powerup_cshift(player_state, game_time: 2.0)

      assert_equal color, shift.color
      assert_equal percent, shift.percent
    end
  end

  def test_bonus_cshift_matches_quake_bonus_flash
    shift = Quake::Renderer::GLViewBlend.bonus_cshift(50)

    assert_equal [215, 186, 69], shift.color
    assert_equal 50.0, shift.percent
  end

  def test_damage_cshift_matches_quake_blood_only_damage
    shift = Quake::Renderer::GLViewBlend.damage_cshift(armor: 0, blood: 5)

    assert_equal [255, 0, 0], shift.color
    assert_equal 30.0, shift.percent
  end

  def test_damage_cshift_matches_quake_armor_and_mixed_colors
    armor = Quake::Renderer::GLViewBlend.damage_cshift(armor: 20, blood: 5)
    mixed = Quake::Renderer::GLViewBlend.damage_cshift(armor: 5, blood: 20)

    assert_equal [200, 100, 100], armor.color
    assert_equal 37.5, armor.percent
    assert_equal [220, 50, 50], mixed.color
    assert_equal 37.5, mixed.percent
  end

  def test_damage_cshift_accumulates_and_clamps_like_quake
    shift = Quake::Renderer::GLViewBlend.damage_cshift(
      armor: 80,
      blood: 80,
      current_percent: 100
    )

    assert_equal 150.0, shift.percent
  end

  def test_calc_blend_matches_glquake_accumulation
    blend = Quake::Renderer::GLViewBlend.calc_blend(
      [
        Quake::Renderer::GLViewBlend::WATER_CSHIFT,
        Quake::Renderer::GLViewBlend::CShift.new(color: [0, 0, 0], percent: 0),
        Quake::Renderer::GLViewBlend::CShift.new(color: [0, 0, 0], percent: 0),
        Quake::Renderer::GLViewBlend::CShift.new(color: [0, 0, 255], percent: 30)
      ]
    )

    assert_in_delta 0.4028, blend[0], 0.0001
    assert_in_delta 0.2479, blend[1], 0.0001
    assert_in_delta 0.3648, blend[2], 0.0001
    assert_in_delta 0.56055, blend[3], 0.0001
  end

  def test_calc_blend_honors_gl_cshiftpercent_zero
    blend = Quake::Renderer::GLViewBlend.calc_blend(
      [Quake::Renderer::GLViewBlend::WATER_CSHIFT],
      cshift_percent: 0
    )

    assert_equal [0.0, 0.0, 0.0, 0.0], blend
  end
end
