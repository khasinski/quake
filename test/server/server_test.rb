# frozen_string_literal: true

require_relative "../test_helper"
require "quake/server/server"

# End-to-end: run the real id1 progs.dat against a real BSP.
class ServerTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")
  SHAREWARE_MAP_STATS = {
    "start" => [0, 0],
    "e1m1" => [23, 6],
    "e1m2" => [24, 3],
    "e1m3" => [47, 3],
    "e1m4" => [42, 3],
    "e1m5" => [39, 5],
    "e1m6" => [24, 4],
    "e1m7" => [21, 0],
    "e1m8" => [28, 2]
  }.freeze

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
    @pak = Quake::Pak::Reader.new(PAK_PATH)
    @program = Quake::Progs::Program.new(@pak.read("progs.dat"))
    @level = Quake::Bsp::Reader.new(@pak.read("maps/e1m1.bsp")).parse
    @services = RecordingServices.new(@pak)
    @server = Quake::Server::Server.new(program: @program, services: @services)
  end

  def teardown
    @pak&.close
  end

  # Collects what the QuakeC program asks the engine to do, and answers the
  # model bounds question from the real .mdl/.bsp assets.
  class RecordingServices < Quake::Server::Services
    attr_reader :sounds, :prints, :messages, :particles, :lightstyles, :statics, :changelevels

    def initialize(pak)
      super()
      @pak = pak
      @sounds = []
      @prints = []
      @messages = []
      @particles = []
      @lightstyles = {}
      @statics = []
      @changelevels = []
      @bounds = {}
    end

    # Only b_*.bsp item models need a lookup; the server handles brush
    # submodels and alias models itself.
    def model_bounds(name)
      return nil unless name.end_with?(".bsp")

      @bounds.fetch(name) do
        @bounds[name] = begin
          sub = Quake::Bsp::Reader.new(@pak.read(name)).parse.models[0]
          [[sub.mins.x, sub.mins.y, sub.mins.z], [sub.maxs.x, sub.maxs.y, sub.maxs.z]]
        rescue StandardError
          nil
        end
      end
    end

    def start_sound(edict, channel, sample, volume, attenuation)
      @sounds << [edict.num, channel, sample, volume, attenuation]
    end

    def print(kind, text, _client) = @prints << [kind, text]
    def particle(origin, dir, color, count) = @particles << [origin, dir, color, count]
    def lightstyle(index, value) = @lightstyles[index] = value
    def make_static(snapshot) = @statics << snapshot
    def changelevel(map_name) = @changelevels << map_name
    def write_message(dest, kind, value, entity) = @messages << [dest, kind, value, entity&.num]
  end

  def spawn
    @server.spawn_server("e1m1", @level)
  end

  def test_spawns_every_entity_in_the_map
    spawn
    assert_operator @server.edicts.num_edicts, :>, 150
    classnames = @server.edicts.each_active.map { |ed| @server.vm.string(ed.classname) }
    assert_includes classnames, "worldspawn"
    assert_includes classnames, "info_player_start"
    # doors.qc renames func_door to "door" in its spawn function.
    assert_includes classnames, "door"
    assert_includes classnames, "trigger_changelevel"
  end

  def test_monsters_are_spawned_by_progs
    spawn
    monsters = @server.edicts.each_active.select do |ed|
      @server.vm.string(ed.classname).start_with?("monster_")
    end
    refute_empty monsters, "e1m1 should spawn monsters through progs.dat"
    monsters.each do |monster|
      assert_operator monster.health, :>, 0
      assert_equal Quake::Server::MOVETYPE_STEP.to_f, monster.movetype
      refute_equal 0.0, monster.modelindex
    end
  end

  def test_worldspawn_precaches_and_counts
    spawn
    assert_includes @server.model_precache, "progs/player.mdl"
    assert_includes @server.sound_precache, "player/death1.wav"
    assert_operator @server.vm.global("total_monsters"), :>, 0
    assert_operator @server.vm.global("total_secrets"), :>=, 0
    assert_equal "e1m1", @server.vm.string(@server.vm.global("mapname"))
  end

  def test_shareware_maps_spawn_through_the_real_quakec_program
    SHAREWARE_MAP_STATS.each do |map_name, (monsters, secrets)|
      services = RecordingServices.new(@pak)
      server = Quake::Server::Server.new(program: @program, services: services)
      level = Quake::Bsp::Reader.new(@pak.read("maps/#{map_name}.bsp")).parse

      server.spawn_server(map_name, level)

      assert server.active?, "#{map_name} should activate"
      assert_operator server.edicts.num_edicts, :>, 1, "#{map_name} should spawn edicts"
      assert_equal monsters, server.vm.global("total_monsters").to_i, "#{map_name} monster count"
      assert_equal secrets, server.vm.global("total_secrets").to_i, "#{map_name} secret count"
      assert_equal map_name, server.vm.string(server.vm.global("mapname"))
      assert_equal "maps/#{map_name}.bsp", server.vm.string(server.edicts.world.model)
    end
  end

  def test_world_edict_is_the_bsp
    spawn
    world = @server.edicts.world
    assert_equal 1.0, world.modelindex
    assert_equal Quake::Server::SOLID_BSP.to_f, world.solid
    assert_equal "maps/e1m1.bsp", @server.vm.string(world.model)
  end

  def test_skill_and_deathmatch_inhibit_entities
    @server.cvar_set("deathmatch", 1)
    spawn
    assert_operator @server.inhibited, :>, 0
  end

  def test_client_connect_prepares_slot_without_spawning
    spawn
    client = @server.connect_client(0, name: "tester")

    assert client.active
    refute client.spawned
    assert_equal "tester", client.name
    assert_equal Quake::Server::NUM_SPAWN_PARMS, client.spawn_parms.length
  end

  def test_client_name_and_color_match_quake_host_commands
    spawn
    client = @server.connect_client(0)

    @server.set_client_name(0, "sixteen-char-name")
    @server.set_client_colors(0, 14, 31)

    assert_equal "sixteen-char-na", client.name
    assert_equal 0xdd, client.colors
    assert_equal "sixteen-char-na", @server.vm.string(client.edict.netname)
    assert_equal 14.0, client.edict.team
  end

  def test_spawn_client_runs_quakec_entrance_scripts
    spawn
    client = @server.connect_client(0, name: "tester")
    @server.spawn_client(0)
    player = client.edict

    assert_equal 100.0, player.health
    assert_operator player.items.to_i, :>, 0
    assert_equal "player", @server.vm.string(player.classname)
    assert_equal "tester", @server.vm.string(player.netname)
    assert_equal 1.0, player.colormap
    assert_equal 1.0, player.team
    refute_equal 0.0, player.modelindex
    refute client.spawned

    @server.begin_client(0)

    assert client.spawned
  end

  def test_running_frames_advances_time_and_runs_thinks
    spawn
    start = @server.time
    30.times { @server.run_frame(1.0 / 20.0) }
    assert_in_delta start + 1.5, @server.time, 1e-6
  end

  def test_monsters_animate_over_time
    spawn
    @server.connect_client(0)
    @server.spawn_client(0)
    @server.begin_client(0)
    monster = @server.edicts.each_active.find do |ed|
      @server.vm.string(ed.classname).start_with?("monster_")
    end
    frames = []
    60.times do
      @server.run_frame(1.0 / 20.0)
      frames << monster.frame
    end
    assert_operator frames.uniq.length, :>, 1, "monster should animate through its stand frames"
  end

  def test_door_opens_when_used_through_progs
    spawn
    door = @server.edicts.each_active.find { |ed| @server.vm.string(ed.classname) == "door" }
    skip "no door in e1m1" unless door

    before = door.origin.dup
    @server.vm.call(door.use.to_i, self_edict: door, other_edict: @server.edicts.world) if door.use.to_i.positive?
    20.times { @server.run_frame(1.0 / 20.0) }
    refute_equal before, door.origin
  end
end
