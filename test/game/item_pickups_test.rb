# frozen_string_literal: true

require_relative "../test_helper"

class ItemPickupsTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def setup
    @ps = Quake::Game::PlayerState.new
  end

  def test_pickup_health
    ent = make_entity("item_health", Vec3.new(100.0, 200.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 75
    events = pickups.check_pickups(Vec3.new(100.0, 200.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :health, events[0][:type]
    assert_equal "items/health1.wav", events[0][:sound]
    assert_equal 100, @ps.health
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    refute ent.removed?
  end

  def test_pickup_health_schedules_quake_regen_state
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    @ps.health = 75
    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 4.0)

    assert_equal 24.0, ent.think_time
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
    assert_equal "maps/b_bh25.bsp", ent.instance_variable_get(:@mdl)
  end

  def test_single_player_pickups_never_schedule_quake_respawn
    entities = [
      make_entity("item_health", Vec3.new(0.0, 0.0, 0.0)),
      make_entity("item_armor1", Vec3.new(5.0, 0.0, 0.0)),
      make_entity("item_shells", Vec3.new(10.0, 0.0, 0.0)),
      make_entity("weapon_nailgun", Vec3.new(15.0, 0.0, 0.0)),
      make_entity("item_artifact_super_damage", Vec3.new(20.0, 0.0, 0.0))
    ]
    pickups = Quake::Game::ItemPickups.new(entities)
    @ps.health = 75

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 4.0)

    assert_equal 5, events.size
    entities.each do |ent|
      # items.qc: nextthink is only set "if (deathmatch)" — single player
      # items stay gone forever.
      assert pickups.picked_up?(ent)
      assert_equal "", ent["model"]
      assert_equal 0.0, ent.think_time
      assert_nil ent.instance_variable_get(:@think)
    end

    assert_empty pickups.update(10_000.0, player_state: @ps)
    entities.each { |ent| assert pickups.picked_up?(ent) }
  end

  def test_single_player_megahealth_rots_but_never_respawns
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    # item_megahealth_rot runs in single player too...
    assert_equal :item_megahealth_rot, ent.instance_variable_get(:@think)
    assert_equal 7.0, ent.think_time

    @ps.health = 100
    events = pickups.update(7.0, player_state: @ps)

    # ...but "if (deathmatch == 1)" gates SUB_regen, so no respawn.
    assert_empty events
    assert pickups.picked_up?(ent)
    assert_nil ent.instance_variable_get(:@think)
    assert_equal 0.0, ent.think_time
    assert_empty pickups.update(10_000.0, player_state: @ps)
  end

  def test_health_pickup_in_quake_deathmatch_two_does_not_respawn
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_bh25.bsp")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 2)

    @ps.health = 75
    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 4.0)
    events = pickups.update(100.0, player_state: @ps)

    assert_empty events
    assert pickups.picked_up?(ent)
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal 0.0, ent.think_time
    assert_nil ent.instance_variable_get(:@think)
  end

  def test_health_pickup_in_quake_deathmatch_four_rejects_invincible_player
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_bh25.bsp")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.health = 75
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 20.0)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 10.0)

    assert_empty events
    assert_equal 75, @ps.health
    refute pickups.picked_up?(ent)
    assert_equal "maps/b_bh25.bsp", ent["model"]
  end

  def test_health_pickup_in_deathmatch_four_rejects_invincible_finish_frame_like_quake
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_bh25.bsp")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.health = 75
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 20.0)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 20.0)

    assert_empty events
    assert_equal 75, @ps.health
    refute pickups.picked_up?(ent)
  end

  def test_health_pickup_in_deathmatch_four_waits_for_quake_checkpowerups_to_clear_invincibility
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_bh25.bsp")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.health = 75
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 20.0)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 20.01)

    assert_empty events
    assert_equal 75, @ps.health
    refute pickups.picked_up?(ent)

    @ps.update_powerups(20.01)
    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 20.01)

    assert_equal 1, events.size
    assert_equal 100, @ps.health
    assert pickups.picked_up?(ent)
  end

  def test_quake_sub_regen_restores_item_model_and_trigger_solidity
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 1.0)
    pickups.update(30.99, player_state: @ps)

    assert pickups.picked_up?(ent)
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)

    events = pickups.update(31.0, player_state: @ps)

    refute pickups.picked_up?(ent)
    assert_equal "maps/b_shell0.bsp", ent["model"]
    assert_equal 1, ent.instance_variable_get(:@solid)
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
    assert_equal "items/itembk2.wav", ent.instance_variable_get(:@respawn_sound)
    assert_equal "items/itembk2.wav", events.fetch(0).fetch(:sound)
  end

  def test_quake_sub_remove_expires_uncollected_backpack
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0))
    ent.think_time = 122.0
    ent.instance_variable_set(:@think, :sub_remove)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.update(121.99, player_state: @ps)

    refute ent.removed?

    events = pickups.update(122.0, player_state: @ps)

    assert_empty events
    assert ent.removed?
    refute pickups.picked_up?(ent)
  end

  def test_removed_quake_item_cannot_be_picked_up
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_shells" => "20")
    ent.instance_variable_set(:@solid, 1)
    ent.instance_variable_set(:@removed, true)
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_empty events
    refute pickups.picked_up?(ent)
    assert_equal 25, @ps.ammo[:shells]
  end

  def test_megahealth_waits_for_quake_rot_before_regen_delay
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_equal :item_megahealth_rot, ent.instance_variable_get(:@think)
    assert_equal 7.0, ent.think_time

    @ps.health = 150
    pickups.update(7.0, player_state: @ps)
    assert_equal 149, @ps.health
    assert_equal :item_megahealth_rot, ent.instance_variable_get(:@think)
    assert_equal 8.0, ent.think_time

    @ps.health = 100
    pickups.update(8.0, player_state: @ps)
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
    assert_equal 28.0, ent.think_time
  end

  def test_megahealth_rot_in_quake_deathmatch_two_does_not_respawn
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 2)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)
    @ps.health = 100
    events = pickups.update(7.0, player_state: @ps)

    assert_empty events
    assert pickups.picked_up?(ent)
    assert_nil ent.instance_variable_get(:@think)
    assert_equal 0.0, ent.think_time
  end

  def test_megahealth_in_quake_deathmatch_four_does_not_start_rot
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2", "model" => "maps/b_bh100.bsp")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)
    update_events = pickups.update(100.0, player_state: @ps)

    assert_equal 1, events.size
    assert_empty update_events
    assert_equal 200, @ps.health
    assert_nil @ps.megahealth_rot_time
    assert pickups.picked_up?(ent)
    assert_nil ent.instance_variable_get(:@think)
    assert_equal 0.0, ent.think_time
  end

  def test_megahealth_rot_uses_quake_owner_when_player_state_not_passed
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_same @ps, ent.instance_variable_get(:@owner)
    assert pickups.owns_megahealth_rot_for?(@ps)

    @ps.health = 150
    pickups.update(7.0)
    assert_equal 149, @ps.health
    assert_equal :item_megahealth_rot, ent.instance_variable_get(:@think)
    assert_equal 8.0, ent.think_time

    @ps.health = 100
    pickups.update(8.0)
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
    assert_equal 28.0, ent.think_time
  end

  def test_megahealth_rot_uses_quake_owner_instead_of_update_player_state
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)
    other = Quake::Game::PlayerState.new

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    @ps.health = 150
    other.health = 175
    pickups.update(7.0, player_state: other)

    assert_equal 149, @ps.health
    assert_equal 175, other.health
    assert_equal :item_megahealth_rot, ent.instance_variable_get(:@think)
    assert_equal 8.0, ent.think_time
  end

  def test_pickup_health_uses_spawned_quake_noise
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@noise, "items/custom_health.wav")
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 75
    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "items/custom_health.wav", events.fetch(0).fetch(:sound)
  end

  def test_pickup_health_uses_spawned_quake_heal_fields
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@healamount, 7)
    ent.instance_variable_set(:@healtype, 0)
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 50
    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 57, @ps.health
  end

  def test_pickup_health_uses_spawned_quake_mega_healtype
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@healamount, 100)
    ent.instance_variable_set(:@healtype, 2)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 3.0)

    assert_equal 200, @ps.health
    assert_equal 8.0, @ps.megahealth_rot_time
  end

  def test_pickup_health_already_full
    ent = make_entity("item_health", Vec3.new(100.0, 200.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(100.0, 200.0, 0.0), @ps)
    assert_empty events
    refute pickups.picked_up?(ent)
    refute_empty ent["model"]
  end

  def test_pickup_out_of_range
    ent = make_entity("item_health", Vec3.new(100.0, 200.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 50
    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_empty events
  end

  def test_pickup_uses_quake_trigger_bounds_when_available
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@mins, Vec3::ORIGIN)
    ent.instance_variable_set(:@maxs, Vec3.new(32.0, 32.0, 56.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 75
    events = pickups.check_pickups(Vec3.new(48.0, 16.0, 24.0), @ps)

    assert_equal 1, events.size
    assert_equal 100, @ps.health
  end

  def test_pickup_rejects_quake_trigger_bounds_separated_on_z
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 128.0))
    ent.instance_variable_set(:@mins, Vec3::ORIGIN)
    ent.instance_variable_set(:@maxs, Vec3.new(32.0, 32.0, 56.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 75
    events = pickups.check_pickups(Vec3.new(16.0, 16.0, 64.0), @ps)

    assert_empty events
    assert_equal 75, @ps.health
  end

  def test_pickup_armor
    ent = make_entity("item_armor1", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_equal 1, events.size
    assert_equal 100, @ps.armor
    assert_equal 1, @ps.armor_type
  end

  def test_armor_pickup_schedules_quake_regen_state
    ent = make_entity("item_armor2", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/armor.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)

    assert_equal 150, @ps.armor
    assert_equal 2, @ps.armor_type
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal "progs/armor.mdl", ent.instance_variable_get(:@mdl)
    assert_equal 27.0, ent.think_time
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
  end

  def test_armor_pickup_in_quake_deathmatch_two_does_not_respawn
    ent = make_entity("item_armor2", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/armor.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 2)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)
    events = pickups.update(100.0, player_state: @ps)

    assert_empty events
    assert pickups.picked_up?(ent)
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal 0.0, ent.think_time
    assert_nil ent.instance_variable_get(:@think)
  end

  def test_armor_pickup_in_quake_deathmatch_four_rejects_invincible_player
    ent = make_entity("item_armor2", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/armor.mdl")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 20.0)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 10.0)

    assert_empty events
    assert_equal 0, @ps.armor
    refute pickups.picked_up?(ent)
    assert_equal "progs/armor.mdl", ent["model"]
  end

  def test_armor_pickup_in_deathmatch_four_rejects_invincible_finish_frame_like_quake
    ent = make_entity("item_armor2", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/armor.mdl")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 20.0)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 20.0)

    assert_empty events
    assert_equal 0, @ps.armor
    refute pickups.picked_up?(ent)
  end

  def test_pickup_ammo
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_equal 1, events.size
    assert_equal 45, @ps.ammo[:shells] # 25 starting + 20
  end

  def test_pickup_ammo_uses_spawned_quake_aflag
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@aflag, 7)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 32, @ps.ammo[:shells]
  end

  def test_pickup_ammo_uses_spawned_quake_weapon_field
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@weapon, 3)
    ent.instance_variable_set(:@aflag, 7)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 25, @ps.ammo[:shells]
    assert_equal 7, @ps.ammo[:rockets]
  end

  def test_pickup_ammo_switches_to_quake_best_weapon_when_current_was_best
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.current_weapon = :shotgun
    ent = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_pickup_ammo_preserves_manual_lower_weapon_selection
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 0)
    @ps.current_weapon = :axe
    ent = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal :axe, @ps.current_weapon
  end

  def test_pickup_cells_does_not_auto_switch_to_lightning_underwater_like_quake
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 0)
    @ps.current_weapon = :shotgun
    ent = make_entity("item_cells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, water_level: 2)

    assert_equal 6, @ps.ammo[:cells]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_pickup_big_shells_uses_quake_spawnflag_amount
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "1")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal 65, @ps.ammo[:shells] # 25 starting + QuakeC aflag 40
  end

  def test_quake_ammo_touch_rejects_item_when_current_ammo_is_full
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.ammo[:shells] = 100

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 3.0)

    assert_empty events
    assert_equal 100, @ps.ammo[:shells]
    assert_equal "maps/b_shell0.bsp", ent["model"]
    refute pickups.picked_up?(ent)
  end

  def test_quake_ammo_touch_picks_up_below_full_and_bounds_ammo
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.ammo[:shells] = 95

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 3.0)

    assert_equal 1, events.size
    assert_equal 100, @ps.ammo[:shells]
    assert_equal "", ent["model"]
    assert pickups.picked_up?(ent)
  end

  def test_ammo_pickup_schedules_quake_regen_state
    ent = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_nail0.bsp")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)

    assert_equal 25, @ps.ammo[:nails]
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal "maps/b_nail0.bsp", ent.instance_variable_get(:@mdl)
    assert_equal 37.0, ent.think_time
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
  end

  def test_ammo_pickup_in_quake_deathmatch_two_does_not_respawn
    ent = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_nail0.bsp")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 2)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)
    events = pickups.update(100.0, player_state: @ps)

    assert_empty events
    assert pickups.picked_up?(ent)
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal 0.0, ent.think_time
    assert_nil ent.instance_variable_get(:@think)
  end

  def test_ammo_pickup_uses_quake_deathmatch_three_fast_respawn
    ent = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0), "model" => "maps/b_nail0.bsp")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 3)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)

    assert_equal 22.0, ent.think_time
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
  end

  def test_legacy_item_weapon_ammo_uses_quake_deathmatch_five_fast_respawn
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2", "model" => "maps/b_rock0.bsp")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 5)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 4.0)

    assert_equal 19.0, ent.think_time
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
  end

  def test_pickup_big_ammo_uses_quake_spawnflag_amounts
    nails = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "1")
    rockets = make_entity("item_rockets", Vec3.new(5.0, 0.0, 0.0), "spawnflags" => "1")
    cells = make_entity("item_cells", Vec3.new(10.0, 0.0, 0.0), "spawnflags" => "1")
    pickups = Quake::Game::ItemPickups.new([nails, rockets, cells])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 3, events.size
    assert_equal 50, @ps.ammo[:nails]
    assert_equal 10, @ps.ammo[:rockets]
    assert_equal 12, @ps.ammo[:cells]
  end

  def test_pickup_legacy_item_weapon_spikes_uses_quake_amounts
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "4")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :legacy_weapon_ammo, events[0][:type]
    assert_equal 20, @ps.ammo[:nails]
  end

  def test_pickup_legacy_item_weapon_uses_spawned_quake_weapon_and_aflag
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@weapon, 3)
    ent.instance_variable_set(:@aflag, 7)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 7, @ps.ammo[:rockets]
  end

  def test_pickup_big_legacy_item_weapon_spikes_uses_quake_amounts
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "12")
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 40, @ps.ammo[:nails]
  end

  def test_legacy_item_weapon_later_quake_flags_take_precedence
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "7")
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 0, @ps.ammo[:nails]
    assert_equal 5, @ps.ammo[:rockets]
    assert_equal 25, @ps.ammo[:shells]
  end

  def test_unflagged_legacy_item_weapon_picks_up_without_ammo_like_quake
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :legacy_weapon_ammo, events[0][:type]
    assert_equal "weapons/lock4.wav", events[0][:sound]
    assert_equal({ shells: 25, nails: 0, rockets: 0, cells: 0 }, @ps.ammo)
    assert pickups.picked_up?(ent)
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
  end

  def test_pickup_weapon
    ent = make_entity("weapon_nailgun", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)
    assert_equal 1, events.size
    assert_equal :weapon, events[0][:type]
    assert_includes @ps.weapons_owned, :nailgun
    assert_equal :nailgun, @ps.current_weapon
    assert_equal 30, @ps.ammo[:nails]
    assert_equal 12.5, @ps.weapon_gettime[2]
  end

  def test_weapon_pickup_honors_quake_w_switch_limit_for_auto_switch
    @ps.w_switch = 3
    ent = make_entity("weapon_rocketlauncher", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal 1, events.size
    assert_includes @ps.weapons_owned, :rocket_launcher
    assert_equal 5, @ps.ammo[:rockets]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_weapon_pickup_zero_quake_w_switch_defaults_to_all_weapon_switches
    @ps.w_switch = 0
    ent = make_entity("weapon_rocketlauncher", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal :rocket_launcher, @ps.current_weapon
  end

  def test_weapon_pickup_schedules_quake_regen_state
    ent = make_entity("weapon_nailgun", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/g_nail.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 3.0)

    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal "progs/g_nail.mdl", ent.instance_variable_get(:@mdl)
    assert_equal 33.0, ent.think_time
    assert_equal :sub_regen, ent.instance_variable_get(:@think)
  end

  def test_weapon_pickup_in_quake_deathmatch_three_leaves_item_in_place
    ent = make_entity("weapon_nailgun", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/g_nail.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 3)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal 1, events.size
    assert_equal :weapon, events[0][:type]
    assert_equal false, events[0][:use_targets]
    assert_includes @ps.weapons_owned, :nailgun
    assert_equal 30, @ps.ammo[:nails]
    refute pickups.picked_up?(ent)
    assert_equal "progs/g_nail.mdl", ent["model"]
    assert_equal 1, ent.instance_variable_get(:@solid)
    assert_equal 0.0, ent.think_time
    assert_nil ent.instance_variable_get(:@think)
  end

  def test_owned_weapon_in_quake_deathmatch_two_leave_mode_is_rejected
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 30)
    ent = make_entity("weapon_nailgun", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/g_nail.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 2)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_empty events
    assert_equal 30, @ps.ammo[:nails]
    refute pickups.picked_up?(ent)
    assert_equal "progs/g_nail.mdl", ent["model"]
    assert_equal 1, ent.instance_variable_get(:@solid)
  end

  def test_pickup_owned_weapon_with_full_ammo_still_removes_like_quake
    @ps.give_weapon(:nailgun, ammo_type: :nails, ammo_amount: 200)
    ent = make_entity("weapon_nailgun", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :weapon, events[0][:type]
    assert_equal 200, @ps.ammo[:nails]
    assert pickups.picked_up?(ent)
  end

  def test_pickup_owned_better_weapon_switches_like_quake_when_dry
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 100)
    @ps.current_weapon = :shotgun
    ent = make_entity("weapon_lightning", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal :lightning_gun, @ps.current_weapon
    assert_equal 100, @ps.ammo[:cells]
    assert pickups.picked_up?(ent)
  end

  def test_deathmatch_pickup_lightning_weapon_does_not_switch_in_water_like_quake
    ent = make_entity("weapon_lightning", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, water_level: 1)

    assert_includes @ps.weapons_owned, :lightning_gun
    assert_equal 15, @ps.ammo[:cells]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_single_player_weapon_pickup_always_switches_like_quake
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 15)
    @ps.current_weapon = :lightning_gun
    ent = make_entity("weapon_nailgun", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    # items.qc weapon_touch: "if (!deathmatch) self.weapon = new" — single
    # player switches even to a lower-ranked weapon.
    assert_equal :nailgun, @ps.current_weapon
  end

  def test_single_player_lightning_pickup_switches_even_in_water_like_quake
    ent = make_entity("weapon_lightning", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, water_level: 2)

    # The FL_INWATER guard is QuakeWorld-only; items.qc v1.06 single player
    # switches unconditionally.
    assert_equal :lightning_gun, @ps.current_weapon
  end

  def test_pickup_not_repeated
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert pickups.picked_up?(ent)

    # Walking over same spot again should not pick up again
    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_empty events
    assert_equal 45, @ps.ammo[:shells]
  end

  def test_dead_player_cannot_pick_up_items
    ent = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.health = 0

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_empty events
    refute pickups.picked_up?(ent)
    assert_equal 25, @ps.ammo[:shells]
  end

  def test_pickup_multiple_items
    shells = make_entity("item_shells", Vec3.new(0.0, 0.0, 0.0))
    nails = make_entity("item_spikes", Vec3.new(5.0, 0.0, 0.0))
    far = make_entity("item_rockets", Vec3.new(500.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([shells, nails, far])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_equal 2, events.size
    assert_equal 45, @ps.ammo[:shells]
    assert_equal 25, @ps.ammo[:nails]
    assert_equal 0, @ps.ammo[:rockets] # too far
  end

  def test_pickup_mega_health
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)
    assert_equal 1, events.size
    assert_equal "items/r_item2.wav", events[0][:sound]
    assert_equal 200, @ps.health
    assert_equal 12.0, @ps.megahealth_rot_time
  end

  def test_quake_megahealth_caps_t_heal_result_at_250
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.health = 249

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)

    assert_equal 1, events.size
    assert_equal 250, @ps.health
    assert_equal 12.0, @ps.megahealth_rot_time
    assert pickups.picked_up?(ent)
  end

  def test_quake_megahealth_rejects_players_already_at_250
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "2")
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.health = 250

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)

    assert_empty events
    assert_equal 250, @ps.health
    refute pickups.picked_up?(ent)
  end

  def test_pickup_rotten_health
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "1")
    pickups = Quake::Game::ItemPickups.new([ent])

    @ps.health = 90
    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_equal 1, events.size
    assert_equal "items/r_item1.wav", events[0][:sound]
    assert_equal 100, @ps.health # 90 + 15 capped at 100
  end

  def test_pickup_health_does_not_revive_dead_player_like_quake
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.health = 0

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_empty events
    assert_equal 0, @ps.health
    refute pickups.picked_up?(ent)
  end

  def test_powerup_pickup_events_use_quake_sounds
    powerups = {
      "item_artifact_super_damage" => "items/damage.wav",
      "item_artifact_invulnerability" => "items/protect.wav",
      "item_artifact_envirosuit" => "items/suit.wav",
      "item_artifact_invisibility" => "items/inv1.wav"
    }

    powerups.each do |classname, sound|
      ps = Quake::Game::PlayerState.new
      ent = make_entity(classname, Vec3.new(0.0, 0.0, 0.0))
      pickups = Quake::Game::ItemPickups.new([ent])

      events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), ps, game_time: 2.0)

      assert_equal sound, events.fetch(0).fetch(:sound)
    end
  end

  def test_powerup_pickup_uses_spawned_quake_noise
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@noise, "items/custom.wav")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_equal "items/custom.wav", events.fetch(0).fetch(:sound)
  end

  def test_pickup_powerup_sets_quake_finished_time
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal 1, events.size
    assert_equal :powerup, events[0][:type]
    assert_equal 42.5, @ps.powerup_finished[:quad]
    assert @ps.powerup_active?(:quad, game_time: 42.49)
    refute @ps.powerup_active?(:quad, game_time: 42.5)
    assert @ps.powerup_item_active?(:quad, game_time: 42.5)
  end

  def test_deathmatch_four_quad_pickup_clears_quake_armor_and_cells
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    @ps.armor = 150
    @ps.armor_type = 2
    @ps.give_weapon(:lightning_gun, ammo_type: :cells, ammo_amount: 40)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal 1, events.size
    assert_equal :powerup, events[0][:type]
    assert_equal 0, @ps.armor
    assert_equal 0, @ps.armor_type
    assert_equal 0, @ps.ammo[:cells]
    assert_equal 42.5, @ps.powerup_finished[:quad]
  end

  def test_recovered_powerup_uses_quake_cnt_finish_time
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@cnt, 18.0)
    ent.instance_variable_set(:@touch, :q_touch)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal 18.0, @ps.powerup_finished[:quad]
  end

  def test_normal_powerup_touch_ignores_quake_cnt_field
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@cnt, 18.0)
    ent.instance_variable_set(:@touch, :powerup_touch)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal 42.5, @ps.powerup_finished[:quad]
  end

  def test_recovered_powerup_keeps_quake_sub_remove_instead_of_regen
    ent = make_entity("item_artifact_invisibility", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/invisibl.mdl")
    ent.instance_variable_set(:@cnt, 18.0)
    ent.instance_variable_set(:@solid, 1)
    ent.instance_variable_set(:@touch, :r_touch)
    ent.instance_variable_set(:@think, :sub_remove)
    ent.think_time = 18.0
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.5)

    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal "progs/invisibl.mdl", ent.instance_variable_get(:@mdl)
    assert_equal :sub_remove, ent.instance_variable_get(:@think)
    assert_equal 18.0, ent.think_time

    pickups.update(18.0, player_state: @ps)

    assert ent.removed?
  end

  def test_powerup_pickup_uses_quake_regen_delays
    quad = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/quaddama.mdl")
    ring = make_entity("item_artifact_invisibility", Vec3.new(100.0, 0.0, 0.0), "model" => "progs/invisibl.mdl")
    [quad, ring].each { |ent| ent.instance_variable_set(:@solid, 1) }
    pickups = Quake::Game::ItemPickups.new([quad, ring], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 5.0)
    pickups.check_pickups(Vec3.new(100.0, 0.0, 0.0), @ps, game_time: 5.0)

    assert_equal "", quad["model"]
    assert_equal "", ring["model"]
    assert_equal 0, quad.instance_variable_get(:@solid)
    assert_equal 0, ring.instance_variable_get(:@solid)
    assert_equal "progs/quaddama.mdl", quad.instance_variable_get(:@mdl)
    assert_equal "progs/invisibl.mdl", ring.instance_variable_get(:@mdl)
    assert_equal 65.0, quad.think_time
    assert_equal 305.0, ring.think_time
    assert_equal :sub_regen, quad.instance_variable_get(:@think)
    assert_equal :sub_regen, ring.instance_variable_get(:@think)
  end

  def test_normal_powerup_pickup_uses_quake_classname_for_timed_effect
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@items, 524_288)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 9.0)

    assert_equal 39.0, @ps.powerup_finished[:quad]
    assert_nil @ps.powerup_finished[:ring]
  end

  def test_all_powerup_pickups_use_quake_30_second_duration
    powerups = {
      "item_artifact_invulnerability" => :pentagram,
      "item_artifact_envirosuit" => :biosuit,
      "item_artifact_invisibility" => :ring
    }

    powerups.each do |classname, powerup|
      ps = Quake::Game::PlayerState.new
      ent = make_entity(classname, Vec3.new(0.0, 0.0, 0.0))
      pickups = Quake::Game::ItemPickups.new([ent])

      pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), ps, game_time: 4.0)

      assert_equal 34.0, ps.powerup_finished[powerup]
    end
  end

  def test_pickup_quake_keys
    silver = make_entity("item_key1", Vec3.new(0.0, 0.0, 0.0))
    gold = make_entity("item_key2", Vec3.new(8.0, 0.0, 0.0))
    gold.instance_variable_set(:@noise, "misc/basekey.wav")
    pickups = Quake::Game::ItemPickups.new([silver, gold])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 2, events.size
    assert_equal [:key, :key], events.map { |event| event[:type] }
    assert_equal ["misc/medkey.wav", "misc/basekey.wav"], events.map { |event| event[:sound] }
    assert @ps.has_key?(:silver)
    assert @ps.has_key?(:gold)
  end

  def test_key_pickup_uses_spawned_quake_items_field
    ent = make_entity("item_key1", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@items, 262_144)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    refute @ps.has_key?(:silver)
    assert @ps.has_key?(:gold)
  end

  def test_key_pickup_rejects_owned_spawned_quake_items_field
    ent = make_entity("item_key1", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@items, 262_144)
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.add_key(:gold)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_empty events
    refute pickups.picked_up?(ent)
  end

  def test_key_pickup_ignores_already_owned_key
    ent = make_entity("item_key1", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.add_key(:silver)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_empty events
    refute pickups.picked_up?(ent)
  end

  def test_key_pickup_applies_quake_cleanup_without_respawn
    ent = make_entity("item_key1", Vec3.new(0.0, 0.0, 0.0), "model" => "progs/w_s_key.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.0)

    assert_equal "item_key1", ent.classname
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal 0.0, ent.think_time
    assert_nil ent.instance_variable_get(:@think)
  end

  def test_pickup_sigil_adds_low_quake_spawnflag_bits_to_serverflags
    ent = make_entity("item_sigil", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "4")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :sigil, events[0][:type]
    assert_equal 4, @ps.serverflags
  end

  def test_pickup_sigil_uses_spawned_quake_noise
    ent = make_entity("item_sigil", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "4")
    ent.instance_variable_set(:@noise, "misc/custom_rune.wav")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "misc/custom_rune.wav", events.fetch(0).fetch(:sound)
  end

  def test_pickup_sigil_centerprints_quake_rune_message
    ent = make_entity("item_sigil", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "4")
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got the rune!", @ps.instance_variable_get(:@centerprint)
  end

  def test_pickup_sigil_applies_quake_cleanup_without_respawn
    ent = make_entity("item_sigil", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "4", "model" => "progs/end3.mdl")
    ent.instance_variable_set(:@solid, 1)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 12.0)

    assert_equal "", ent.classname
    assert_equal "", ent["model"]
    assert_equal 0, ent.instance_variable_get(:@solid)
    assert_equal 0.0, ent.think_time
    assert_nil ent.instance_variable_get(:@think)
  end

  def test_pickup_sigil_without_low_bits_still_pickups_like_quake
    ent = make_entity("item_sigil", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "16")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :sigil, events[0][:type]
    assert_equal 0, @ps.serverflags
    assert pickups.picked_up?(ent)
  end

  def test_pickup_backpack_adds_all_quake_ammo_fields
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "ammo_shells" => "30",
      "ammo_nails" => "40",
      "ammo_rockets" => "5",
      "ammo_cells" => "7"
    )
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal :backpack, events[0][:type]
    assert_equal 55, @ps.ammo[:shells]
    assert_equal 40, @ps.ammo[:nails]
    assert_equal 5, @ps.ammo[:rockets]
    assert_equal 7, @ps.ammo[:cells]
    assert ent.removed?
  end

  def test_pickup_backpack_uses_dropped_quake_runtime_fields
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@ammo_shells, 11)
    ent.instance_variable_set(:@ammo_nails, 12)
    ent.instance_variable_set(:@ammo_rockets, 13)
    ent.instance_variable_set(:@ammo_cells, 14)
    ent.instance_variable_set(:@items, 8)
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal 36, @ps.ammo[:shells]
    assert_equal 12, @ps.ammo[:nails]
    assert_equal 13, @ps.ammo[:rockets]
    assert_equal 14, @ps.ammo[:cells]
    assert_includes @ps.weapons_owned, :super_nailgun
    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_pickup_backpack_grants_quake_axe_item_bit
    @ps.weapons_owned.delete(:axe)
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@items, 4096)
    ent.instance_variable_set(:@ammo_shells, 1)
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_includes @ps.weapons_owned, :axe
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_single_player_backpack_switches_to_quake_axe_item_bit
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@items, 4096)
    ent.instance_variable_set(:@ammo_shells, 1)
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    # items.qc BackpackTouch: "if (!deathmatch) self.weapon = new" — single
    # player switches to the backpack weapon even when it ranks lower.
    assert_equal :axe, @ps.current_weapon
  end

  def test_pickup_backpack_caps_ammo_and_grants_quake_weapon_bit
    @ps.add_ammo(:shells, 75)
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "32",
      "ammo_shells" => "50",
      "ammo_rockets" => "10"
    )
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 1, events.size
    assert_equal 100, @ps.ammo[:shells]
    assert_equal 10, @ps.ammo[:rockets]
    assert_includes @ps.weapons_owned, :rocket_launcher
    assert_equal :rocket_launcher, @ps.current_weapon
    assert pickups.picked_up?(ent)
  end

  def test_pickup_backpack_switches_to_quake_weapon_after_ammo_when_dry
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "64",
      "ammo_cells" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_includes @ps.weapons_owned, :lightning_gun
    assert_equal 5, @ps.ammo[:cells]
    assert_equal :lightning_gun, @ps.current_weapon
  end

  def test_deathmatch_backpack_keeps_better_quake_weapon_selected
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 10)
    @ps.current_weapon = :super_nailgun
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "2",
      "ammo_shells" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_includes @ps.weapons_owned, :super_shotgun
    assert_equal :super_nailgun, @ps.current_weapon
  end

  def test_single_player_backpack_switches_even_from_better_quake_weapon
    @ps.give_weapon(:super_nailgun, ammo_type: :nails, ammo_amount: 10)
    @ps.current_weapon = :super_nailgun
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "2",
      "ammo_shells" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent])

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    # items.qc BackpackTouch: "if (!deathmatch) self.weapon = new".
    assert_includes @ps.weapons_owned, :super_shotgun
    assert_equal :super_shotgun, @ps.current_weapon
  end

  def test_pickup_backpack_honors_quake_b_switch_limit_for_auto_switch
    @ps.b_switch = 3
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "32",
      "ammo_rockets" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_includes @ps.weapons_owned, :rocket_launcher
    assert_equal 5, @ps.ammo[:rockets]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_pickup_backpack_zero_quake_b_switch_defaults_to_all_weapon_switches
    @ps.b_switch = 0
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "32",
      "ammo_rockets" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal :rocket_launcher, @ps.current_weapon
  end

  def test_deathmatch_backpack_does_not_switch_to_lightning_in_water_like_quake
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "64",
      "ammo_cells" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 1)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, water_level: 1)

    assert_includes @ps.weapons_owned, :lightning_gun
    assert_equal 5, @ps.ammo[:cells]
    assert_equal :shotgun, @ps.current_weapon
  end

  def test_deathmatch_three_backpack_with_rocket_weapon_grants_quake_minimum_rockets
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "16",
      "ammo_shells" => "1"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 3)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_includes @ps.weapons_owned, :grenade_launcher
    assert_equal 5, @ps.ammo[:rockets]
  end

  def test_deathmatch_five_backpack_keeps_higher_quake_rocket_count
    @ps.ammo[:rockets] = 7
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "32"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 5)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_includes @ps.weapons_owned, :rocket_launcher
    assert_equal 7, @ps.ammo[:rockets]
  end

  def test_deathmatch_three_backpack_without_weapon_uses_current_quake_weapon_for_rocket_minimum
    @ps.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 0)
    @ps.current_weapon = :rocket_launcher
    @ps.ammo[:rockets] = 0
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "ammo_shells" => "1"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 3)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 5, @ps.ammo[:rockets]
  end

  def test_deathmatch_three_backpack_without_weapon_does_not_add_rockets_for_non_rocket_current_weapon
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "ammo_shells" => "1"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 3)

    pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal 0, @ps.ammo[:rockets]
  end

  def test_deathmatch_four_backpack_adds_quake_bonus_health_only
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "32",
      "ammo_rockets" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.health = 240

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_equal 1, events.size
    assert_equal :backpack, events[0][:type]
    assert_equal "weapons/lock4.wav", events[0][:sound]
    assert_equal 250, @ps.health
    assert_equal 0, @ps.ammo[:rockets]
    refute_includes @ps.weapons_owned, :rocket_launcher
    assert ent.removed?
  end

  def test_deathmatch_four_backpack_uses_quake_warning_sound_above_250_health
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_shells" => "20")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.health = 260

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_equal 270, @ps.health
    assert_equal "items/protect3.wav", events[0][:sound]
    assert_equal 25, @ps.ammo[:shells]
  end

  def test_deathmatch_four_backpack_awards_quake_bonus_powers_at_300_health
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_cells" => "50")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.health = 295
    @ps.ammo[:cells] = 20

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 7.0)

    assert_equal 1, events.size
    assert_equal "weapons/lock4.wav", events[0][:sound]
    assert_equal 305, @ps.health
    assert @ps.powerup_active?(:pentagram, game_time: 36.9)
    assert @ps.powerup_active?(:quad, game_time: 36.9)
    refute @ps.powerup_active?(:pentagram, game_time: 37.1)
    refute @ps.powerup_active?(:quad, game_time: 37.1)
    assert_equal 0, @ps.ammo[:cells]
    assert_equal ["boss1/sight1.wav"], events[0][:extra_sounds]
  end

  def test_deathmatch_four_backpack_rejects_invincible_player_like_quake
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_shells" => "20")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 31.0)
    @ps.health = 260

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_empty events
    assert_equal 260, @ps.health
    assert_equal 25, @ps.ammo[:shells]
    refute pickups.picked_up?(ent)
  end

  def test_deathmatch_four_backpack_rejects_invincible_finish_frame_like_quake
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_shells" => "20")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 31.0)
    @ps.health = 260

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 31.0)

    assert_empty events
    assert_equal 260, @ps.health
    refute pickups.picked_up?(ent)
  end

  def test_deathmatch_four_backpack_waits_for_quake_checkpowerups_to_clear_invincibility
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_shells" => "20")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)
    @ps.add_powerup(:pentagram, game_time: 1.0, finish_time: 31.0)
    @ps.health = 260

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 31.01)

    assert_empty events
    assert_equal 260, @ps.health
    refute pickups.picked_up?(ent)

    @ps.update_powerups(31.01)
    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 31.01)

    assert_equal 1, events.size
    assert_equal 270, @ps.health
    assert pickups.picked_up?(ent)
  end

  def test_health_pickup_event_carries_quake_receive_health_message
    ent = make_entity("item_health", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])
    @ps.health = 75

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You receive 25 health", events[0][:message]
  end

  def test_armor_pickup_event_carries_quake_got_armor_message
    ent = make_entity("item_armor1", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got armor", events[0][:message]
  end

  def test_weapon_pickup_event_uses_quake_weapon_netname
    ent = make_entity("weapon_supershotgun", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got the Double-barrelled Shotgun", events[0][:message]
  end

  def test_ammo_pickup_event_uses_quake_ammo_netname
    ent = make_entity("item_spikes", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got the nails", events[0][:message]
  end

  def test_legacy_weapon_ammo_pickup_uses_quake_spikes_netname
    ent = make_entity("item_weapon", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "4")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got the spikes", events[0][:message]
  end

  def test_key_pickup_event_uses_quake_entity_netname
    ent = make_entity("item_key1", Vec3.new(0.0, 0.0, 0.0))
    ent.instance_variable_set(:@netname, "silver keycard")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got the silver keycard", events[0][:message]
  end

  def test_key_pickup_event_falls_back_to_quake_medieval_key_netname
    ent = make_entity("item_key2", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You got the gold key", events[0][:message]
  end

  def test_powerup_pickup_event_uses_quake_powerup_netname
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 1.0)

    assert_equal "You got the Quad Damage", events[0][:message]
  end

  def test_deathmatch_four_quad_pickup_uses_quake_octapower_netname
    ent = make_entity("item_artifact_super_damage", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 1.0)

    assert_equal "You got the OctaPower", events[0][:message]
  end

  def test_backpack_pickup_message_lists_quake_weapon_and_ammo
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "4", "ammo_shells" => "10", "ammo_nails" => "30"
    )
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You get the Nailgun, 10 shells, 30 nails", events[0][:message]
  end

  def test_backpack_pickup_message_omits_already_owned_quake_weapon
    ent = make_entity(
      "item_backpack",
      Vec3.new(0.0, 0.0, 0.0),
      "items" => "1", "ammo_rockets" => "5"
    )
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_equal "You get 5 rockets", events[0][:message]
  end

  def test_deathmatch_four_backpack_message_is_quake_additional_health
    ent = make_entity("item_backpack", Vec3.new(0.0, 0.0, 0.0), "ammo_shells" => "20")
    pickups = Quake::Game::ItemPickups.new([ent], deathmatch: 4)

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps, game_time: 2.0)

    assert_equal "You get 10 additional health", events[0][:message]
  end

  def test_sigil_pickup_event_has_no_sprint_message
    ent = make_entity("item_sigil", Vec3.new(0.0, 0.0, 0.0), "spawnflags" => "1")
    pickups = Quake::Game::ItemPickups.new([ent])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)

    assert_nil events[0][:message]
    assert_equal "You got the rune!", @ps.instance_variable_get(:@centerprint)
  end

  def test_non_item_entities_ignored
    door = make_entity("func_door", Vec3.new(0.0, 0.0, 0.0))
    player = make_entity("info_player_start", Vec3.new(0.0, 0.0, 0.0))
    pickups = Quake::Game::ItemPickups.new([door, player])

    events = pickups.check_pickups(Vec3.new(0.0, 0.0, 0.0), @ps)
    assert_empty events
  end

  private

  def make_entity(classname, position, extra = {})
    props = {
      "classname" => classname,
      "origin" => "#{position.x} #{position.y} #{position.z}"
    }.merge(extra)
    Quake::Entity.new(props)
  end
end
