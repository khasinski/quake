# frozen_string_literal: true

require "sdl2"
require_relative "../test_helper"
require_relative "../../lib/quake/wad/reader"
require_relative "../../lib/quake/camera"
require_relative "../../lib/quake/physics/player"
require_relative "../../lib/quake/game/player_state"
require_relative "../../lib/quake/game/item_pickups"
require_relative "../../lib/quake/game/brush_entities"
require_relative "../../lib/quake/sound/events"
require_relative "../../lib/quake/game/engine"

# Engine.new(progs: true): the real progs.dat server drives the game, and
# Engine.new(progs: false) must stay exactly as it was.
class ProgsEngineTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
  end

  def teardown
    @engine&.shutdown
  end

  # --- spawning ---------------------------------------------------------

  def test_progs_engine_spawns_e1m1_through_the_quakec_program
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    assert_predicate engine, :progs?
    assert engine.server.active?
    assert_equal "e1m1", engine.server.map_name
    assert_equal 23, engine.server.vm.global("total_monsters").to_i
    assert_equal "the Slipgate Complex", engine.hud_stats[:level_name]

    monsters = engine.entities.select { |view| view.classname.start_with?("monster_") }

    refute_empty monsters
    assert_includes monsters.map { |view| view["model"] }, "progs/soldier.mdl"
  end

  def test_progs_engine_puts_the_client_in_the_server
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict

    assert_equal 1, client.num
    assert_in_delta 100.0, client.health
    # PutClientInServer's fixangle is consumed into the mouse-look proxy
    assert_in_delta 0.0, client.fixangle
    assert_in_delta client.angles[1], engine.player.yaw
    assert_in_delta client.origin[2] + client.view_ofs[2], engine.camera.position.z, 0.1
  end

  def test_progs_load_sends_initial_quake_serverinfo
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    info = engine.progs_serverinfo
    assert_equal Quake::Game::ProgsServices::PROTOCOL_VERSION, engine.progs_protocol_version
    assert_equal 1, info[:max_clients]
    assert_equal Quake::Game::ProgsServices::GAME_COOP, info[:gametype]
    assert_equal "the Slipgate Complex", info[:level_name]
    assert_equal engine.server.model_precache, info[:model_precache]
    assert_equal engine.server.sound_precache, info[:sound_precache]
    assert_equal 1, engine.progs_viewentity
    assert_equal 3, engine.progs_signon
    assert_includes engine.active_notify_lines, "VERSION 1.09 SERVER (5927 CRC)"
  end

  def test_progs_load_runs_local_quake_signon_spawn_flow
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.server.clients[0]

    assert client.spawned
    assert_equal 3, engine.progs_signon
    assert_equal "player", engine.progs_scoreboard.fetch(0).fetch(:name)
    assert_equal 0, engine.progs_scoreboard.fetch(0).fetch(:frags)
    assert_equal 0, engine.progs_scoreboard.fetch(0).fetch(:colors)
    assert_equal 23, engine.progs_client_stats[Quake::Game::Engine::STAT_TOTALMONSTERS]
    assert_equal 6, engine.progs_client_stats[Quake::Game::Engine::STAT_TOTALSECRETS]
    assert_equal 100, engine.progs_client_stats[Quake::Game::Engine::STAT_HEALTH]
    assert_in_delta engine.server.time, engine.progs_server_times[0]
  end

  def test_progs_load_sends_quake_name_and_color_before_spawn
    engine = progs_engine
    engine.progs_player_name = "sixteen-char-name"
    engine.progs_player_color = 0xef
    engine.load_map("maps/e1m1.bsp")
    client = engine.server.clients[0]

    assert_equal "sixteen-char-na", client.name
    assert_equal "sixteen-char-na", engine.progs_scoreboard.fetch(0).fetch(:name)
    assert_equal 0xdd, client.colors
    assert_equal 0xdd, engine.progs_scoreboard.fetch(0).fetch(:colors)
    assert_equal 14.0, client.edict.team
  end

  def test_first_client_datagram_finishes_quake_signon_after_spawn
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.tick(0.05)

    assert_equal 4, engine.progs_signon
  end

  # --- the renderer's view of the world ---------------------------------

  def test_entity_views_expose_what_the_renderers_read
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    soldier = engine.entities.find { |view| view.classname == "monster_army" }

    refute_nil soldier
    assert_equal "progs/soldier.mdl", soldier["model"]
    assert_nil soldier.model_index
    refute_predicate soldier, :brush_entity?
    refute_predicate soldier, :removed?
    assert_kind_of Quake::Math::Vec3, soldier.position
    assert_kind_of Quake::Math::Vec3, soldier.angles
    assert_kind_of Quake::Math::Vec3, soldier.velocity
    assert_kind_of Integer, soldier.frame
    assert_kind_of Integer, soldier.skin
    assert_kind_of Integer, soldier.effects
    assert_operator soldier.health, :>, 0.0
    # every alias model the level references is preloaded and renderable
    assert engine.instance_variable_get(:@mdl_cache).key?("progs/soldier.mdl")
  end

  def test_entity_views_prefer_decoded_client_entity_updates
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    soldier = engine.entities.find { |view| view.classname == "monster_army" }

    engine.progs_entity_update(
      soldier.num,
      model: "progs/flame.mdl",
      modelindex: 3,
      frame: 7,
      colormap: 2,
      skin: 4,
      effects: 8,
      origin: [11.0, 22.0, 33.0],
      angles: [5.0, 90.0, 15.0],
      forcelink: false
    )

    assert_equal "progs/flame.mdl", soldier.model
    assert_equal Quake::Math::Vec3.new(11.0, 22.0, 33.0), soldier.position
    assert_equal Quake::Math::Vec3.new(5.0, 90.0, 15.0), soldier.angles
    assert_equal 7, soldier.frame
    assert_equal 2, soldier.colormap
    assert_equal 4, soldier.skin
    assert_equal 8, soldier.effects
  end

  def test_brush_submodel_views_carry_a_model_index
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    doors = engine.entities.select(&:brush_entity?)

    refute_empty doors
    doors.each do |view|
      assert_match(/\A\*\d+\z/, view["model"])
      assert_kind_of Integer, view.model_index
      assert_operator view.model_index, :>, 0
    end
  end

  def test_freed_and_modelless_edicts_report_removed
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    view = engine.entities.find { |candidate| candidate["model"]&.end_with?(".mdl") }
    edict = view.edict

    refute_predicate view, :removed?

    edict.modelindex = 0.0

    assert_predicate view, :removed?
  end

  def test_the_view_list_follows_edicts_appearing_and_disappearing
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    before = engine.entities.length
    engine.tick(0.05)

    assert_operator engine.entities.length, :>, 0
    # the same edict slot always maps to the same view object, so the
    # renderer's per-entity animation phase stays stable
    first = engine.entities.first
    engine.tick(0.05)

    assert_same first, engine.entities.first
    assert_operator (engine.entities.length - before).abs, :<, before
  end

  # --- ticking ----------------------------------------------------------

  def test_tick_advances_server_time_and_clamps_long_frames
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    start = engine.server.time
    engine.tick(0.05)

    assert_in_delta start + 0.05, engine.server.time, 1e-6

    # Host_FilterTime never lets one frame exceed 0.1s
    before = engine.server.time
    engine.tick(1.0)

    assert_in_delta before + 0.1, engine.server.time, 1e-6
  end

  def test_holding_forward_moves_the_player_and_the_camera
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    start = client.origin.dup
    engine.set_keys(SDL::SCANCODE_W => true)
    20.times { engine.tick(0.05) }

    moved = ::Math.sqrt(((client.origin[0] - start[0])**2) + ((client.origin[1] - start[1])**2))

    assert_operator moved, :>, 100.0
    assert_in_delta client.origin[0] + client.view_ofs[0], engine.camera.position.x, 0.1
    assert_in_delta client.v_angle[1], engine.camera.yaw, 1e-6
    # SV_ClientThink shows a third of the view pitch on the body
    assert_in_delta(-client.v_angle[0] / 3.0, client.angles[0], 1e-6)
  end

  def test_standing_still_leaves_the_player_where_it_spawned
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    start = client.origin.dup
    10.times { engine.tick(0.05) }

    assert_in_delta start[0], client.origin[0], 1.0
    assert_in_delta start[1], client.origin[1], 1.0
  end

  def test_attack_button_reaches_the_quakec_program
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.set_attack(true)
    engine.tick(0.05)
    client = engine.progs_client_edict

    assert_in_delta 1.0, client.button0
    # W_Attack fired the shotgun, so shells went down
    engine.tick(0.05)

    assert_operator client.ammo_shells.to_i, :<, 25
  end

  def test_queued_impulse_is_delivered_once
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.queue_impulse(1)
    engine.tick(0.05)
    client = engine.progs_client_edict

    # ImpulseCommands zeroes self.impulse after handling it
    assert_in_delta 0.0, client.impulse
    assert_equal :axe, engine.player_stats.current_weapon
  end

  # --- HUD --------------------------------------------------------------

  def test_hud_stats_shim_reports_the_client_edicts_state
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    stats = engine.player_stats
    client = engine.progs_client_edict

    assert_equal 100, stats.health
    assert_predicate stats, :alive?
    assert_equal 0, stats.armor
    assert_equal :shotgun, stats.current_weapon
    assert_equal :shells, stats.current_ammo_type
    assert_equal 25, stats.current_ammo_count
    assert_equal({ shells: 25, nails: 0, rockets: 0, cells: 0 }, stats.ammo)
    assert_includes stats.weapons_owned, :shotgun
    assert_includes stats.weapons_owned, :axe
    assert_empty stats.keys_owned
    refute stats.powerup_item_active?(:quad, game_time: 0.0)

    client.health = 37.0
    client.ammo_shells = 3.0
    client.currentammo = 3.0
    engine.tick(0.05)

    assert_equal 37, engine.player_stats.health
    assert_equal 3, engine.player_stats.current_ammo_count
  end

  def test_progs_damage_feedback_uses_quake_client_damage_fields
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    inflictor = engine.server.edicts.each_active.find { |ed| ed.num > 1 }
    client.origin = [0.0, 0.0, 0.0]
    client.angles = [0.0, 0.0, 0.0]
    client.v_angle = [0.0, 0.0, 0.0]
    client.punchangle = [0.0, 0.0, 0.0]
    inflictor.origin = [100.0, 0.0, 0.0]
    inflictor.mins = [0.0, 0.0, 0.0]
    inflictor.maxs = [0.0, 0.0, 0.0]
    client.dmg_save = 6.0
    client.dmg_take = 14.0
    client.dmg_inflictor = inflictor.num.to_f

    engine.tick(0.05)

    assert_equal 0.0, client.dmg_save
    assert_equal 0.0, client.dmg_take
    assert_in_delta 0.25, engine.player_stats.face_anim_time
    shift = engine.instance_variable_get(:@damage_cshift)
    assert_equal [220, 50, 50], shift.color
    assert_in_delta 30.0, shift.percent
    assert_operator engine.instance_variable_get(:@damage_kick_time), :>, 0.0
    assert_operator engine.instance_variable_get(:@damage_kick_pitch), :>, 0.0
  end

  def test_hud_stats_come_from_the_quakec_globals
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.server.vm.set_global("killed_monsters", 4.0)
    engine.server.vm.set_global("found_secrets", 2.0)
    engine.progs_update_stat(Quake::Game::Engine::STAT_MONSTERS, 4)
    engine.progs_update_stat(Quake::Game::Engine::STAT_SECRETS, 2)
    stats = engine.hud_stats

    assert_equal 4, stats[:monsters]
    assert_equal 23, stats[:total_monsters]
    assert_equal 2, stats[:secrets]
    assert_equal 6, stats[:total_secrets]
    refute stats[:intermission]
    assert_equal engine.game_time, stats[:time]
  end

  def test_hud_stats_use_client_stat_messages_when_present
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_update_stat(Quake::Game::Engine::STAT_TOTALMONSTERS, 10)
    engine.progs_update_stat(Quake::Game::Engine::STAT_TOTALSECRETS, 3)
    engine.progs_update_stat(Quake::Game::Engine::STAT_MONSTERS, 0)
    engine.progs_update_stat(Quake::Game::Engine::STAT_SECRETS, 0)
    engine.progs_increment_stat(:monsters)
    engine.progs_increment_stat(:secrets)

    stats = engine.hud_stats
    assert_equal 1, stats[:monsters]
    assert_equal 10, stats[:total_monsters]
    assert_equal 1, stats[:secrets]
    assert_equal 3, stats[:total_secrets]
    assert_raises(RuntimeError) { engine.progs_update_stat(Quake::Game::Engine::MAX_CL_STATS, 1) }
    assert_raises(RuntimeError) { engine.progs_update_stat(-1, 1) }
  end

  def test_clientdata_messages_drive_progs_hud_state
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_clientdata(
      viewheight: 22,
      idealpitch: 0,
      punchangle: [1, 2, 3],
      velocity: [16, 32, 48],
      items: Quake::Game::Engine::ProgsHudState::IT_AXE |
             Quake::Game::Engine::ProgsHudState::IT_LIGHTNING |
             Quake::Game::Engine::ProgsHudState::IT_ARMOR2,
      onground: true,
      inwater: false,
      weaponframe: 4,
      armor: 77,
      weapon_model_index: 2,
      health: 88,
      currentammo: 9,
      ammo: { shells: 1, nails: 2, rockets: 3, cells: 9 },
      activeweapon: Quake::Game::Engine::ProgsHudState::IT_LIGHTNING
    )

    stats = engine.player_stats
    assert_equal 88, stats.health
    assert_equal 77, stats.armor
    assert_equal 2, stats.armor_type
    assert_equal :lightning_gun, stats.current_weapon
    assert_equal :cells, stats.current_ammo_type
    assert_equal 9, stats.current_ammo_count
    assert_equal({ shells: 1, nails: 2, rockets: 3, cells: 9 }, stats.ammo)
    assert_equal 88, engine.progs_client_stats[Quake::Game::Engine::STAT_HEALTH]
    assert_equal Quake::Game::Engine::ProgsHudState::IT_LIGHTNING,
                 engine.progs_client_stats[Quake::Game::Engine::STAT_ACTIVEWEAPON]
  end

  def test_progs_datagram_emits_time_and_clientdata_messages
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    engine.progs_server_times.fill(nil)

    client.view_ofs = [0.0, 0.0, 30.0]
    client.idealpitch = -2.0
    client.punchangle = [1.0, 0.0, -3.0]
    client.velocity = [32.0, 0.0, -48.0]
    client.flags = (client.flags.to_i | Quake::Server::FL_ONGROUND).to_f
    client.waterlevel = 2.0
    client.weaponframe = 6.0
    client.armorvalue = 37.0
    client.health = 88.0
    client.currentammo = 5.0
    client.ammo_shells = 30.0
    client.ammo_nails = 11.0
    client.ammo_rockets = 7.0
    client.ammo_cells = 9.0

    engine.send(:progs_emit_client_datagram, client)

    data = engine.progs_clientdata
    assert_equal [engine.server.time, nil], engine.progs_server_times
    assert_equal 30, data[:viewheight]
    assert_equal(-2, data[:idealpitch])
    assert_equal [1, 0, -3], data[:punchangle]
    assert_equal [32, 0, -48], data[:velocity]
    assert data[:onground]
    assert data[:inwater]
    assert_equal 6, data[:weaponframe]
    assert_equal 37, data[:armor]
    assert_equal 88, data[:health]
    assert_equal 5, data[:currentammo]
    assert_equal({ shells: 30, nails: 11, rockets: 7, cells: 9 }, data[:ammo])
  end

  def test_progs_datagram_routes_damage_and_fixangle_through_service_messages
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    inflictor = engine.entities.find { |view| view.classname == "monster_army" }.edict
    engine.game_time = 12.0
    client.dmg_save = 4.0
    client.dmg_take = 12.0
    client.dmg_inflictor = inflictor.num.to_f
    client.fixangle = 1.0
    client.angles = [10.0, 80.0, 5.0]

    engine.send(:progs_emit_client_datagram, client)

    assert_in_delta 12.2, engine.player_stats.face_anim_time
    assert_in_delta 10.0, engine.player.pitch
    assert_in_delta 80.0, engine.player.yaw
    assert_in_delta 0.0, client.dmg_save
    assert_in_delta 0.0, client.dmg_take
    assert_in_delta 0.0, client.fixangle
  end

  def test_progs_datagram_cleans_muzzleflash_after_sending_entity_update
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    engine.progs_entity_updates.clear
    client.effects = Quake::Game::Engine::ENTITY_EFFECT_MUZZLEFLASH.to_f

    engine.send(:progs_send_client_messages, client)

    update = engine.progs_entity_updates.fetch(client.num)
    assert_operator update[:bits] & Quake::Game::ProgsServices::U_EFFECTS, :!=, 0
    assert_equal Quake::Game::Engine::ENTITY_EFFECT_MUZZLEFLASH, update[:effects]
    assert_in_delta 0.0, client.effects
  end

  def test_progs_send_client_messages_skips_datagram_until_begin
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.server.clients[0]
    client.spawned = false
    client.edict.effects = Quake::Game::Engine::ENTITY_EFFECT_MUZZLEFLASH.to_f
    engine.progs_server_times.fill(nil)
    engine.progs_entity_updates.clear

    engine.send(:progs_send_client_messages, client.edict)

    assert_equal [nil, nil], engine.progs_server_times
    refute_includes engine.progs_entity_updates.keys, client.edict.num
    assert_in_delta 0.0, client.edict.effects
  end

  def test_progs_sound_hooks_record_start_and_stop_channels
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_start_sound(7, 2, "weapons/r_exp3.wav",
                             origin: Quake::Math::Vec3.new(1.0, 2.0, 3.0),
                             volume: 128, attenuation: 0.5)
    engine.progs_stop_sound(7, 2)

    sound = engine.progs_sounds.last
    assert_equal 7, sound[:entity]
    assert_equal 2, sound[:channel]
    assert_equal "weapons/r_exp3.wav", sound[:sample]
    assert_equal 128, sound[:volume]
    assert_in_delta 0.5, sound[:attenuation]
    assert_equal({ entity: 7, channel: 2 }, engine.progs_stopped_sounds.last)
  end

  def test_progs_damage_and_setview_hooks_record_client_message_state
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.game_time = 12.0

    engine.progs_setview(1)
    engine.progs_damage(4, 12, engine.player.position + engine.player.forward * 64.0)

    assert_equal 1, engine.progs_viewentity
    assert_in_delta 12.2, engine.player_stats.face_anim_time

    engine.game_time = 20.0
    engine.progs_damage(0, 0, engine.player.position + engine.player.forward * 64.0)

    assert_in_delta 12.2, engine.player_stats.face_anim_time
  end

  def test_scoreboard_messages_update_client_score_entries
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_update_score_name(0, "player")
    engine.progs_update_score_frags(0, 12)
    engine.progs_update_score_colors(0, 0xe3)

    assert_equal [{ name: "player", frags: 12, colors: 0xe3 }], engine.progs_scoreboard
    assert_raises(RuntimeError) { engine.progs_update_score_name(1, "invalid") }
    assert_raises(RuntimeError) { engine.progs_update_score_frags(1, 1) }
    assert_raises(RuntimeError) { engine.progs_update_score_colors(1, 1) }
  end

  def test_reliable_messages_update_score_frags_when_client_edict_changes
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.server.clients[0]

    client.edict.frags = 5.0
    engine.send(:progs_update_reliable_messages)

    assert_equal 5, engine.progs_scoreboard.fetch(0).fetch(:frags)
    assert_equal 5, client.old_frags

    engine.progs_update_score_frags(0, 99)
    engine.send(:progs_update_reliable_messages)

    assert_equal 99, engine.progs_scoreboard.fetch(0).fetch(:frags)
  end

  def test_spawn_baseline_messages_store_entity_baselines
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    snapshot = {
      model: "progs/flame.mdl",
      modelindex: 3,
      frame: 0,
      colormap: 0,
      skin: 0,
      origin: [1.0, 2.0, 3.0],
      angles: [0.0, 90.0, 0.0]
    }
    engine.progs_spawn_baseline(17, snapshot)

    assert_same snapshot, engine.progs_baselines[17]
    assert_raises(RuntimeError) do
      engine.progs_spawn_baseline(Quake::Progs::Edicts::MAX_EDICTS, snapshot)
    end
  end

  def test_progs_load_creates_quake_entity_baselines
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    player = engine.progs_baselines.fetch(1)
    soldier = engine.entities.find { |view| view.classname == "monster_army" }
    soldier_baseline = engine.progs_baselines.fetch(soldier.num)

    assert_equal "progs/player.mdl", player[:model]
    assert_equal 1, player[:colormap]
    assert_equal [0.0, 0.0, 0.0], player[:origin]
    assert_equal "progs/soldier.mdl", soldier_baseline[:model]
    assert_equal soldier.edict.modelindex.to_i, soldier_baseline[:modelindex]
    assert_equal soldier.edict.origin, soldier_baseline[:origin]
    assert_equal soldier.edict.angles, soldier_baseline[:angles]
  end

  def test_progs_spawn_baseline_writer_uses_quake_service_order
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    snapshot = {
      model: engine.progs_model_precache[3],
      modelindex: 3,
      frame: 2,
      colormap: 1,
      skin: 4,
      effects: 0,
      origin: [10.0, 20.0, 30.0],
      angles: [1.0, 2.0, 3.0]
    }
    engine.progs_baselines.clear

    engine.send(:progs_write_spawn_baseline, 17, snapshot)

    baseline = engine.progs_baselines.fetch(17)
    assert_equal engine.progs_model_precache[3], baseline[:model]
    assert_equal 3, baseline[:modelindex]
    assert_equal 2, baseline[:frame]
    assert_equal 1, baseline[:colormap]
    assert_equal 4, baseline[:skin]
    assert_equal [10.0, 20.0, 30.0], baseline[:origin]
    assert_equal [1.0, 2.0, 3.0], baseline[:angles]
  end

  def test_entity_update_messages_store_and_reset_entity_snapshots
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    update = {
      model: "progs/flame.mdl",
      modelindex: 3,
      frame: 7,
      colormap: 0,
      skin: 2,
      effects: 0,
      origin: [1.0, 2.0, 3.0],
      angles: [0.0, 90.0, 0.0],
      forcelink: false
    }
    engine.progs_entity_update(17, update)

    assert_same update, engine.progs_entity_updates[17]

    engine.load_map("maps/e1m1.bsp")
    assert_empty engine.progs_entity_updates
  end

  def test_progs_entity_update_emission_matches_quake_delta_bits
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    soldier = engine.entities.find { |view| view.classname == "monster_army" }
    edict = soldier.edict
    baseline = edict.baseline
    engine.progs_entity_updates.clear

    edict.origin = [baseline[:origin][0] + 0.05, baseline[:origin][1] + 2.0, baseline[:origin][2]]
    edict.angles = [baseline[:angles][0] + 15.0, baseline[:angles][1], baseline[:angles][2]]
    edict.frame = (baseline[:frame] + 1).to_f
    edict.skin = (baseline[:skin] + 2).to_f
    edict.effects = 4.0

    bits = engine.send(:progs_entity_update_bits, edict, baseline)
    engine.send(:progs_write_entity_update, edict, bits)

    update = engine.progs_entity_updates.fetch(edict.num)
    assert_equal baseline[:model], update[:model]
    assert_equal baseline[:origin][0], update[:origin][0]
    assert_equal baseline[:origin][1] + 2.0, update[:origin][1]
    assert_equal baseline[:origin][2], update[:origin][2]
    assert_equal baseline[:angles][0] + 15.0, update[:angles][0]
    assert_equal baseline[:angles][1], update[:angles][1]
    assert_equal baseline[:frame] + 1, update[:frame]
    assert_equal baseline[:skin] + 2, update[:skin]
    assert_equal 4, update[:effects]
    refute_operator update[:bits] & Quake::Game::ProgsServices::U_ORIGIN1, :!=, 0
    assert_operator update[:bits] & Quake::Game::ProgsServices::U_ORIGIN2, :!=, 0
    assert_operator update[:bits] & Quake::Game::ProgsServices::U_ANGLE1, :!=, 0
    assert_operator update[:bits] & Quake::Game::ProgsServices::U_FRAME, :!=, 0
    assert_operator update[:bits] & Quake::Game::ProgsServices::U_SKIN, :!=, 0
    assert_operator update[:bits] & Quake::Game::ProgsServices::U_EFFECTS, :!=, 0
  end

  def test_progs_fat_pvs_includes_leafs_within_eight_units_of_split_plane
    engine = Quake::Game::Engine.allocate
    engine.instance_variable_set(:@level, fake_vis_level)

    front = engine.send(:progs_fat_pvs, [9.0, 0.0, 0.0])
    straddling = engine.send(:progs_fat_pvs, [0.0, 0.0, 0.0])
    back = engine.send(:progs_fat_pvs, [-9.0, 0.0, 0.0])

    assert_equal Set[0], front
    assert_equal Set[0, 1], straddling
    assert_equal Set[1], back
  end

  def test_progs_entity_update_emission_skips_entities_outside_client_pvs
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    soldier = engine.entities.find { |view| view.classname == "monster_army" }
    edict = soldier.edict
    pvs = Set[999]

    refute engine.send(:progs_send_entity_update?, edict, engine.progs_client_edict, pvs)

    pvs = Set[edict.leafnums.first]
    assert engine.send(:progs_send_entity_update?, edict, engine.progs_client_edict, pvs)
  end

  def test_connection_service_messages_update_protocol_time_and_signon_state
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_protocol_version(Quake::Game::ProgsServices::PROTOCOL_VERSION,
                                  expected: Quake::Game::ProgsServices::PROTOCOL_VERSION)
    engine.progs_server_time(1.25)
    engine.progs_server_time(2.5)
    engine.progs_signon(4)
    engine.progs_disconnect

    assert_equal 15, engine.progs_protocol_version
    assert_equal [2.5, 1.25], engine.progs_server_times
    assert_equal 4, engine.progs_signon
    assert_predicate engine, :progs_disconnected?
  end

  def test_serverinfo_messages_update_client_level_precaches_and_scoreboard
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_serverinfo(
      protocol: Quake::Game::ProgsServices::PROTOCOL_VERSION,
      max_clients: 3,
      gametype: Quake::Game::ProgsServices::GAME_DEATHMATCH,
      level_name: "custom arena",
      model_precache: ["", "maps/custom.bsp", "progs/player.mdl"],
      sound_precache: ["", "misc/talk.wav"]
    )

    assert_equal "custom arena", engine.hud_stats[:level_name]
    assert_equal ["", "maps/custom.bsp", "progs/player.mdl"], engine.progs_model_precache
    assert_equal ["", "misc/talk.wav"], engine.progs_sound_precache
    assert_equal 3, engine.progs_scoreboard.length
  end

  def test_serverinfo_rejects_bad_maxclients
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    valid = {
      protocol: Quake::Game::ProgsServices::PROTOCOL_VERSION,
      max_clients: Quake::Game::Engine::MAX_SCOREBOARD,
      gametype: Quake::Game::ProgsServices::GAME_COOP,
      level_name: "full scoreboard",
      model_precache: ["", "maps/e1m1.bsp"],
      sound_precache: [""]
    }

    engine.progs_serverinfo(valid)

    assert_equal Quake::Game::Engine::MAX_SCOREBOARD, engine.progs_scoreboard.length

    assert_raises(RuntimeError) { engine.progs_serverinfo(valid.merge(max_clients: 0)) }
    assert_raises(RuntimeError) do
      engine.progs_serverinfo(valid.merge(max_clients: Quake::Game::Engine::MAX_SCOREBOARD + 1))
    end
  end

  def test_connection_service_messages_reject_bad_protocol_and_old_signon
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    assert_raises(RuntimeError) { engine.progs_protocol_version(14, expected: 15) }
    engine.progs_signon(4)
    assert_raises(RuntimeError) { engine.progs_signon(4) }
  end

  def test_real_quakec_intermission_message_sets_hud_state
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.game_time = 12.5

    engine.server.vm.call("execute_changelevel")

    assert_in_delta 1.0, engine.server.vm.global("intermission_running")
    assert engine.hud_stats[:intermission]
    assert_equal :intermission, engine.hud_stats[:intermission_kind]
    assert_equal 12.5, engine.hud_stats[:completed_time]
  end

  def test_quakec_finale_message_sets_persistent_center_text
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.game_time = 20.0

    engine.progs_finale(:finale, "The end")
    engine.game_time = 99.0

    assert engine.hud_stats[:intermission]
    assert_equal :finale, engine.hud_stats[:intermission_kind]
    assert_equal 20.0, engine.hud_stats[:completed_time]
    assert_equal "The end", engine.active_centerprint
  end

  # IntermissionThink (client.qc) holds the level until time reaches
  # intermission_exittime -- time + 2 in single player -- and only then honours
  # the attack button. Tick counts are derived from that deadline rather than
  # hard-coded, since the engine defers the reload by a frame.
  def test_real_quakec_intermission_waits_for_exit_button_before_changelevel
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.server.vm.set_global("nextmap", engine.server.vm.intern("e1m2"))
    engine.server.vm.call("execute_changelevel")
    exittime = engine.server.vm.global("intermission_exittime")
    engine.set_attack(true)

    dt = 0.05
    engine.tick(dt) while engine.server.time + dt < exittime

    assert_equal "e1m1", engine.server.map_name, "changed level before intermission_exittime"
    assert engine.hud_stats[:intermission]
    assert_operator engine.server.time, :<, exittime

    10.times { engine.tick(dt) }

    assert_equal "e1m2", engine.server.map_name
    assert_equal "maps/e1m2.bsp", engine.dump_state[:map]
    refute engine.hud_stats[:intermission]
  end

  def test_armor_type_follows_the_quakec_item_bits
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    client.armorvalue = 100.0
    client.items = client.items.to_i | Quake::Game::Engine::ProgsHudState::IT_ARMOR2
    engine.tick(0.05)

    assert_equal 100, engine.player_stats.armor
    assert_equal 2, engine.player_stats.armor_type
  end

  # --- engine services --------------------------------------------------

  def test_bsp_model_bounds_reads_item_submodels
    engine = progs_engine
    mins, maxs = engine.bsp_model_bounds("maps/b_shell0.bsp")

    assert_equal 3, mins.length
    assert_equal 3, maxs.length
    maxs.each_with_index { |v, i| assert_operator v, :>, mins[i] }
    assert_nil engine.bsp_model_bounds("maps/does_not_exist.bsp")
  end

  def test_lightstyles_come_from_pf_lightstyle
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.set_lightstyle(3, "abcdefg")
    engine.progs_parse_lightstyle(4, "mmn")

    assert_equal "abcdefg", engine.send(:current_lightstyles)[3]
    assert_equal "mmn", engine.send(:current_lightstyles)[4]
    # out of range styles are ignored rather than corrupting the table
    engine.set_lightstyle(-1, "zz")
    engine.set_lightstyle(9999, "zz")
    assert_raises(RuntimeError) { engine.progs_parse_lightstyle(9999, "zz") }

    assert_equal "abcdefg", engine.send(:current_lightstyles)[3]
  end

  def test_centerprint_and_stuffcmd_reach_the_screen
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.progs_centerprint("Hello\nWorld")

    assert_equal "Hello\nWorld", engine.active_centerprint

    engine.progs_stuffcmd("bf\n")

    assert_includes engine.progs_stuffcmds, "bf"
    assert_operator engine.instance_variable_get(:@bonus_cshift_percent), :>, 0.0
  end

  def test_temp_entities_map_onto_the_existing_effects
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    engine.progs_temp_entity(Quake::Game::ProgsServices::TE_EXPLOSION, [1.0, 2.0, 3.0])

    refute_empty engine.instance_variable_get(:@temporary_dynamic_lights)

    engine.progs_temp_entity(Quake::Game::ProgsServices::TE_LIGHTNING2,
                             [1.0, 0.0, 0.0, 0.0, 100.0, 0.0, 0.0])
    beams = engine.instance_variable_get(:@temporary_beams)

    assert_equal 1, beams.length
    assert_equal "progs/bolt2.mdl", beams.first.model
    assert_equal 1, beams.first.entity
  end

  def test_ambient_sounds_and_static_entities_are_recorded
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")

    refute_empty engine.progs_ambient_sounds
    ambient = engine.progs_ambient_sounds.first
    assert_kind_of Quake::Math::Vec3, ambient[:origin]
    assert_kind_of Numeric, ambient[:volume]
    assert_kind_of Numeric, ambient[:attenuation]

    engine.add_static_entity(model: "progs/flame.mdl", frame: 0.0, colormap: 0.0,
                             skin: 0.0, origin: [1.0, 2.0, 3.0], angles: [0.0, 0.0, 0.0])

    assert_equal 1, engine.static_entities.length
    assert_equal "progs/flame.mdl", engine.static_entities.first[:model]

    engine.static_entities.clear
    Quake::Game::Engine::MAX_STATIC_ENTITIES.times { engine.add_static_entity({}) }

    assert_raises(RuntimeError) { engine.progs_parse_static_entity({}) }
  end

  def test_pf_changelevel_reloads_the_map_and_carries_the_spawn_parms
    engine = progs_engine
    engine.load_map("maps/e1m1.bsp")
    engine.progs_client_edict.ammo_shells = 42.0
    # PF_changelevel hands Services#changelevel a bare map name
    engine.send(:queue_changelevel, "e1m2")
    engine.tick(0.05)

    assert_equal "maps/e1m2.bsp", engine.dump_state[:map]
    assert_equal "e1m2", engine.server.map_name
    assert_equal "Castle of the Damned", engine.hud_stats[:level_name]
    # SetChangeParms carried the ammo across the level change
    assert_equal 42, engine.player_stats.ammo[:shells]
    assert_nil engine.instance_variable_get(:@pending_changelevel)
  end

  # --- the default engine must be untouched ------------------------------

  def test_default_engine_is_completely_unaffected
    engine = build_engine(progs: false)
    engine.load_map("maps/e1m1.bsp")

    refute_predicate engine, :progs?
    assert_nil engine.server
    assert_nil engine.client_move
    assert_kind_of Quake::Game::PlayerState, engine.player_state
    assert_kind_of Quake::Game::BrushEntities, engine.brush_game
    assert_kind_of Quake::Game::ItemPickups, engine.item_pickups
    assert_kind_of Quake::Physics::Player, engine.player
    assert(engine.entities.all? { |ent| ent.is_a?(Quake::Entity) })
    assert_same engine.player_state, engine.player_stats

    stats = engine.hud_stats

    assert_equal 0, stats[:monsters]
    assert_equal "the Slipgate Complex", stats[:level_name]

    before = engine.dump_state
    engine.tick(0.05)

    assert_equal 0.05, engine.game_time
    assert_equal before[:map], engine.dump_state[:map]
  end

  def test_default_engine_still_uses_the_legacy_lightstyle_table
    engine = build_engine(progs: false)
    engine.load_map("maps/e1m1.bsp")

    assert_equal Quake::Renderer::GLLightmap::MAX_LIGHTSTYLES,
                 engine.send(:current_lightstyles).length
    assert_nil engine.instance_variable_get(:@progs_lightstyles)
  end

  def test_queue_changelevel_still_takes_a_trigger_entity
    engine = build_engine(progs: false)
    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new("classname" => "trigger_changelevel", "map" => "e1m2")
    engine.send(:queue_changelevel, trigger)

    assert_equal "maps/e1m2.bsp", engine.instance_variable_get(:@pending_changelevel)
    assert trigger.instance_variable_get(:@touch_disabled)
  end

  private

  def progs_engine
    @engine = build_engine(progs: true)
  end

  def build_engine(progs:)
    @engine = Quake::Game::Engine.new(
      pak_path: PAK_PATH,
      window: FakeWindow.new,
      enable_sound: false,
      enable_render: false,
      progs: progs
    )
  end

  def fake_vis_level
    Quake::Bsp::Level.new(
      vertices: [], edges: [], faces: [], surfedges: [],
      planes: [
        Quake::Bsp::Plane.new(
          normal: Quake::Math::Vec3.new(1.0, 0.0, 0.0),
          dist: 0.0,
          type: 0
        )
      ],
      nodes: [
        Quake::Bsp::Node.new(
          plane_index: 0,
          children: [-2, -3],
          mins: nil,
          maxs: nil,
          first_face: 0,
          num_faces: 0
        )
      ],
      leafs: [
        Quake::Bsp::Leaf.new(
          contents: Quake::Server::CONTENTS_SOLID,
          vis_offset: -1,
          mins: nil,
          maxs: nil,
          first_marksurface: 0,
          num_marksurfaces: 0,
          ambient_levels: []
        ),
        Quake::Bsp::Leaf.new(
          contents: Quake::Server::CONTENTS_EMPTY,
          vis_offset: 0,
          mins: nil,
          maxs: nil,
          first_marksurface: 0,
          num_marksurfaces: 0,
          ambient_levels: []
        ),
        Quake::Bsp::Leaf.new(
          contents: Quake::Server::CONTENTS_EMPTY,
          vis_offset: 1,
          mins: nil,
          maxs: nil,
          first_marksurface: 0,
          num_marksurfaces: 0,
          ambient_levels: []
        )
      ],
      clipnodes: [], texinfo: [], models: [], marksurfaces: [],
      entities: "", visibility: "\x01\x02".b, lighting: "", textures: []
    )
  end

  class FakeWindow
    attr_reader :width, :height

    def initialize
      @width = 320
      @height = 200
    end

    def aspect_ratio = @width.to_f / @height
  end
end
