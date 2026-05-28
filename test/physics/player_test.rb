# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/physics/player"

class PlayerTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  module ::SDL
    SCANCODE_W = 26 unless const_defined?(:SCANCODE_W)
    SCANCODE_A = 4 unless const_defined?(:SCANCODE_A)
    SCANCODE_S = 22 unless const_defined?(:SCANCODE_S)
    SCANCODE_D = 7 unless const_defined?(:SCANCODE_D)
    SCANCODE_SPACE = 44 unless const_defined?(:SCANCODE_SPACE)
    SCANCODE_C = 6 unless const_defined?(:SCANCODE_C)
  end

  def test_water_move_without_input_accelerates_downward_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0, {}, nil)

    assert_equal Vec3.new(0.0, 0.0, -42.0), player.velocity
  end

  def test_air_accelerate_uses_quake_acceleration_with_thirty_unit_cap
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:air_accelerate, Vec3.new(1.0, 0.0, 0.0), 320.0, 0.1)

    assert_equal Vec3.new(30.0, 0.0, 0.0), player.velocity
  end
end
