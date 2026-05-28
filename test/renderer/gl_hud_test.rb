# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_hud"

class GLHudTest < Minitest::Test
  def test_draw_inventory_uses_quake_active_and_owned_weapon_icons
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    player_state.current_weapon = :shotgun

    hud.draw_test_sbar(player_state, time: 20.0)

    assert_includes hud.pics, [0, 24, "inv2_shotgun"]
    assert_includes hud.pics, [48, 24, "inv_nailgun"]
  end

  def test_draw_inventory_flashes_new_weapon_like_quake_sbar
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30, game_time: 3.0)

    hud.draw_test_sbar(player_state, time: 3.2)

    assert_includes hud.pics, [48, 24, "inva3_nailgun"]
  end

  def test_draw_inventory_returns_to_active_weapon_icon_after_one_second
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30, game_time: 3.0)

    hud.draw_test_sbar(player_state, time: 4.0)

    assert_includes hud.pics, [48, 24, "inv2_nailgun"]
  end

  class TestHud < Quake::Renderer::GLHud
    attr_reader :pics

    def initialize
      @pics = []
      @textures = {}
    end

    def draw_test_sbar(player_state, time:)
      draw_sbar(player_state, time: time)
    end

    private

    def draw_pic(x, y, name)
      @pics << [x, y, name]
    end
  end
end
