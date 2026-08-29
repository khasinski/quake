# frozen_string_literal: true

require "sdl2"
require_relative "../test_helper"
require "quake/game/engine"

class ProgsModeTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
  end

  def build_engine
    Quake::Game::Engine.new(
      pak_path: PAK_PATH, window: nil, window_visible: false,
      enable_sound: false, enable_render: false, progs: true
    )
  end

  def test_load_map_spawns_e1m1_through_real_progs_dat
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")

    assert engine.progs?
    assert_operator engine.server.edicts.num_edicts, :>, 150
    assert_equal 23, engine.send(:hud_stats)[:total_monsters]
    assert_equal 6, engine.send(:hud_stats)[:total_secrets]
    assert_includes engine.entities.map(&:classname), "monster_army"
    assert_equal "progs/v_shot.mdl", engine.send(:progs_weapon_model)
  ensure
    engine&.shutdown
  end

  def test_tick_advances_the_quakec_server_and_syncs_the_camera
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")
    client = engine.progs_client_edict
    client.v_angle = [12.0, 34.0, 0.0]
    client.punchangle = [1.0, 2.0, 3.0]
    before = engine.server.time

    engine.tick(0.05)

    assert_in_delta before + 0.05, engine.server.time
    assert_in_delta 0.05, engine.game_time
    client = engine.progs_client_edict
    assert_in_delta client.v_angle[0] + client.punchangle[0], engine.camera.pitch
    assert_in_delta client.v_angle[1] + client.punchangle[1], engine.camera.yaw
    assert_in_delta client.angles[2] + client.punchangle[2], engine.camera.roll
  ensure
    engine&.shutdown
  end

  def test_usercmd_matches_quake_key_fields_and_clears_impulse_after_clientthink
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")
    engine.player.instance_variable_set(:@yaw, 90.0)
    engine.player.instance_variable_set(:@pitch, 5.0)
    engine.set_key(SDL::SCANCODE_W, true)
    engine.set_key(SDL::SCANCODE_D, true)
    engine.set_key(SDL::SCANCODE_SPACE, true)
    engine.set_attack(true)
    engine.queue_impulse(2)

    cmd = engine.send(:progs_usercmd)
    assert_in_delta Quake::Physics::Player::FORWARD_SPEED, cmd.forwardmove
    assert_in_delta Quake::Physics::Player::SIDE_SPEED, cmd.sidemove
    assert_in_delta Quake::Physics::Player::UP_SPEED, cmd.upmove
    assert_equal [5.0, 90.0, 0.0], cmd.viewangles
    assert_equal 2, cmd.impulse
    assert_equal Quake::Server::ClientMove::BUTTON_ATTACK | Quake::Server::ClientMove::BUTTON_JUMP,
                 cmd.buttons

    engine.tick(0.0)
    assert_equal 0, engine.send(:progs_usercmd).impulse
  ensure
    engine&.shutdown
  end

  def test_lightning_temp_entities_use_the_finish_point_for_effects
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")
    beams = []
    engine.stub(:spawn_temp_lightning_beam, proc { |beam| beams << beam }) do
      engine.progs_temp_entity(
        Quake::Game::ProgsServices::TE_LIGHTNING2,
        [7, 1.0, 2.0, 3.0, 40.0, 50.0, 60.0]
      )
    end

    assert_equal 1, beams.length
    assert_equal 7, beams.first[:entity]
    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), beams.first[:start]
    assert_equal Quake::Math::Vec3.new(40.0, 50.0, 60.0), beams.first[:finish]
    assert_equal Quake::Math::Vec3.new(40.0, 50.0, 60.0),
                 engine.send(:progs_temp_entity_origin, Quake::Game::ProgsServices::TE_LIGHTNING2,
                             [7, 1.0, 2.0, 3.0, 40.0, 50.0, 60.0])
  ensure
    engine&.shutdown
  end

  def test_colormapped_explosion_temp_entity_uses_the_extra_color_bytes
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")
    calls = []
    engine.stub(:spawn_temp_color_mapped_explosion,
                proc { |origin, color_start:, color_length:|
                  calls << [origin, color_start, color_length]
                }) do
      engine.progs_temp_entity(Quake::Game::ProgsServices::TE_EXPLOSION2,
                               [1.0, 2.0, 3.0, 225, 8])
    end

    assert_equal [[Quake::Math::Vec3.new(1.0, 2.0, 3.0), 225, 8]], calls
  ensure
    engine&.shutdown
  end

  def test_beam_temp_entity_uses_the_finish_point_and_beam_model
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")
    beams = []
    engine.stub(:spawn_temp_lightning_beam, proc { |beam| beams << beam }) do
      engine.progs_temp_entity(Quake::Game::ProgsServices::TE_BEAM,
                               [9, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0])
    end

    assert_equal 1, beams.length
    assert_equal 9, beams.first[:entity]
    assert_equal "progs/beam.mdl", beams.first[:model]
    assert_equal Quake::Math::Vec3.new(4.0, 5.0, 6.0),
                 engine.send(:progs_temp_entity_origin, Quake::Game::ProgsServices::TE_BEAM,
                             [9, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0])
  ensure
    engine&.shutdown
  end

  def test_entity_view_reads_live_edict_fields
    engine = build_engine
    engine.load_map("maps/e1m1.bsp")
    view = engine.entities.find { |ent| ent.classname == "monster_army" }
    refute_nil view
    edict = view.edict

    edict.origin = [1.0, 2.0, 3.0]
    edict.angles = [4.0, 5.0, 6.0]

    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), view.position
    assert_equal Quake::Math::Vec3.new(4.0, 5.0, 6.0), view.angles
    assert_equal view.model, view["model"]
    refute view.removed?

    edict.modelindex = 0.0
    assert view.removed?
  ensure
    engine&.shutdown
  end
end
