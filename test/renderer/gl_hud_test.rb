# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_hud"

class GLHudTest < Minitest::Test
  def test_draw_inventory_draws_quake_inventory_bar_background
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_sbar(player_state, time: 20.0)

    assert_includes hud.pics, [0, 24, "ibar"]
  end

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

  def test_draw_inventory_uses_quake_small_ammo_count_positions
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.ammo[:shells] = 25
    player_state.ammo[:nails] = 100
    player_state.ammo[:rockets] = 7

    hud.draw_test_sbar(player_state, time: 20.0)

    assert_includes hud.chars, [14, 40, 20]
    assert_includes hud.chars, [22, 40, 23]
    assert_includes hud.chars, [54, 40, 19]
    assert_includes hud.chars, [62, 40, 18]
    assert_includes hud.chars, [70, 40, 18]
    assert_includes hud.chars, [118, 40, 25]
  end

  def test_draw_inventory_uses_quake_key_and_powerup_item_positions
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_key(:silver)
    player_state.add_key(:gold)
    player_state.add_powerup(:ring, game_time: 1.0)
    player_state.add_powerup(:pentagram, game_time: 1.0)
    player_state.add_powerup(:biosuit, game_time: 1.0)
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [192, 24, "sb_key1"]
    assert_includes hud.pics, [208, 24, "sb_key2"]
    assert_includes hud.pics, [224, 24, "sb_invis"]
    assert_includes hud.pics, [240, 24, "sb_invuln"]
    assert_includes hud.pics, [256, 24, "sb_suit"]
    assert_includes hud.pics, [272, 24, "sb_quad"]
  end

  def test_draw_inventory_keeps_quake_powerup_items_at_finish_time
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 31.0)

    assert_includes hud.pics, [272, 24, "sb_quad"]
  end

  def test_draw_inventory_omits_expired_quake_powerup_items
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 31.01)

    refute_includes hud.pics, [272, 24, "sb_quad"]
  end

  def test_draw_inventory_uses_quake_sigil_positions
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_sigil(1)
    player_state.add_sigil(4)
    player_state.add_sigil(8)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [288, 24, "sb_sigil1"]
    refute_includes hud.pics, [296, 24, "sb_sigil2"]
    assert_includes hud.pics, [304, 24, "sb_sigil3"]
    assert_includes hud.pics, [312, 24, "sb_sigil4"]
  end

  def test_draw_sbar_uses_quake_quad_face
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [112, 0, "face_quad"]
  end

  def test_draw_sbar_uses_quake_powerup_face_at_finish_time
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 31.0)

    assert_includes hud.pics, [112, 0, "face_quad"]
  end

  def test_draw_sbar_uses_quake_invulnerability_armor_display
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.armor = 17
    player_state.armor_type = 1
    player_state.add_powerup(:pentagram, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.nums, [24, 0, 666, 3, true]
    assert_includes hud.pics, [0, 0, "disc"]
    refute_includes hud.pics, [0, 0, "sb_armor1"]
  end

  def test_draw_sbar_returns_to_quake_armor_after_invulnerability_expires
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.armor = 17
    player_state.armor_type = 1
    player_state.add_powerup(:pentagram, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 31.01)

    assert_includes hud.nums, [24, 0, 17, 3, true]
    assert_includes hud.pics, [0, 0, "sb_armor1"]
    refute_includes hud.pics, [0, 0, "disc"]
  end

  def test_draw_sbar_uses_quake_scorebar_when_dead
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [0, 0, "scorebar"]
    refute_includes hud.pics, [0, 0, "sbar"]
    assert_empty hud.nums
  end

  def test_draw_sbar_uses_quake_invisibility_face
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:ring, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [112, 0, "face_invis"]
  end

  def test_draw_sbar_uses_quake_invulnerability_face
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:pentagram, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [112, 0, "face_invul2"]
  end

  def test_draw_sbar_uses_quake_combined_invis_invulnerability_face
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.add_powerup(:ring, game_time: 1.0)
    player_state.add_powerup(:pentagram, game_time: 1.0)
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [112, 0, "face_inv2"]
  end

  def test_draw_sbar_uses_quake_pain_face_during_damage_faceanimtime
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.health = 73
    player_state.face_anim_time = 3.2

    hud.draw_test_sbar(player_state, time: 3.1)

    assert_includes hud.pics, [112, 0, "face_p2"]
  end

  def test_draw_sbar_returns_to_normal_face_after_damage_faceanimtime
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.health = 73
    player_state.face_anim_time = 3.2

    hud.draw_test_sbar(player_state, time: 3.21)

    assert_includes hud.pics, [112, 0, "face2"]
  end

  def test_draw_sbar_quake_powerup_face_overrides_pain_face
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.face_anim_time = 3.2
    player_state.add_powerup(:quad, game_time: 1.0)

    hud.draw_test_sbar(player_state, time: 3.1)

    assert_includes hud.pics, [112, 0, "face_quad"]
  end

  def test_draw_num_uses_quake_normal_minus_frame
    hud = NumHud.new

    hud.draw_test_num(24, 0, -7, 3, false)

    assert_equal [[48, 0, "num_minus"], [72, 0, "num_7"]], hud.pics
  end

  def test_draw_num_uses_quake_red_minus_frame
    hud = NumHud.new

    hud.draw_test_num(24, 0, -7, 3, true)

    assert_equal [[48, 0, "anum_minus"], [72, 0, "anum_7"]], hud.pics
  end

  class TestHud < Quake::Renderer::GLHud
    attr_reader :pics, :chars, :nums

    def initialize
      @pics = []
      @chars = []
      @nums = []
      @textures = Hash.new(true)
    end

    def draw_test_sbar(player_state, time:)
      draw_sbar(player_state, time: time)
    end

    private

    def draw_pic(x, y, name)
      @pics << [x, y, name]
    end

    def draw_character(x, y, num)
      @chars << [x, y, num]
    end

    def draw_num(x, y, value, digits, red = false)
      @nums << [x, y, value, digits, red]
    end
  end

  class NumHud < Quake::Renderer::GLHud
    attr_reader :pics

    def initialize
      @pics = []
      @textures = Hash.new(true)
    end

    def draw_test_num(x, y, value, digits, red)
      draw_num(x, y, value, digits, red)
    end

    private

    def draw_pic(x, y, name)
      @pics << [x, y, name]
    end
  end
end
