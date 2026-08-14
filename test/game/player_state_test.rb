# frozen_string_literal: true

require_relative "../test_helper"

class PlayerStateTest < Minitest::Test
  def setup
    @ps = Quake::Game::PlayerState.new
  end

  def test_initial_state
    assert_equal 100, @ps.health
    assert_equal 0, @ps.armor
    assert_equal Quake::Game::PlayerState::FL_CLIENT, @ps.flags
    assert_equal :shotgun, @ps.current_weapon
    assert_equal 25, @ps.ammo[:shells]
    assert_includes @ps.weapons_owned, :axe
    assert_includes @ps.weapons_owned, :shotgun
  end

  def test_current_weapon_model_matches_quake_w_setcurrentammo_table
    expected = {
      axe: "progs/v_axe.mdl",
      shotgun: "progs/v_shot.mdl",
      super_shotgun: "progs/v_shot2.mdl",
      nailgun: "progs/v_nail.mdl",
      super_nailgun: "progs/v_nail2.mdl",
      grenade_launcher: "progs/v_rock.mdl",
      rocket_launcher: "progs/v_rock2.mdl",
      lightning_gun: "progs/v_light.mdl"
    }

    expected.each do |weapon, model|
      @ps.current_weapon = weapon

      assert_equal model, @ps.current_weapon_model
    end
  end

  def test_classname_identifies_player_for_quake_activator_paths
    assert_equal "player", @ps.classname
  end

  def test_add_health
    @ps.health = 80
    assert @ps.add_health(25)
    assert_equal 100, @ps.health # capped at 100
  end

  def test_add_health_at_max
    refute @ps.add_health(25)
    assert_equal 100, @ps.health
  end

  def test_add_health_rejects_dead_player_like_quake_t_heal
    @ps.health = 0

    refute @ps.add_health(25)

    assert_equal 0, @ps.health
  end

  def test_add_health_ceils_amount_like_quake_t_heal
    @ps.health = 80

    assert @ps.add_health(2.2)

    assert_equal 83, @ps.health
  end

  def test_add_mega_health
    assert @ps.add_health(100, mega: true)
    assert_equal 200, @ps.health
  end

  def test_add_mega_health_capped
    @ps.health = 200
    assert @ps.add_health(100, mega: true)
    assert_equal 250, @ps.health
  end

  def test_megahealth_rot_starts_after_quake_delay
    @ps.add_health(100, mega: true, game_time: 10.0)

    @ps.update_megahealth(14.99)
    assert_equal 200, @ps.health

    @ps.update_megahealth(15.0)
    assert_equal 199, @ps.health
  end

  def test_megahealth_rot_decays_once_per_second_to_max_health
    @ps.add_health(100, mega: true, game_time: 0.0)

    @ps.update_megahealth(9.2)

    assert_equal 195, @ps.health
    assert_equal 10.0, @ps.megahealth_rot_time
  end

  def test_megahealth_rot_stops_at_max_health
    @ps.add_health(100, mega: true, game_time: 0.0)

    @ps.update_megahealth(200.0)

    assert_equal 100, @ps.health
    assert_nil @ps.megahealth_rot_time
  end

  def test_megahealth_rot_clears_when_damage_returns_player_to_max_health
    @ps.add_health(100, mega: true, game_time: 0.0)
    @ps.health = 100

    @ps.update_megahealth(4.0)

    assert_equal 100, @ps.health
    assert_nil @ps.megahealth_rot_time
  end

  def test_add_armor
    assert @ps.add_armor(100, 1)
    assert_equal 100, @ps.armor
    assert_equal 1, @ps.armor_type
  end

  def test_add_armor_better_type
    @ps.add_armor(50, 1)
    assert @ps.add_armor(150, 2)
    assert_equal 150, @ps.armor
    assert_equal 2, @ps.armor_type
  end

  def test_add_armor_worse_type_rejected
    @ps.add_armor(100, 2)
    refute @ps.add_armor(50, 1)
    assert_equal 100, @ps.armor
    assert_equal 2, @ps.armor_type
  end

  def test_add_armor_uses_quake_protection_value
    @ps.add_armor(10, 3)

    assert @ps.add_armor(100, 1)
    assert_equal 100, @ps.armor
    assert_equal 1, @ps.armor_type
  end

  def test_add_armor_rejects_equal_quake_protection_value
    @ps.add_armor(100, 1)

    refute @ps.add_armor(50, 2)
    assert_equal 100, @ps.armor
    assert_equal 1, @ps.armor_type
  end

  def test_dead_player_cannot_receive_quake_pickup_grants
    @ps.health = 0

    refute @ps.add_armor(100, 1)
    refute @ps.add_ammo(:nails, 25)
    refute @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    refute @ps.add_powerup(:quad, game_time: 1.0)
    refute @ps.add_key(:silver)
    refute @ps.add_sigil(1)
    refute @ps.add_backpack(ammo: { shells: 10 }, weapon: :rocket_launcher)

    assert_equal 0, @ps.armor
    assert_equal 0, @ps.ammo[:nails]
    refute_includes @ps.weapons_owned, :nailgun
    refute @ps.powerup_finished.key?(:quad)
    refute @ps.has_key?(:silver)
    assert_equal 0, @ps.serverflags
    refute_includes @ps.weapons_owned, :rocket_launcher
  end

  def test_add_ammo
    assert @ps.add_ammo(:nails, 25)
    assert_equal 25, @ps.ammo[:nails]
  end

  def test_add_ammo_capped
    @ps.ammo[:shells] = 95
    assert @ps.add_ammo(:shells, 20)
    assert_equal 100, @ps.ammo[:shells]
  end

  def test_add_ammo_at_max
    @ps.ammo[:shells] = 100
    refute @ps.add_ammo(:shells, 20)
  end

  def test_add_ammo_auto_switches_only_when_using_quake_best_weapon
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.current_weapon = :shotgun

    assert @ps.add_ammo(:nails, 25, auto_switch: true)

    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_add_ammo_auto_switch_preserves_manual_lower_weapon_selection
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.current_weapon = :axe

    assert @ps.add_ammo(:nails, 25, auto_switch: true)

    assert_equal :axe, @ps.current_weapon
  end

  def test_give_weapon_new
    assert @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    assert_includes @ps.weapons_owned, :nailgun
    assert_equal :nailgun, @ps.current_weapon # Quake switches to higher-ranked pickup
    assert_equal 30, @ps.ammo[:nails]
  end

  def test_deathmatch_give_weapon_new_does_not_switch_to_lower_rank_weapon
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 15)

    assert @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30, deathmatch: 1)
    assert_includes @ps.weapons_owned, :nailgun
    assert_equal :lightning_gun, @ps.current_weapon
    assert_equal 30, @ps.ammo[:nails]
  end

  def test_single_player_give_weapon_always_switches_like_quake_weapon_touch
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 15)

    # items.qc weapon_touch: "if (!deathmatch) self.weapon = new".
    assert @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    assert_equal :nailgun, @ps.current_weapon
  end

  def test_single_player_give_weapon_ignores_water_and_w_switch_gates
    @ps.w_switch = 3

    assert @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 15, water_level: 2, w_switch: 3)
    assert_equal :lightning_gun, @ps.current_weapon
  end

  def test_give_weapon_already_owned
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    # Picking up again should only give ammo
    assert @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    assert_equal 60, @ps.ammo[:nails]
  end

  def test_give_weapon_already_owned_ammo_full_still_pickups_like_quake
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 200)

    assert @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    assert_equal 200, @ps.ammo[:nails]
  end

  def test_give_weapon_already_owned_better_weapon_switches_like_quake
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 100)
    @ps.current_weapon = :shotgun

    assert @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 15)

    assert_equal :lightning_gun, @ps.current_weapon
    assert_equal 100, @ps.ammo[:cells]
  end

  def test_weapon_cycling
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 1)
    @ps.current_weapon = :shotgun
    @ps.next_weapon
    assert_equal :nailgun, @ps.current_weapon
    @ps.next_weapon
    assert_equal :axe, @ps.current_weapon
  end

  def test_weapon_cycling_skips_weapons_without_quakec_required_ammo
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.current_weapon = :shotgun

    @ps.next_weapon

    assert_equal :axe, @ps.current_weapon
  end

  def test_reverse_weapon_cycling_matches_quakec_order_and_ammo_gates
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 1)
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    @ps.give_weapon(:grenade_launcher, ammo_type: :rockets, ammo_amount: 0)
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 1)
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 1)
    @ps.ammo[:rockets] = 0
    @ps.ammo[:nails] = 1
    @ps.current_weapon = :axe

    @ps.prev_weapon
    assert_equal :lightning_gun, @ps.current_weapon

    @ps.prev_weapon
    assert_equal :nailgun, @ps.current_weapon
  end

  def test_select_weapon
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 1)
    @ps.select_weapon(7)
    assert_equal :rocket_launcher, @ps.current_weapon
  end

  def test_select_weapon_not_owned
    @ps.select_weapon(7) # rocket launcher, not owned
    assert_equal :shotgun, @ps.current_weapon # unchanged
  end

  def test_select_weapon_ignores_out_of_range_impulses_like_quake
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 1)
    @ps.current_weapon = :shotgun

    @ps.select_weapon(9)
    assert_equal :shotgun, @ps.current_weapon

    @ps.select_weapon(0)
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_select_weapon_rejects_owned_weapon_without_quakec_required_ammo
    @ps.give_weapon(:super_shotgun, ammo_type: :shells, ammo_amount: 0)
    @ps.ammo[:shells] = 1
    @ps.current_weapon = :shotgun

    @ps.select_weapon(3)

    assert_equal :shotgun, @ps.current_weapon
  end

  def test_select_weapon_allows_axe_without_ammo
    @ps.ammo[:shells] = 0
    @ps.current_weapon = :shotgun

    @ps.select_weapon(1)

    assert_equal :axe, @ps.current_weapon
  end

  def test_impulse_command_maps_quake_weapon_selection_and_cycles
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 1)
    @ps.current_weapon = :shotgun

    @ps.handle_impulse_command(4)
    assert_equal :nailgun, @ps.current_weapon

    @ps.handle_impulse_command(10)
    assert_equal :axe, @ps.current_weapon

    @ps.handle_impulse_command(12)
    assert_equal :nailgun, @ps.current_weapon
  end

  def test_impulse_command_maps_quake_serverflags_command
    @ps.handle_impulse_command(11)

    assert_equal 1, @ps.serverflags
  end

  def test_impulse_command_leaves_quake_cheat_and_unknown_impulses_without_state_change
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)
    @ps.current_weapon = :shotgun

    @ps.handle_impulse_command(9)
    @ps.handle_impulse_command(13)

    assert_equal :shotgun, @ps.current_weapon
    assert_equal 0, @ps.serverflags
  end

  def test_fire_shotgun_matches_quakec_parameters
    event = @ps.fire_current_weapon

    assert_equal :shotgun, event.weapon
    assert_equal "weapons/guncock.wav", event.sound
    assert_equal 6, event.pellets
    assert_equal 2048.0, event.range
    assert_equal 0.04, event.spread_x
    assert_equal 0.04, event.spread_y
    assert_equal 4, event.damage
    assert_equal :small, event.kick
    assert_equal [1, 2, 3, 4, 5, 6], event.animation_frames.to_a
    assert_equal 24, @ps.ammo[:shells]
    assert_equal 0.5, @ps.current_weapon_cooldown
  end

  def test_fire_axe_matches_quakec_parameters
    @ps.current_weapon = :axe

    event = @ps.fire_current_weapon

    assert_equal :axe, event.weapon
    assert_equal :axe, event.kind
    assert_equal "weapons/ax1.wav", event.sound
    assert_equal 64.0, event.range
    assert_equal 20, event.damage
    assert_equal [1, 2, 3, 4], event.animation_frames.to_a
    assert_nil event.pellets
    assert_nil event.kick
    assert_equal 25, @ps.ammo[:shells]
    assert_equal 0.5, @ps.current_weapon_cooldown
  end

  def test_fire_axe_uses_quake_deathmatch_four_damage_bonus
    @ps.current_weapon = :axe

    event = @ps.fire_current_weapon(deathmatch: 4)

    assert_equal :axe, event.weapon
    assert_equal 75, event.damage
    assert_equal 25, @ps.ammo[:shells]
  end

  def test_fire_axe_uses_quake_deathmatch_five_damage_bonus
    @ps.current_weapon = :axe

    event = @ps.fire_current_weapon(deathmatch: 5)

    assert_equal :axe, event.weapon
    assert_equal 75, event.damage
    assert_equal 25, @ps.ammo[:shells]
  end

  def test_fire_shotgun_requires_shells
    @ps.ammo[:shells] = 0

    refute @ps.can_fire_current_weapon?
    assert_nil @ps.fire_current_weapon
    assert_equal 0, @ps.ammo[:shells]
    assert_equal :axe, @ps.current_weapon
  end

  def test_fire_shotgun_keeps_quake_ammo_in_deathmatch_four
    event = @ps.fire_current_weapon(deathmatch: 4)

    assert_equal :shotgun, event.weapon
    assert_equal 25, @ps.ammo[:shells]
    assert_equal 0.5, @ps.current_weapon_cooldown
  end

  def test_fire_super_shotgun_matches_quakec_parameters
    @ps.give_weapon(:super_shotgun, ammo_type: :shells, ammo_amount: 0)

    event = @ps.fire_current_weapon

    assert_equal :super_shotgun, event.weapon
    assert_equal "weapons/shotgn2.wav", event.sound
    assert_equal 14, event.pellets
    assert_equal 0.14, event.spread_x
    assert_equal 0.08, event.spread_y
    assert_equal :big, event.kick
    assert_equal 23, @ps.ammo[:shells]
    assert_equal 0.7, @ps.current_weapon_cooldown
  end

  def test_fire_super_shotgun_with_one_shell_falls_back_to_regular_shotgun
    @ps.give_weapon(:super_shotgun, ammo_type: :shells, ammo_amount: 0)
    @ps.ammo[:shells] = 1

    event = @ps.fire_current_weapon

    assert_equal :shotgun, event.weapon
    assert_equal "weapons/guncock.wav", event.sound
    assert_equal 6, event.pellets
    assert_equal 0, @ps.ammo[:shells]
    assert_equal :super_shotgun, @ps.current_weapon
    assert_equal 0.7, @ps.current_weapon_cooldown
  end

  def test_fire_super_shotgun_fallback_keeps_quake_ammo_in_deathmatch_four
    @ps.give_weapon(:super_shotgun, ammo_type: :shells, ammo_amount: 0)
    @ps.ammo[:shells] = 1

    event = @ps.fire_current_weapon(deathmatch: 4)

    assert_equal :shotgun, event.weapon
    assert_equal 1, @ps.ammo[:shells]
    assert_equal :super_shotgun, @ps.current_weapon
    assert_equal 0.7, @ps.current_weapon_cooldown
  end

  def test_fire_nailgun_matches_quakec_parameters
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)

    event = @ps.fire_current_weapon

    assert_equal :nailgun, event.weapon
    assert_equal :spike, event.kind
    assert_equal "weapons/rocket1i.wav", event.sound
    assert_equal 1000.0, event.range
    assert_equal 9, event.damage
    assert_equal :small, event.kick
    assert_equal [1, 2, 3, 4, 5, 6, 7, 8], event.animation_frames.to_a
    assert_nil event.pellets
    assert_equal 29, @ps.ammo[:nails]
    assert_equal 0.2, @ps.current_weapon_cooldown
  end

  def test_fire_super_nailgun_matches_quakec_parameters
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 30)

    event = @ps.fire_current_weapon

    assert_equal :super_nailgun, event.weapon
    assert_equal :spike, event.kind
    assert_equal "weapons/spike2.wav", event.sound
    assert_equal 1000.0, event.range
    assert_equal 18, event.damage
    assert_equal :small, event.kick
    assert_equal [1, 2, 3, 4, 5, 6, 7, 8], event.animation_frames.to_a
    assert_nil event.pellets
    assert_equal 28, @ps.ammo[:nails]
    assert_equal 0.2, @ps.current_weapon_cooldown
  end

  def test_fire_super_nailgun_with_one_nail_falls_back_to_regular_spike
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 1)

    event = @ps.fire_current_weapon

    assert_equal :nailgun, event.weapon
    assert_equal "weapons/rocket1i.wav", event.sound
    assert_equal 9, event.damage
    assert_equal 0, @ps.ammo[:nails]
    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_fire_rocket_launcher_matches_quakec_parameters
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)

    event = @ps.fire_current_weapon

    assert_equal :rocket_launcher, event.weapon
    assert_equal :rocket, event.kind
    assert_equal "weapons/sgun1.wav", event.sound
    assert_equal 1000.0, event.range
    assert_equal 100, event.damage
    assert_equal 20, event.damage_variance
    assert_equal 120, event.radius_damage
    assert_equal :small, event.kick
    assert_equal [1, 2, 3, 4, 5, 6], event.animation_frames.to_a
    assert_nil event.pellets
    assert_equal 4, @ps.ammo[:rockets]
    assert_equal 0.8, @ps.current_weapon_cooldown
  end

  def test_fire_rocket_launcher_requires_rockets
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)

    refute @ps.can_fire_current_weapon?
    assert_nil @ps.fire_current_weapon
    assert_equal 0, @ps.ammo[:rockets]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_fire_lightning_gun_matches_quakec_parameters
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 10)

    event = @ps.fire_current_weapon

    assert_equal :lightning_gun, event.weapon
    assert_equal :lightning, event.kind
    assert_equal "weapons/lhit.wav", event.sound
    assert_equal 600.0, event.range
    assert_equal 30, event.damage
    assert_equal :small, event.kick
    assert_equal [1, 2, 3, 4], event.animation_frames.to_a
    assert_nil event.pellets
    assert_equal 9, @ps.ammo[:cells]
    assert_equal 0.1, @ps.current_weapon_cooldown
  end

  def test_fire_lightning_gun_requires_cells
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 0)

    refute @ps.can_fire_current_weapon?
    assert_nil @ps.fire_current_weapon
    assert_equal 0, @ps.ammo[:cells]
  end

  def test_empty_weapon_fire_switches_to_quakec_best_weapon
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 0)
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 2)
    @ps.current_weapon = :lightning_gun

    assert_nil @ps.fire_current_weapon

    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_best_weapon_matches_quakec_priority_and_skips_lightning_underwater
    @ps.give_weapon(:super_shotgun, ammo_type: :shells, ammo_amount: 0)
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 10)
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 1)
    @ps.ammo[:shells] = 25
    @ps.ammo[:nails] = 2

    assert_equal :lightning_gun, @ps.best_weapon(water_level: 1)
    assert_equal :super_nailgun, @ps.best_weapon(water_level: 2)
  end

  def test_best_weapon_ignores_quake_commented_rocket_fallbacks
    @ps.give_weapon(:grenade_launcher, ammo_type: :rockets, ammo_amount: 5)
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)
    @ps.ammo[:shells] = 0

    assert_equal :axe, @ps.best_weapon
  end

  def test_fire_grenade_launcher_matches_quakec_parameters
    @ps.give_weapon(:grenade_launcher, ammo_type: :rockets, ammo_amount: 5)

    event = @ps.fire_current_weapon

    assert_equal :grenade_launcher, event.weapon
    assert_equal :grenade, event.kind
    assert_equal "weapons/grenade.wav", event.sound
    assert_equal 120, event.damage
    assert_equal 120, event.radius_damage
    assert_equal :small, event.kick
    assert_equal [1, 2, 3, 4, 5, 6], event.animation_frames.to_a
    assert_nil event.pellets
    assert_equal 4, @ps.ammo[:rockets]
    assert_equal 0.6, @ps.current_weapon_cooldown
  end

  def test_fire_grenade_launcher_requires_rockets
    @ps.give_weapon(:grenade_launcher, ammo_type: :rockets, ammo_amount: 0)

    refute @ps.can_fire_current_weapon?
    assert_nil @ps.fire_current_weapon
    assert_equal 0, @ps.ammo[:rockets]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_take_damage_without_armor
    result = @ps.take_damage(5)

    assert_equal({ take: 5, save: 0 }, result)
    assert_equal 95, @ps.health
    assert_equal 0, @ps.armor
    assert_equal 0, @ps.armor_type
  end

  def test_take_damage_ignored_while_invulnerability_active
    @ps.add_powerup(:pentagram, game_time: 10.0)

    result = @ps.take_damage(50, game_time: 39.0)

    assert_equal({ take: 0, save: 0 }, result)
    assert_equal 100, @ps.health
  end

  def test_take_damage_saves_armor_before_quake_invulnerability_return
    @ps.add_armor(100, 2)
    @ps.add_powerup(:pentagram, game_time: 10.0)

    result = @ps.take_damage(10, game_time: 39.0)

    assert_equal({ take: 0, save: 6 }, result)
    assert_equal 100, @ps.health
    assert_equal 94, @ps.armor
    assert_equal 2, @ps.armor_type
  end

  def test_take_damage_saves_armor_before_quake_godmode_return
    @ps.add_armor(100, 2)
    @ps.flags |= Quake::Game::PlayerState::FL_GODMODE

    result = @ps.take_damage(10)

    assert_equal({ take: 0, save: 6 }, result)
    assert_equal 100, @ps.health
    assert_equal 94, @ps.armor
    assert_equal 2, @ps.armor_type
  end

  def test_take_damage_applies_after_invulnerability_expires
    @ps.add_powerup(:pentagram, game_time: 10.0)

    result = @ps.take_damage(50, game_time: 40.01)

    assert_equal({ take: 50, save: 0 }, result)
    assert_equal 50, @ps.health
  end

  def test_take_damage_blocks_at_quake_invulnerability_finish_time
    @ps.add_powerup(:pentagram, game_time: 10.0)

    result = @ps.take_damage(50, game_time: 40.0)

    assert_equal({ take: 0, save: 0 }, result)
    assert_equal 100, @ps.health
  end

  def test_update_powerups_clears_finished_powerups_after_quake_finish_time
    @ps.add_powerup(:quad, game_time: 10.0)
    assert_equal 1.0, @ps.powerup_warning_time[:quad]

    @ps.update_powerups(40.0)
    assert_equal 40.0, @ps.powerup_finished[:quad]
    assert_equal 1.0, @ps.powerup_warning_time[:quad]
    refute @ps.powerup_active?(:quad, game_time: 40.0)
    assert @ps.powerup_item_active?(:quad, game_time: 40.0)

    @ps.update_powerups(40.01)
    refute @ps.powerup_finished.key?(:quad)
    refute @ps.powerup_warning_time.key?(:quad)
  end

  def test_update_powerups_applies_quake_runtime_effect_bits
    @ps.add_powerup(:pentagram, game_time: 10.0)
    @ps.add_powerup(:quad, game_time: 10.0)

    @ps.update_powerups(39.99)
    assert_equal 200, @ps.effects

    @ps.update_powerups(40.0)
    assert_equal 0, @ps.effects
    assert_equal 40.0, @ps.powerup_finished[:pentagram]
    assert_equal 40.0, @ps.powerup_finished[:quad]
    assert @ps.powerup_item_active?(:pentagram, game_time: 40.0)
    assert @ps.powerup_item_active?(:quad, game_time: 40.0)

    @ps.update_powerups(40.01)
    assert_equal 0, @ps.effects
    refute @ps.powerup_finished.key?(:pentagram)
    refute @ps.powerup_finished.key?(:quad)
  end

  def test_clear_powerups_on_death_matches_quake_playerdie_cleanup
    @ps.add_powerup(:pentagram, game_time: 10.0)
    @ps.add_powerup(:quad, game_time: 10.0)
    @ps.add_powerup(:ring, game_time: 10.0)
    @ps.add_powerup(:biosuit, game_time: 10.0)
    @ps.update_powerups(20.0)

    @ps.clear_powerups_on_death

    assert_empty @ps.powerup_finished
    assert_empty @ps.powerup_warning_time
    assert_equal 0, @ps.effects
  end

  def test_apply_changelevel_parms_matches_quake_setchangeparms
    @ps.health = 140
    @ps.add_health(100, mega: true, game_time: 1.0)
    @ps.armor = 75
    @ps.armor_type = 2
    @ps.ammo[:shells] = 4
    @ps.ammo[:nails] = 30
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.add_key(:silver)
    @ps.add_powerup(:quad, game_time: 10.0)
    @ps.update_powerups(20.0)

    @ps.apply_changelevel_parms

    assert_equal 100, @ps.health
    assert_equal 75, @ps.armor
    assert_equal 2, @ps.armor_type
    assert_equal 25, @ps.ammo[:shells]
    assert_equal 30, @ps.ammo[:nails]
    assert_includes @ps.weapons_owned, :nailgun
    refute @ps.has_key?(:silver)
    assert_empty @ps.powerup_finished
    assert_equal 0, @ps.effects
    assert_nil @ps.megahealth_rot_time
    assert_equal "", @ps.deathtype
  end

  def test_apply_changelevel_parms_raises_living_player_to_quake_minimum_health
    @ps.health = 12

    @ps.apply_changelevel_parms

    assert_equal 50, @ps.health
  end

  def test_reset_spawn_runtime_fields_matches_quake_putclientinserver
    @ps.health = 77
    @ps.armor = 40
    @ps.armor_type = 2
    @ps.ammo[:rockets] = 6
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    @ps.flags |= Quake::Game::PlayerState::FL_GODMODE
    @ps.deathtype = "falling"
    @ps.deadflag = Quake::Game::PlayerState::DEAD_DYING
    @ps.view_offset = Quake::Game::PlayerState::DEATH_VIEW_OFFSET
    @ps.weapon_model = ""
    @ps.show_hostile = 42.0
    @ps.add_powerup(:quad, game_time: 10.0)
    @ps.update_powerups(20.0)

    @ps.reset_spawn_runtime_fields

    assert_equal Quake::Game::PlayerState::FL_CLIENT, @ps.flags
    assert_equal "", @ps.deathtype
    assert_equal Quake::Game::PlayerState::DEAD_NO, @ps.deadflag
    assert_equal Quake::Game::PlayerState::DEFAULT_VIEW_OFFSET, @ps.view_offset
    assert_equal "progs/v_rock2.mdl", @ps.current_weapon_model
    assert_equal 0.0, @ps.show_hostile
    assert_empty @ps.powerup_finished
    assert_equal 0, @ps.effects
    assert_equal 77, @ps.health
    assert_equal 40, @ps.armor
    assert_equal 2, @ps.armor_type
    assert_equal 6, @ps.ammo[:rockets]
    assert_includes @ps.weapons_owned, :rocket_launcher
  end

  def test_apply_changelevel_parms_resets_dead_player_like_quake_setnewparms
    @ps.add_sigil(4)
    @ps.armor = 75
    @ps.armor_type = 2
    @ps.flags |= Quake::Game::PlayerState::FL_GODMODE
    @ps.ammo[:shells] = 80
    @ps.ammo[:rockets] = 12
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    @ps.add_key(:gold)
    @ps.add_powerup(:pentagram, game_time: 10.0)
    @ps.health = 0

    @ps.apply_changelevel_parms

    assert_equal 100, @ps.health
    assert_equal 0, @ps.armor
    assert_equal 0, @ps.armor_type
    assert_equal Quake::Game::PlayerState::FL_CLIENT, @ps.flags
    assert_equal({ shells: 25, nails: 0, rockets: 0, cells: 0 }, @ps.ammo)
    assert_equal Set.new(%i[axe shotgun]), @ps.weapons_owned
    assert_equal :shotgun, @ps.current_weapon
    refute @ps.has_key?(:gold)
    assert_empty @ps.powerup_finished
    assert_equal 4, @ps.serverflags
  end

  def test_single_player_backpack_always_switches_like_quake_backpack_touch
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 10)
    @ps.current_weapon = :super_nailgun
    @ps.b_switch = 3

    # items.qc BackpackTouch: "if (!deathmatch) self.weapon = new" — no rank
    # or b_switch gating in single player.
    assert @ps.add_backpack(ammo: { shells: 5 }, weapon: :super_shotgun)
    assert_equal :super_shotgun, @ps.current_weapon
  end

  def test_deathmatch_backpack_keeps_higher_rank_weapon
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 10)
    @ps.current_weapon = :super_nailgun

    assert @ps.add_backpack(ammo: { shells: 5 }, weapon: :super_shotgun, deathmatch: 1)
    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_keys_match_quake_single_pickup_and_consumption
    assert @ps.add_key(:silver)
    refute @ps.add_key(:silver)
    assert @ps.has_key?(:silver)

    assert @ps.consume_key(:silver)
    refute @ps.has_key?(:silver)
    refute @ps.consume_key(:silver)
  end

  def test_add_sigil_ors_quake_serverflags
    assert @ps.add_sigil(1)
    assert @ps.add_sigil(4)

    assert_equal 5, @ps.serverflags
  end

  def test_add_sigil_accepts_missing_quake_spawnflag_bits
    assert @ps.add_sigil(16)

    assert_equal 0, @ps.serverflags
  end

  def test_serverflags_command_matches_quake_development_impulse_math
    @ps.advance_serverflags_command
    @ps.advance_serverflags_command
    @ps.advance_serverflags_command

    assert_equal 7, @ps.serverflags
  end

  def test_take_damage_uses_quake_armor_save_fraction
    @ps.add_armor(100, 2) # yellow armor saves 60%

    result = @ps.take_damage(10)

    assert_equal({ take: 4, save: 6 }, result)
    assert_equal 96, @ps.health
    assert_equal 94, @ps.armor
    assert_equal 2, @ps.armor_type
  end

  def test_take_damage_clears_armor_type_when_armor_is_depleted
    @ps.add_armor(5, 3)

    result = @ps.take_damage(10)

    assert_equal({ take: 5, save: 5 }, result)
    assert_equal 95, @ps.health
    assert_equal 0, @ps.armor
    assert_equal 0, @ps.armor_type
  end

  def test_take_damage_clamps_overkill_health_to_quake_minimum
    @ps.take_damage(250)

    assert_equal(-99, @ps.health)
  end
end
