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

    assert_includes hud.chars, [18, 40, 20]
    assert_includes hud.chars, [26, 40, 23]
    assert_includes hud.chars, [58, 40, 19]
    assert_includes hud.chars, [66, 40, 18]
    assert_includes hud.chars, [74, 40, 18]
    assert_includes hud.chars, [122, 40, 25]
  end

  def test_draw_crosshair_uses_quake_plus_glyph_at_view_center
    hud = TestHud.new

    hud.send(:draw_crosshair)

    assert_equal [[156, 96, 43]], hud.chars
  end

  def test_sbar_is_centered_in_aspect_correct_virtual_width
    hud = TestHud.new(screen_width: 1920, screen_height: 1080)

    assert_equal 356, hud.send(:virtual_width)
    assert_equal 18, hud.send(:sbar_x)

    hud.draw_test_sbar(Quake::Game::PlayerState.new, time: 20.0)

    assert_includes hud.pics, [18, 24, "ibar"]
    assert_includes hud.pics, [18, 0, "sbar"]
    assert_includes hud.pics, [130, 0, "face1"]
  end

  def test_virtual_width_never_shrinks_below_the_status_bar
    hud = TestHud.new(screen_width: 640, screen_height: 480)

    assert_equal 320, hud.send(:virtual_width)
    assert_equal 0, hud.send(:sbar_x)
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

  def test_dead_player_sbar_shows_quake_solo_scoreboard_text
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0

    hud.draw_test_hud(player_state, time: 125.0, stats: {
                        intermission: false,
                        monsters: 3, total_monsters: 42,
                        secrets: 1, total_secrets: 5,
                        time: 125.0,
                        level_name: "the Slipgate Complex"
                      })

    assert_includes hud.pics, [0, 0, "scorebar"]
    # "Monsters:  3 / 42" at C (8, 4) -> GL y 12 (sbar.c:500)
    assert_includes hud.chars, [8, 12, "M".ord]
    # "Secrets :  1 /  5" at C (8, 12) -> GL y 4 (sbar.c:504)
    assert_includes hud.chars, [8, 4, "S".ord]
    # "Time :  2:05" at x 184 (sbar.c:512); 125.0s -> " 2:05"
    assert_includes hud.chars, [184, 12, "T".ord]
    assert_includes hud.chars, [248, 12, "2".ord]
    assert_includes hud.chars, [256, 12, ":".ord]
    assert_includes hud.chars, [264, 12, "0".ord]
    assert_includes hud.chars, [272, 12, "5".ord]
    # Level name centered: 232 - 20*4 = 152 (sbar.c:516)
    assert_includes hud.chars, [152, 4, "t".ord]
  end

  def test_dead_player_sbar_without_stats_omits_scoreboard_text
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new
    player_state.health = 0

    hud.draw_test_sbar(player_state, time: 2.0)

    assert_includes hud.pics, [0, 0, "scorebar"]
    refute_includes hud.chars.map(&:last), "M".ord
  end

  def test_intermission_draws_only_quake_intermission_overlay
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 130.0, stats: {
                        intermission: true,
                        completed_time: 125.0,
                        monsters: 5, total_monsters: 10,
                        secrets: 1, total_secrets: 3
                      })

    # No status bar, inventory bar or crosshair during intermission
    refute_includes hud.pics, [0, 0, "sbar"]
    refute_includes hud.pics, [0, 0, "scorebar"]
    refute_includes hud.pics, [0, 24, "ibar"]
    assert_empty hud.chars

    # Sbar_IntermissionOverlay pics (sbar.c:1208-1212), y converted
    assert_includes hud.pics, [64, 152, "complete"]
    assert_includes hud.pics, [0, 0, "inter"]

    # Completed time 125.0s -> 2:05 (sbar.c:1215-1220)
    assert_includes hud.nums, [160, 112, 2, 3, false]
    assert_includes hud.pics, [234, 112, "num_colon"]
    assert_includes hud.pics, [246, 112, "num_0"]
    assert_includes hud.pics, [266, 112, "num_5"]

    # Secrets 1/3 (sbar.c:1222-1224)
    assert_includes hud.nums, [160, 72, 1, 3, false]
    assert_includes hud.pics, [232, 72, "num_slash"]
    assert_includes hud.nums, [240, 72, 3, 3, false]

    # Monsters 5/10 (sbar.c:1226-1228)
    assert_includes hud.nums, [160, 32, 5, 3, false]
    assert_includes hud.pics, [232, 32, "num_slash"]
    assert_includes hud.nums, [240, 32, 10, 3, false]
  end

  def test_intermission_overlay_is_offset_by_centered_sbar_x
    hud = TestHud.new(screen_width: 1920, screen_height: 1080)
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 10.0, stats: {
                        intermission: true, completed_time: 5.0,
                        monsters: 0, total_monsters: 0,
                        secrets: 0, total_secrets: 0
                      })

    assert_includes hud.pics, [82, 152, "complete"]
    assert_includes hud.pics, [18, 0, "inter"]
  end

  def test_notify_lines_draw_top_left_like_quake_con_drawnotify
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: false, sb_lines: 24,
                        notify_lines: ["You got armor", "You got the nailgun"]
                      })

    # Con_DrawNotify draws at x=8, first line at the very top (GL y 192),
    # next line 8 lower.
    assert_includes hud.chars, [8, 192, "Y".ord]
    assert_includes hud.chars, [16, 192, "o".ord]
    assert_includes hud.chars, [8, 184, "Y".ord]
    assert_includes hud.chars, [16, 184, "o".ord]
  end

  def test_notify_lines_draw_even_when_status_bar_is_hidden
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: false, sb_lines: 0,
                        notify_lines: ["You got armor"]
                      })

    refute_includes hud.pics, [0, 0, "sbar"]
    assert_includes hud.chars, [8, 192, "Y".ord]
  end

  def test_centerprint_draws_centered_at_quake_35_percent_height
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: false, sb_lines: 24,
                        centerprint: "You got the rune!"
                      })

    # 17 chars -> x = (320 - 136) / 2 = 92; y = 200 - 0.35*200 = 130
    assert_includes hud.chars, [92, 130, "Y".ord]
    assert_includes hud.chars, [92 + (16 * 8), 130, "!".ord]
  end

  def test_centerprint_centers_each_line_and_stacks_down
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: false, sb_lines: 24,
                        centerprint: "abc\nfghij"
                      })

    assert_includes hud.chars, [148, 130, "a".ord]
    assert_includes hud.chars, [140, 122, "f".ord]
  end

  def test_centerprint_is_offset_by_aspect_correct_virtual_width
    hud = TestHud.new(screen_width: 1920, screen_height: 1080)
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: false, sb_lines: 24,
                        centerprint: "abc"
                      })

    # virtual_width 356 -> x = (356 - 24) / 2 = 166
    assert_includes hud.chars, [166, 130, "a".ord]
  end

  def test_no_notify_or_centerprint_chars_without_messages
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: false, sb_lines: 0,
                        notify_lines: [], centerprint: nil
                      })

    # Only the crosshair glyph is drawn
    assert_equal [[156, 96, 43]], hud.chars
  end

  def test_intermission_skips_notify_and_centerprint_text
    hud = TestHud.new
    player_state = Quake::Game::PlayerState.new

    hud.draw_test_hud(player_state, time: 1.0, stats: {
                        intermission: true, completed_time: 5.0,
                        monsters: 0, total_monsters: 0,
                        secrets: 0, total_secrets: 0,
                        notify_lines: ["You got armor"],
                        centerprint: "You got the rune!"
                      })

    assert_empty hud.chars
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

    def initialize(screen_width: nil, screen_height: nil)
      @pics = []
      @chars = []
      @nums = []
      @screen_width = screen_width
      @screen_height = screen_height
      @textures = Hash.new(true)
      @textures["complete"] = { id: 1, width: 192, height: 24 }
      @textures["inter"] = { id: 1, width: 160, height: 144 }
    end

    def draw_test_sbar(player_state, time:)
      draw_sbar(player_state, time: time)
    end

    def draw_test_hud(player_state, time:, stats: nil)
      draw_hud(player_state, time: time, stats: stats)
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
