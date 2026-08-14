# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/game/monsters"

# Tests for the QuakeC v1.06 monster AI port (ai.qc / fight.qc / monsters.qc /
# combat.qc + the six shareware episode 1 monsters), run against a stubbed
# flat-floor world.
class MonstersTest < Minitest::Test
  Vec3 = Quake::Math::Vec3
  Monsters = Quake::Game::Monsters
  TraceResult = Quake::Physics::TraceResult

  # Deterministic random source (QuakeC random() stand-in).
  class FixedRng
    attr_accessor :value

    def initialize(value = 0.5)
      @value = value
    end

    def rand(*)
      @value
    end
  end

  def build_world(player_origin: Vec3.new(500.0, 0.0, 24.0), rng: FixedRng.new)
    w = Monsters::World.new(rng: rng)
    w.player = Monsters::PlayerTarget.new(origin: player_origin)
    install_flat_floor(w)
    @sounds = []
    @player_damage = []
    @fired_targets = []
    @backpacks = []
    @gibs = []
    @heads = []
    @projectiles = []
    w.on_sound = ->(_m, _chan, name, _vol, _attn) { @sounds << name }
    w.on_damage_player = ->(amount, _attacker, _inflictor) { @player_damage << amount }
    w.on_fire_targets = ->(target, _activator) { @fired_targets << target }
    w.on_spawn_backpack = ->(_m, **kw) { @backpacks << kw }
    w.on_throw_gib = ->(**kw) { @gibs << kw }
    w.on_throw_head = ->(_m, **kw) { @heads << kw }
    w.on_spawn_projectile = ->(**kw) { @projectiles << kw }
    w
  end

  # Solid floor at z = 0; everything above is open.
  def install_flat_floor(w)
    clip = lambda do |p1, p2, plane|
      if p1.z >= plane && p2.z >= plane
        TraceResult.new(all_solid: false, start_solid: false, in_open: true,
                        in_water: false, fraction: 1.0, end_pos: p2,
                        plane_normal: nil, plane_dist: nil)
      elsif p1.z < plane && p2.z < plane
        TraceResult.new(all_solid: true, start_solid: true, in_open: false,
                        in_water: false, fraction: 1.0, end_pos: p2,
                        plane_normal: nil, plane_dist: nil)
      elsif p1.z >= plane
        frac = (p1.z - plane) / (p1.z - p2.z)
        TraceResult.new(all_solid: false, start_solid: false, in_open: true,
                        in_water: false, fraction: frac,
                        end_pos: p1 + (p2 - p1) * frac,
                        plane_normal: Vec3.new(0.0, 0.0, 1.0), plane_dist: plane)
      else
        TraceResult.new(all_solid: false, start_solid: true, in_open: true,
                        in_water: false, fraction: 1.0, end_pos: p2,
                        plane_normal: nil, plane_dist: nil)
      end
    end
    w.trace_point_hook = ->(p1, p2) { clip.call(p1, p2, 0.0) }
    w.trace_box_hook = ->(m, p1, p2) { clip.call(p1, p2, -m.mins.z) }
    w.point_contents_hook = lambda do |p|
      p.z < 0.0 ? Quake::Physics::CONTENTS_SOLID : Quake::Physics::CONTENTS_EMPTY
    end
  end

  def spawn_monster(world, classname, origin: "0 0 24", properties: {})
    ent = Quake::Entity.new(
      { "classname" => classname, "origin" => origin }.merge(properties)
    )
    m = Monsters.setup(ent, world)
    [ent, m]
  end

  def tick(world, ents, dt = 0.1)
    world.game_time += dt
    Array(ents).each { |e| Monsters.update(e, dt, world) }
  end

  # Run the delayed walkmonster_start_go (spawn is randomized 0.1..0.6s out).
  def start_monster(world, ent)
    tick(world, ent, 1.0)
  end

  # ---- walkmonster_start ---------------------------------------------

  def test_walkmonster_start_setup
    world = build_world
    ent, m = spawn_monster(world, "monster_army")

    assert_equal 1, world.total_monsters
    assert_equal Monsters::DAMAGE_NO, m.takedamage # not damageable until start_go

    start_monster(world, ent)

    assert_equal Monsters::DAMAGE_AIM, m.takedamage
    assert_in_delta 20.0, m.yaw_speed # walkmonster_start_go default
    assert_in_delta 25.0, m.view_ofs.z
    assert_equal Monsters::FL_MONSTER, m.flags & Monsters::FL_MONSTER
    assert_equal Monsters::FL_ONGROUND, m.flags & Monsters::FL_ONGROUND
    assert_in_delta 99_999_999.0, m.pausetime
    assert_equal 0, m.frame # soldier $stand1
    assert_in_delta 30.0, m.health
  end

  def test_flymonster_start_setup
    world = build_world
    ent, m = spawn_monster(world, "monster_wizard", origin: "0 0 100")
    start_monster(world, ent)

    assert_equal Monsters::FL_FLY, m.flags & Monsters::FL_FLY
    assert_in_delta 10.0, m.yaw_speed # flymonster default
    assert_in_delta 100.0, m.origin.z # no droptofloor for fliers
    assert_in_delta 80.0, m.health
  end

  def test_patrolling_monster_walks_to_path_corner_target
    world = build_world
    corner = Quake::Entity.new(
      "classname" => "path_corner", "targetname" => "p1", "origin" => "200 0 24"
    )
    world.entities = [corner]
    ent, m = spawn_monster(world, "monster_army", properties: { "target" => "p1" })
    start_monster(world, ent)

    refute_nil m.movetarget
    assert_in_delta 0.0, m.ideal_yaw # corner straight ahead
    # v1.06 brace quirk: th_walk then th_stand ran; pausetime stayed 0, so
    # the next ai_stand hands control back to the walk animation.
    tick(world, ent)
    assert_equal :army_walk2, m.think
  end

  # ---- FindTarget gates ----------------------------------------------

  def test_find_target_ignores_far_players
    world = build_world(player_origin: Vec3.new(2000.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    3.times { tick(world, ent) }

    assert_nil m.enemy
  end

  def test_find_target_requires_infront_at_near_range
    world = build_world(player_origin: Vec3.new(-400.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army") # facing +x, player behind
    start_monster(world, ent)
    3.times { tick(world, ent) }

    assert_nil m.enemy
  end

  def test_find_target_hears_hostile_players_behind
    world = build_world(player_origin: Vec3.new(-400.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    world.player.show_hostile = world.game_time + 1.0 # player fired a weapon
    4.times { tick(world, ent) }

    assert_equal world.player, m.enemy
  end

  def test_find_target_melee_range_wakes_even_behind
    world = build_world(player_origin: Vec3.new(-80.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    tick(world, ent)

    assert_equal world.player, m.enemy
  end

  def test_find_target_ignores_invisible_players
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    world.player.items = Monsters::IT_INVISIBILITY
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    3.times { tick(world, ent) }

    assert_nil m.enemy
  end

  def test_found_target_plays_sight_sound_and_hunts
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    tick(world, ent)

    assert_equal world.player, m.enemy
    assert_includes @sounds, "soldier/sight1.wav"
    assert_equal :army_run1, m.think # HuntTarget: think = th_run
    # SUB_AttackFinished(1) at acquisition (walkmonster_start_go at t=1.0)
    assert_in_delta 2.0, m.attack_finished
    assert_equal m, world.sight_entity
  end

  def test_monster_use_wakes_monster_on_trigger
    world = build_world(player_origin: Vec3.new(2000.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)

    Monsters.use(ent, world.player, world)
    assert_equal :__found_target, m.think
    tick(world, ent)

    assert_equal world.player, m.enemy
    assert_includes @sounds, "soldier/sight1.wav"
  end

  # ---- soldier -------------------------------------------------------

  def test_army_fire_bullet_damage_is_accumulated_multi_damage
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :army_atk5, world)

    assert_includes @sounds, "soldier/sattck1.wav"
    # FireBullets(4, dir, '0.1 0.1 0'): 4 pellets x 4 damage in one call
    assert_equal [16.0], @player_damage
    assert_equal Monsters::EF_MUZZLEFLASH, m.effects & Monsters::EF_MUZZLEFLASH
  end

  def test_army_refire_only_in_nightmare
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :army_atk7, world)
    assert_equal :army_atk8, m.think # skill 0: no refire

    world.skill = 3
    m.cnt = 0
    Monsters.run_state(m, :army_atk7, world)
    assert_equal :army_atk1, m.think # SUB_CheckRefire
    assert_equal 1, m.cnt
  end

  def test_army_pain_sound_throttle
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    rng = world.rng
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)

    rng.value = 0.1 # r < 0.2 -> pain1 branch, pain_finished = time + 0.6
    Monsters.damage(ent, 1, nil, world)
    assert_equal 1, @sounds.count("soldier/pain1.wav")
    assert_equal :army_pain2, m.think

    Monsters.damage(ent, 1, nil, world) # inside the 0.6s window
    assert_equal 1, @sounds.count("soldier/pain1.wav") # throttled
  end

  def test_army_death_fires_targets_and_drops_backpack
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army",
                           properties: { "target" => "door1" })
    start_monster(world, ent)

    Monsters.damage(ent, 30, world.player, world)

    assert_equal ["door1"], @fired_targets # monster_death_use
    assert_equal 1, world.killed_monsters
    assert_equal Monsters::DAMAGE_NO, m.takedamage
    assert_includes @sounds, "soldier/death1.wav"
    assert_equal :army_cdie2, m.think # rng 0.5: !(random < 0.5) -> cdie branch

    2.times { tick(world, ent) } # cdie2, cdie3
    assert_equal [{ shells: 5 }], @backpacks
    assert_equal Monsters::SOLID_NOT, m.solid
  end

  def test_army_gib_death_below_minus_35
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)

    Monsters.damage(ent, 70, world.player, world) # 30 - 70 = -40 < -35

    assert_includes @sounds, "player/udeath.wav"
    assert_equal [{ model: "progs/h_guard.mdl" }], @heads
    assert_equal %w[progs/gib1.mdl progs/gib2.mdl progs/gib3.mdl],
                 @gibs.map { |g| g[:model] }
    assert m.dead
  end

  def test_soldier_no_gib_at_minus_30
    world = build_world(player_origin: Vec3.new(200.0, 0.0, 24.0))
    ent, = spawn_monster(world, "monster_army")
    start_monster(world, ent)

    Monsters.damage(ent, 60, world.player, world) # 30 - 60 = -30, not < -35

    assert_empty @heads
    assert_includes @sounds, "soldier/death1.wav"
  end

  # ---- dog -----------------------------------------------------------

  def test_dog_leap_sets_velocity_and_touch
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :dog_leap2, world)

    assert_in_delta 300.0, m.velocity.x # dir * 300 + '0 0 200'
    assert_in_delta 0.0, m.velocity.y
    assert_in_delta 200.0, m.velocity.z
    assert_equal :dog_jump_touch, m.touch
    assert_equal 0, m.flags & Monsters::FL_ONGROUND
  end

  def test_dog_leap_lands_and_returns_to_run
    world = build_world(player_origin: Vec3.new(500.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :dog_leap2, world)
    10.times { tick(world, ent) }

    assert_equal Monsters::FL_ONGROUND, m.flags & Monsters::FL_ONGROUND
    assert_nil m.touch # Dog_JumpTouch handed control back
  end

  def test_dog_bite_damage_formula
    world = build_world(player_origin: Vec3.new(60.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters::Dog.dog_bite(m, world)

    # ldmg = (random+random+random) * 8 with random() = 0.5 -> 12
    assert_equal 1, @player_damage.size
    assert_in_delta 12.0, @player_damage.first
  end

  def test_dog_jump_touch_damages_at_speed
    world = build_world(player_origin: Vec3.new(60.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player
    m.velocity = Vec3.new(310.0, 0.0, 0.0) # vlen > 300

    Monsters::Dog.dog_jump_touch(m, world.player, world)

    # ldmg = 10 + 10*random() with random() = 0.5 -> 15
    assert_in_delta 15.0, @player_damage.first
  end

  def test_dog_check_attack_prefers_melee_then_jump
    world = build_world(player_origin: Vec3.new(100.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player

    m.enemy_range = Monsters::RANGE_MELEE
    assert Monsters::Dog.check_attack(m, world)
    assert_equal Monsters::AS_MELEE, m.attack_state

    m.enemy_range = Monsters::RANGE_NEAR # jump gate: 80 <= dist <= 150
    assert Monsters::Dog.check_attack(m, world)
    assert_equal Monsters::AS_MISSILE, m.attack_state
  end

  # ---- zombie --------------------------------------------------------

  def test_zombie_only_dies_by_gibbing
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_zombie")
    start_monster(world, ent)

    # 60 damage in a single frame kills (and always gibs).
    Monsters.damage(ent, 60, world.player, world)

    assert_includes @sounds, "zombie/z_gib.wav"
    assert_equal [{ model: "progs/h_zombie.mdl" }], @heads
    assert_equal 3, @gibs.size
    assert_equal 1, world.killed_monsters
  end

  def test_zombie_pain_resets_health_and_ignores_small_hits
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_zombie")
    start_monster(world, ent)
    frame_before = m.frame

    Monsters.damage(ent, 5, nil, world) # < 9: totally ignored

    assert_in_delta 60.0, m.health # always reset
    assert_equal frame_before, m.frame
    assert_equal 0, m.inpain
  end

  def test_zombie_big_hit_knocks_down
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_zombie")
    start_monster(world, ent)

    Monsters.damage(ent, 25, nil, world)

    assert_equal 2, m.inpain # down on the ground
    assert_equal :zombie_paine2, m.think
    assert_in_delta 60.0, m.health
    assert_includes @sounds, "zombie/z_pain.wav"
  end

  def test_zombie_second_small_hit_within_window_knocks_down
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_zombie")
    start_monster(world, ent)

    Monsters.damage(ent, 10, nil, world) # fast pain anim
    assert_equal 1, m.inpain

    Monsters.damage(ent, 10, nil, world) # while in pain frames: arm 3s window
    assert_in_delta world.game_time + 3.0, m.pain_finished

    m.inpain = 0 # animation finished (zombie_run1 clears inpain)
    Monsters.damage(ent, 10, nil, world) # inside window -> drop
    assert_equal 2, m.inpain
  end

  def test_crucified_zombie_idles_and_takes_no_damage
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_zombie",
                           properties: { "spawnflags" => "1" })

    assert_equal Monsters::MOVETYPE_NONE, m.movetype
    assert_equal Monsters::DAMAGE_NO, m.takedamage
    assert_equal 0, world.total_monsters # never counted
    assert_equal 192, m.frame # $cruc_1
    assert_equal 0.0, Monsters.damage(ent, 100, world.player, world)
    assert_in_delta 60.0, m.health
  end

  def test_zombie_missile_throws_flesh_projectile
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_zombie")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :zombie_atta13, world)

    assert_includes @sounds, "zombie/z_shot1.wav"
    assert_equal 1, @projectiles.size
    p = @projectiles.first
    assert_equal :zombie_gib, p[:kind]
    assert_equal "progs/zom_gib.mdl", p[:model]
    assert_in_delta 10.0, p[:damage] # ZombieGrenadeTouch damage
    assert_in_delta 200.0, p[:velocity].z # velocity_z override
    assert_in_delta 2.5, p[:lifetime]
  end

  # ---- wizard --------------------------------------------------------

  def test_wizard_attack_spits_two_delayed_wizspikes
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_wizard", origin: "0 0 100")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :wiz_fast1, world) # Wiz_StartFast
    assert_equal 2, m.pending.size

    tick(world, ent, 0.35) # left spit at +0.3
    assert_equal 1, @projectiles.size
    tick(world, ent, 0.5) # right spit at +0.8
    assert_equal 2, @projectiles.size

    @projectiles.each do |p|
      assert_equal :wizspike, p[:kind]
      assert_equal "progs/w_spike.mdl", p[:model]
      assert_in_delta 9.0, p[:damage] # weapons.qc spike_touch
      assert_in_delta 600.0, p[:velocity].length, 0.5
    end
  end

  def test_wizard_pain_flinch_gate
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    rng = world.rng
    ent, m = spawn_monster(world, "monster_wizard", origin: "0 0 100")
    start_monster(world, ent)
    frame_before = m.frame

    rng.value = 0.9 # random*70 = 63 > 10 -> no flinch
    Monsters.damage(ent, 10, nil, world)
    assert_includes @sounds, "wizard/wpain.wav"
    assert_equal frame_before, m.frame

    rng.value = 0.1 # 7 < 10 -> flinch
    Monsters.damage(ent, 10, nil, world)
    assert_equal 42, m.frame # $pain1
  end

  def test_wizard_gib_threshold_minus_40
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_wizard", origin: "0 0 100")
    start_monster(world, ent)

    Monsters.damage(ent, 121, world.player, world) # 80 - 121 = -41 < -40

    assert_equal [{ model: "progs/h_wizard.mdl" }], @heads
    assert_equal %w[progs/gib2.mdl progs/gib2.mdl progs/gib2.mdl],
                 @gibs.map { |g| g[:model] }
  end

  # ---- demon ---------------------------------------------------------

  def test_demon_leap_velocity_and_jump_touch_damage
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_demon1")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters.run_state(m, :demon1_jump4, world)
    assert_in_delta 600.0, m.velocity.x # dir * 600 + '0 0 250'
    assert_in_delta 250.0, m.velocity.z
    assert_equal :demon_jump_touch, m.touch

    Monsters::Demon.demon_jump_touch(m, world.player, world)
    # ldmg = 40 + 10*random() with random() = 0.5 -> 45
    assert_in_delta 45.0, @player_damage.first
  end

  def test_demon_melee_damage
    world = build_world(player_origin: Vec3.new(80.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_demon1")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters::Demon.melee(m, 200.0, world)

    assert_includes @sounds, "demon/dhit2.wav"
    # ldmg = 10 + 5*random() with random() = 0.5 -> 12.5
    assert_in_delta 12.5, @player_damage.first
  end

  def test_demon_pain_suppressed_while_leaping
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_demon1")
    start_monster(world, ent)
    m.touch = :demon_jump_touch

    Monsters.damage(ent, 50, nil, world)
    refute_includes @sounds, "demon/dpain1.wav"
  end

  # ---- shambler ------------------------------------------------------

  def test_shambler_melee_damage_formulas
    world = build_world(player_origin: Vec3.new(80.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_shambler")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters::Shambler.smash_damage(m, world)
    # (random+random+random) * 40 with random() = 0.5 -> 60
    assert_in_delta 60.0, @player_damage[0]

    Monsters::Shambler.claw(m, 250.0, world)
    # (random+random+random) * 20 with random() = 0.5 -> 30
    assert_in_delta 30.0, @player_damage[1]
    assert_includes @sounds, "shambler/smack.wav"
  end

  def test_shambler_lightning_bolt_damages_player_once
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_shambler")
    start_monster(world, ent)
    m.enemy = world.player
    beams = []
    world.on_spawn_beam = ->(**kw) { beams << kw }

    Monsters::Shambler.cast_lightning(m, world)

    assert_equal 1, beams.size
    assert_in_delta 40.0, beams.first[:from].z - m.origin.z # org = origin + '0 0 40'
    assert_equal [10.0], @player_damage # LightningDamage(…, 10)
  end

  def test_shambler_takes_half_damage_from_explosions_rule
    world = build_world
    ent, = spawn_monster(world, "monster_shambler")
    soldier_ent, = spawn_monster(world, "monster_army", origin: "100 0 24")

    assert_in_delta 0.5, Monsters.radius_damage_scale(ent)
    assert_in_delta 1.0, Monsters.radius_damage_scale(soldier_ent)
  end

  def test_shambler_gib_threshold_minus_60
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_shambler")
    start_monster(world, ent)

    Monsters.damage(ent, 655, world.player, world) # 600 - 655 = -55: no gib
    assert_empty @heads
    assert_includes @sounds, "shambler/sdeath.wav"
  end

  def test_shambler_pain_gate_and_throttle
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    rng = world.rng
    ent, m = spawn_monster(world, "monster_shambler")
    start_monster(world, ent)
    frame_before = m.frame

    rng.value = 0.9 # random*400 = 360 > 50 -> no flinch, sound still plays
    Monsters.damage(ent, 50, nil, world)
    assert_includes @sounds, "shambler/shurt2.wav"
    assert_equal frame_before, m.frame

    rng.value = 0.1 # 40 < 50 -> flinch, 2s throttle armed
    Monsters.damage(ent, 50, nil, world)
    assert_equal 77, m.frame # $pain1
    assert_in_delta world.game_time + 2.0, m.pain_finished
  end

  # ---- combat.qc monster rules --------------------------------------

  def test_infighting_switches_enemy_except_same_class
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    dog_ent, dog = spawn_monster(world, "monster_dog", origin: "0 0 24")
    _dog2_ent, dog2 = spawn_monster(world, "monster_dog", origin: "150 0 24")
    _army_ent, army = spawn_monster(world, "monster_army", origin: "-150 0 24")
    [dog_ent, _dog2_ent, _army_ent].each { |e| start_monster(world, e) }

    dog.enemy = world.player
    Monsters.damage(dog_ent, 1, dog2, world) # same class: no infight
    assert_equal world.player, dog.enemy

    Monsters.damage(dog_ent, 1, army, world) # different class: get mad
    assert_equal army, dog.enemy
    assert_equal world.player, dog.oldenemy # remembers the player
  end

  def test_soldiers_infight_even_with_their_own_class
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    a_ent, a = spawn_monster(world, "monster_army", origin: "0 0 24")
    _b_ent, b = spawn_monster(world, "monster_army", origin: "150 0 24")
    [a_ent, _b_ent].each { |e| start_monster(world, e) }

    Monsters.damage(a_ent, 1, b, world)
    assert_equal b, a.enemy # "|| self.classname == monster_army"
  end

  def test_nightmare_skill_throttles_pain_frames
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    world.skill = 3
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)

    Monsters.damage(ent, 5, nil, world)
    assert_in_delta world.game_time + 5.0, m.pain_finished
  end

  def test_killed_clamps_health_for_gib_velocity
    world = build_world(player_origin: Vec3.new(300.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_army")
    start_monster(world, ent)

    Monsters.damage(ent, 1000, world.player, world)
    assert_in_delta(-99.0, m.health) # combat.qc Killed clamp
  end

  def test_ai_melee_range_and_damage
    world = build_world(player_origin: Vec3.new(50.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player

    Monsters::Fight.ai_melee(m, world)
    # fight.qc ai_melee: (random+random+random) * 3 with random()=0.5 -> 4.5
    assert_in_delta 4.5, @player_damage.first

    @player_damage.clear
    world.player.origin = Vec3.new(70.0, 0.0, 24.0) # > 60: out of reach
    Monsters::Fight.ai_melee(m, world)
    assert_empty @player_damage
  end

  def test_generic_check_attack_melee_gate
    world = build_world(player_origin: Vec3.new(80.0, 0.0, 24.0))
    ent, m = spawn_monster(world, "monster_dog")
    start_monster(world, ent)
    m.enemy = world.player
    m.enemy_range = Monsters::RANGE_MELEE

    assert Monsters::Fight.check_attack(m, world)
    assert_equal 0, m.frame # dog_atta1 entered ($attack1 is dog frame 0)
    assert_equal :dog_atta2, m.think
  end

  def test_frames_match_qc_frame_order
    # Spot checks of derived $frame indices (frame 0 = first $frame).
    assert_equal 0, Monsters::Soldier.frames[:stand1]
    assert_equal 81, Monsters::Soldier.frames[:shoot1]
    assert_equal 90, Monsters::Soldier.frames[:prowl_1]
    assert_equal 60, Monsters::Dog.frames[:leap1]
    assert_equal 192, Monsters::Zombie.frames[:cruc_1]
    assert_equal 29, Monsters::Wizard.frames[:magatt1]
    assert_equal 54, Monsters::Demon.frames[:attacka1]
    assert_equal 65, Monsters::Shambler.frames[:magic1]
  end
end
