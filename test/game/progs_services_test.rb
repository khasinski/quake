# frozen_string_literal: true

require_relative "../test_helper"
require "quake/progs/edicts"
require "quake/game/progs_services"

class ProgsServicesTest < Minitest::Test
  class FakeMixer
    attr_reader :played

    def initialize(loaded: true)
      @loaded = loaded
      @played = []
    end

    def loaded?
      @loaded
    end

    def play(sample, volume:)
      @played << [sample, volume]
    end
  end

  class FakeParticles
    attr_reader :effects

    def initialize
      @effects = []
    end

    def run_particle_effect(origin, color:, count:, dir:)
      @effects << [origin, color, count, dir]
    end
  end

  class FakeEngine
    attr_reader :sound_mixer, :particles, :temp_entities, :finales, :stuffcmds,
                :centerprints, :sprints, :lightstyles, :statics, :intermissions,
                :changelevels, :ambient_sounds, :sounds, :stopped_sounds,
                :stats, :score_updates, :pauses, :angles, :viewentities, :damages,
                :clientdata_packets, :protocol_versions, :server_times, :signons,
                :disconnects, :serverinfos, :server, :baselines, :entity_updates

    def initialize
      @sound_mixer = FakeMixer.new
      @particles = FakeParticles.new
      @server = Struct.new(:sound_precache, :model_precache).new(
        ["", "ambience/water1.wav"],
        ["", "maps/e1m1.bsp", "*1", "progs/flame.mdl"]
      )
      @temp_entities = []
      @finales = []
      @stuffcmds = []
      @centerprints = []
      @sprints = []
      @lightstyles = []
      @statics = []
      @ambient_sounds = []
      @sounds = []
      @stopped_sounds = []
      @stats = []
      @score_updates = []
      @pauses = []
      @angles = []
      @viewentities = []
      @damages = []
      @clientdata_packets = []
      @protocol_versions = []
      @server_times = []
      @signons = []
      @disconnects = 0
      @serverinfos = []
      @intermissions = 0
      @changelevels = []
      @baselines = {}
      @entity_updates = {}
      @signon = 0
    end

    def bsp_model_bounds(name)
      name == "maps/b_bh10.bsp" ? [[-8.0, -8.0, 0.0], [8.0, 8.0, 32.0]] : nil
    end

    def preload_progs_model(name); end

    def register_ambient_sound(sample, volume, origin: nil, attenuation: nil)
      @ambient_sounds << { sample: sample, volume: volume, origin: origin, attenuation: attenuation }
    end

    def progs_start_sound(entity, channel, sample, origin:, volume:, attenuation:)
      @sounds << { entity: entity, channel: channel, sample: sample, origin: origin,
                   volume: volume, attenuation: attenuation }
      @sound_mixer.play(sample, volume: volume.to_i.clamp(0, 255))
    end

    def progs_stop_sound(entity, channel) = @stopped_sounds << [entity, channel]

    def progs_update_stat(index, value)
      index = index.to_i
      raise "svc_updatestat: #{index} is invalid" if index.negative? || index >= 32

      @stats << [:update, index, value]
    end

    def progs_update_score_name(slot, name) = @score_updates << [:name, slot, name]

    def progs_update_score_frags(slot, frags) = @score_updates << [:frags, slot, frags]

    def progs_update_score_colors(slot, colors) = @score_updates << [:colors, slot, colors]

    def progs_increment_stat(kind) = @stats << [:increment, kind]

    def progs_setpause(value) = @pauses << value

    def progs_setangle(angles) = @angles << angles

    def progs_setview(entity) = @viewentities << entity

    def progs_damage(armor, blood, from) = @damages << [armor, blood, from]

    def progs_clientdata(data) = @clientdata_packets << data

    def progs_protocol_version(version, expected:) = @protocol_versions << [version, expected]

    def progs_server_time(time) = @server_times << time

    def progs_signon(value = nil)
      return @signon if value.nil?

      @signon = value.to_i
      @signons << @signon
    end

    def progs_disconnect = @disconnects += 1

    def progs_serverinfo(info) = @serverinfos << info

    def progs_sound_precache = @server.sound_precache

    def progs_model_precache = @server.model_precache

    def progs_sell_screen = @stuffcmds << "help"

    def progs_centerprint(text) = @centerprints << text

    def sprint(text) = @sprints << text

    def progs_stuffcmd(text) = @stuffcmds << text

    def set_lightstyle(index, value) = @lightstyles << [index, value]

    def progs_parse_lightstyle(index, value)
      index = index.to_i
      raise "svc_lightstyle > MAX_LIGHTSTYLES" if index.negative? || index >= 64

      set_lightstyle(index, value)
    end

    def progs_changelevel(map_name) = @changelevels << map_name

    def add_static_entity(snapshot) = @statics << snapshot

    def progs_parse_static_entity(snapshot)
      raise "Too many static entities" if @statics.length >= 128

      add_static_entity(snapshot)
    end

    def progs_spawn_baseline(entity, snapshot)
      entity = entity.to_i
      raise "CL_EntityNum: #{entity} is an invalid number" if entity >= Quake::Progs::Edicts::MAX_EDICTS

      @baselines[entity.to_i] = snapshot
      @statics << [:baseline, entity, snapshot]
    end

    def progs_baselines = @baselines

    def progs_entity_update(entity, update) = @entity_updates[entity.to_i] = update

    def progs_temp_entity(type, args) = @temp_entities << [type, args]

    def progs_intermission = @intermissions += 1

    def progs_finale(kind, text) = @finales << [kind, text]
  end

  def setup
    @engine = FakeEngine.new
    @services = Quake::Game::ProgsServices.new(@engine)
  end

  def test_start_sound_uses_protocol_volume_byte_without_rescaling
    edict = Struct.new(:num, :origin, :mins, :maxs).new(7, [10.0, 20.0, 30.0],
                                                        [-16.0, -16.0, -24.0],
                                                        [16.0, 16.0, 32.0])
    @services.start_sound(edict, 1, "weapons/rocket1i.wav", 128, 1.0)

    assert_equal [["weapons/rocket1i.wav", 128]], @engine.sound_mixer.played
    assert_equal 7, @engine.sounds.first[:entity]
    assert_equal 1, @engine.sounds.first[:channel]
    assert_in_delta 34.0, @engine.sounds.first[:origin].z

    @services.start_sound(nil, 1, "weapons/rocket1i.wav", 999, 1.0)
    assert_equal ["weapons/rocket1i.wav", 255], @engine.sound_mixer.played.last
  end

  def test_message_stream_handles_nop_and_disconnect
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_NOP, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_DISCONNECT, nil)

    assert_equal 1, @engine.disconnects
  end

  def test_message_stream_reassembles_version_time_and_signon
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_VERSION, nil)
    @services.write_message(0, :long, Quake::Game::ProgsServices::PROTOCOL_VERSION, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_TIME, nil)
    @services.write_message(0, :float, 12.5, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SIGNONNUM, nil)
    @services.write_message(0, :byte, 2, nil)

    assert_equal [[15, 15]], @engine.protocol_versions
    assert_equal [12.5], @engine.server_times
    assert_equal [2], @engine.signons
  end

  def test_message_stream_reassembles_serverinfo
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SERVERINFO, nil)
    @services.write_message(0, :long, Quake::Game::ProgsServices::PROTOCOL_VERSION, nil)
    @services.write_message(0, :byte, 2, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::GAME_COOP, nil)
    @services.write_message(0, :string, "the Slipgate Complex", nil)
    @services.write_message(0, :string, "maps/e1m1.bsp", nil)
    @services.write_message(0, :string, "progs/player.mdl", nil)
    @services.write_message(0, :string, "", nil)
    @services.write_message(0, :string, "weapons/rocket1i.wav", nil)
    @services.write_message(0, :string, "ambience/water1.wav", nil)
    @services.write_message(0, :string, "", nil)

    info = @engine.serverinfos.first
    assert_equal 15, info[:protocol]
    assert_equal 2, info[:max_clients]
    assert_equal Quake::Game::ProgsServices::GAME_COOP, info[:gametype]
    assert_equal "the Slipgate Complex", info[:level_name]
    assert_equal ["", "maps/e1m1.bsp", "progs/player.mdl"], info[:model_precache]
    assert_equal ["", "weapons/rocket1i.wav", "ambience/water1.wav"], info[:sound_precache]
  end

  def test_message_stream_rejects_too_many_serverinfo_models
    start_serverinfo

    255.times do |index|
      @services.write_message(0, :string, "progs/model#{index}.mdl", nil)
    end

    assert_raises(RuntimeError) do
      @services.write_message(0, :string, "progs/overflow.mdl", nil)
    end
  end

  def test_message_stream_rejects_too_many_serverinfo_sounds
    start_serverinfo
    @services.write_message(0, :string, "", nil)

    255.times do |index|
      @services.write_message(0, :string, "sound/#{index}.wav", nil)
    end

    assert_raises(RuntimeError) do
      @services.write_message(0, :string, "sound/overflow.wav", nil)
    end
  end

  def test_message_stream_reassembles_full_clientdata_packet
    bits = Quake::Game::ProgsServices::SU_VIEWHEIGHT |
           Quake::Game::ProgsServices::SU_IDEALPITCH |
           Quake::Game::ProgsServices::SU_PUNCH1 |
           (Quake::Game::ProgsServices::SU_PUNCH1 << 2) |
           Quake::Game::ProgsServices::SU_VELOCITY1 |
           (Quake::Game::ProgsServices::SU_VELOCITY1 << 1) |
           Quake::Game::ProgsServices::SU_ONGROUND |
           Quake::Game::ProgsServices::SU_INWATER |
           Quake::Game::ProgsServices::SU_WEAPONFRAME |
           Quake::Game::ProgsServices::SU_ARMOR |
           Quake::Game::ProgsServices::SU_WEAPON
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_CLIENTDATA, nil)
    @services.write_message(0, :short, bits, nil)
    [18, -3, 4, 2, 7, -5, 0x4001, 6, 37, 2, 88, 5, 30, 11, 7, 9, 0x40].each do |value|
      @services.write_message(0, :long, value, nil)
    end

    data = @engine.clientdata_packets.first
    assert_equal 18, data[:viewheight]
    assert_equal(-3, data[:idealpitch])
    assert_equal [4, 0, -5], data[:punchangle]
    assert_equal [32, 112, 0], data[:velocity]
    assert_equal 0x4001, data[:items]
    assert data[:onground]
    assert data[:inwater]
    assert_equal 6, data[:weaponframe]
    assert_equal 37, data[:armor]
    assert_equal 2, data[:weapon_model_index]
    assert_equal 88, data[:health]
    assert_equal 5, data[:currentammo]
    assert_equal({ shells: 30, nails: 11, rockets: 7, cells: 9 }, data[:ammo])
    assert_equal 0x40, data[:activeweapon]
  end

  def test_message_stream_reassembles_default_clientdata_packet
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_CLIENTDATA, nil)
    @services.write_message(0, :short, 0, nil)
    [0x1001, 50, 3, 4, 5, 6, 7, 1].each do |value|
      @services.write_message(0, :long, value, nil)
    end

    data = @engine.clientdata_packets.first
    assert_equal 22, data[:viewheight]
    assert_equal 0, data[:idealpitch]
    assert_equal [0, 0, 0], data[:punchangle]
    assert_equal [0, 0, 0], data[:velocity]
    refute data[:onground]
    refute data[:inwater]
    assert_equal 0, data[:weaponframe]
    assert_equal 0, data[:armor]
    assert_equal 0, data[:weapon_model_index]
    assert_equal 50, data[:health]
    assert_equal 1, data[:activeweapon]
  end

  def test_message_stream_reassembles_start_and_stop_sound_packets
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SOUND, nil)
    @services.write_message(0, :byte,
                            Quake::Game::ProgsServices::SND_VOLUME |
                            Quake::Game::ProgsServices::SND_ATTENUATION, nil)
    @services.write_message(0, :byte, 128, nil)
    @services.write_message(0, :byte, 32, nil)
    @services.write_message(0, :short, (5 << 3) | 2, nil)
    @services.write_message(0, :byte, 1, nil)
    @services.write_message(0, :coord, 11.0, nil)
    @services.write_message(0, :coord, 12.0, nil)
    @services.write_message(0, :coord, 13.0, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_STOPSOUND, nil)
    @services.write_message(0, :short, (5 << 3) | 2, nil)

    sound = @engine.sounds.first
    assert_equal 5, sound[:entity]
    assert_equal 2, sound[:channel]
    assert_equal "ambience/water1.wav", sound[:sample]
    assert_equal 128, sound[:volume]
    assert_in_delta 0.5, sound[:attenuation]
    assert_in_delta 11.0, sound[:origin].x
    assert_equal [[5, 2]], @engine.stopped_sounds
  end

  def test_message_stream_uses_default_sound_volume_and_attenuation
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SOUND, nil)
    @services.write_message(0, :byte, 0, nil)
    @services.write_message(0, :short, 8, nil)
    @services.write_message(0, :byte, 1, nil)
    @services.write_message(0, :coord, 1.0, nil)
    @services.write_message(0, :coord, 2.0, nil)
    @services.write_message(0, :coord, 3.0, nil)

    sound = @engine.sounds.first
    assert_equal 1, sound[:entity]
    assert_equal 0, sound[:channel]
    assert_equal 255, sound[:volume]
    assert_equal 1.0, sound[:attenuation]
  end

  def test_message_stream_rejects_start_sound_entity_past_max_edicts
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SOUND, nil)
    @services.write_message(0, :byte, 0, nil)
    @services.write_message(0, :short, (Quake::Progs::Edicts::MAX_EDICTS + 1) << 3, nil)
    @services.write_message(0, :byte, 1, nil)
    @services.write_message(0, :coord, 1.0, nil)
    @services.write_message(0, :coord, 2.0, nil)

    assert_raises(RuntimeError) do
      @services.write_message(0, :coord, 3.0, nil)
    end
  end

  def test_message_stream_reassembles_a_three_coord_temp_entity
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_TEMP_ENTITY, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::TE_EXPLOSION, nil)
    @services.write_message(0, :coord, 10.0, nil)
    @services.write_message(0, :coord, 20.0, nil)
    assert_empty @engine.temp_entities

    @services.write_message(0, :coord, 30.0, nil)

    assert_equal [[Quake::Game::ProgsServices::TE_EXPLOSION, [10.0, 20.0, 30.0]]],
                 @engine.temp_entities
  end

  def test_message_stream_reassembles_a_lightning_temp_entity
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_TEMP_ENTITY, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::TE_LIGHTNING2, nil)
    [7, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0].each do |value|
      @services.write_message(0, :coord, value, nil)
    end

    assert_equal [[Quake::Game::ProgsServices::TE_LIGHTNING2, [7, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0]]],
                 @engine.temp_entities
  end

  def test_message_stream_reassembles_a_colormapped_explosion_temp_entity
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_TEMP_ENTITY, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::TE_EXPLOSION2, nil)
    [1.0, 2.0, 3.0, 225, 8].each do |value|
      @services.write_message(0, :coord, value, nil)
    end

    assert_equal [[Quake::Game::ProgsServices::TE_EXPLOSION2, [1.0, 2.0, 3.0, 225, 8]]],
                 @engine.temp_entities
  end

  def test_message_stream_handles_intermission_immediately
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_INTERMISSION, nil)

    assert_equal 1, @engine.intermissions
  end

  def test_message_stream_handles_stat_and_zero_arg_client_messages
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_UPDATESTAT, nil)
    @services.write_message(0, :byte, 12, nil)
    @services.write_message(0, :long, 23, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_KILLEDMONSTER, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_FOUNDSECRET, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SELLSCREEN, nil)

    assert_equal [[:update, 12, 23], [:increment, :monsters], [:increment, :secrets]], @engine.stats
    assert_equal ["help"], @engine.stuffcmds
  end

  def test_message_stream_rejects_invalid_stat_index
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_UPDATESTAT, nil)
    @services.write_message(0, :byte, 32, nil)

    assert_raises(RuntimeError) do
      @services.write_message(0, :long, 1, nil)
    end
  end

  def test_message_stream_reassembles_print_stufftext_setangle_and_pause
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_PRINT, nil)
    @services.write_message(0, :string, "hello\n", nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_STUFFTEXT, nil)
    @services.write_message(0, :string, "bf\n", nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SETANGLE, nil)
    @services.write_message(0, :angle, 1.0, nil)
    @services.write_message(0, :angle, 90.0, nil)
    @services.write_message(0, :angle, 0.0, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SETPAUSE, nil)
    @services.write_message(0, :byte, 1, nil)

    assert_equal ["hello\n"], @engine.sprints
    assert_equal ["bf\n"], @engine.stuffcmds
    assert_equal [[1.0, 90.0, 0.0]], @engine.angles
    assert_equal [1], @engine.pauses
  end

  def test_message_stream_reassembles_setview_and_lightstyle
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SETVIEW, nil)
    @services.write_message(0, :short, 1, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_LIGHTSTYLE, nil)
    @services.write_message(0, :byte, 3, nil)
    @services.write_message(0, :string, "mmnmmommommnonmmonqnmmo", nil)

    assert_equal [1], @engine.viewentities
    assert_equal [[3, "mmnmmommommnonmmonqnmmo"]], @engine.lightstyles
  end

  def test_message_stream_rejects_invalid_lightstyle_index
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_LIGHTSTYLE, nil)
    @services.write_message(0, :byte, 64, nil)

    assert_raises(RuntimeError) do
      @services.write_message(0, :string, "m", nil)
    end
  end

  def test_message_stream_reassembles_scoreboard_updates
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_UPDATENAME, nil)
    @services.write_message(0, :byte, 0, nil)
    @services.write_message(0, :string, "player", nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_UPDATEFRAGS, nil)
    @services.write_message(0, :byte, 0, nil)
    @services.write_message(0, :short, 12, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_UPDATECOLORS, nil)
    @services.write_message(0, :byte, 0, nil)
    @services.write_message(0, :byte, 0xe3, nil)

    assert_equal [[:name, 0, "player"], [:frags, 0, 12], [:colors, 0, 0xe3]],
                 @engine.score_updates
  end

  def test_message_stream_reassembles_particle_effect
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_PARTICLE, nil)
    [1.0, 2.0, 3.0].each { |value| @services.write_message(0, :coord, value, nil) }
    [16, -32, 8].each { |value| @services.write_message(0, :char, value, nil) }
    @services.write_message(0, :byte, 255, nil)
    @services.write_message(0, :byte, 73, nil)

    origin, color, count, dir = @engine.particles.effects.first
    assert_in_delta 1.0, origin.x
    assert_in_delta 2.0, origin.y
    assert_in_delta 3.0, origin.z
    assert_equal 73, color
    assert_equal 1024, count
    assert_in_delta 1.0, dir.x
    assert_in_delta(-2.0, dir.y)
    assert_in_delta 0.5, dir.z
  end

  def test_message_stream_reassembles_damage
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_DAMAGE, nil)
    @services.write_message(0, :byte, 7, nil)
    @services.write_message(0, :byte, 13, nil)
    [4.0, 5.0, 6.0].each { |value| @services.write_message(0, :coord, value, nil) }

    armor, blood, from = @engine.damages.first
    assert_equal 7, armor
    assert_equal 13, blood
    assert_in_delta 4.0, from.x
    assert_in_delta 5.0, from.y
    assert_in_delta 6.0, from.z
  end

  def test_message_stream_reassembles_spawnstatic_baseline
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SPAWNSTATIC, nil)
    [3, 2, 0, 1, 10.0, 0.0, 20.0, 90.0, 30.0, 0.0].each do |value|
      @services.write_message(0, :coord, value, nil)
    end

    snapshot = @engine.statics.first
    assert_equal "progs/flame.mdl", snapshot[:model]
    assert_equal 3, snapshot[:modelindex]
    assert_equal 2, snapshot[:frame]
    assert_equal 1, snapshot[:skin]
    assert_equal [10.0, 20.0, 30.0], snapshot[:origin]
    assert_equal [0.0, 90.0, 0.0], snapshot[:angles]
  end

  def test_message_stream_rejects_too_many_static_entities
    128.times { @engine.add_static_entity({}) }
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SPAWNSTATIC, nil)
    [3, 2, 0, 1, 10.0, 0.0, 20.0, 90.0, 30.0, 0.0].each_with_index do |value, index|
      if index == 9
        assert_raises(RuntimeError) { @services.write_message(0, :coord, value, nil) }
      else
        @services.write_message(0, :coord, value, nil)
      end
    end
  end

  def test_message_stream_reassembles_entity_baseline
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SPAWNBASELINE, nil)
    [5, 2, 1, 5, 0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0].each do |value|
      @services.write_message(0, :coord, value, nil)
    end

    tag, entity, snapshot = @engine.statics.first
    assert_equal :baseline, tag
    assert_equal 5, entity
    assert_equal "*1", snapshot[:model]
    assert_equal 2, snapshot[:modelindex]
    assert_equal 1, snapshot[:frame]
    assert_equal 5, snapshot[:colormap]
    assert_equal [1.0, 3.0, 5.0], snapshot[:origin]
    assert_equal [2.0, 4.0, 6.0], snapshot[:angles]
  end

  def test_message_stream_rejects_invalid_baseline_entity_number
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SPAWNBASELINE, nil)
    @services.write_message(0, :short, Quake::Progs::Edicts::MAX_EDICTS, nil)
    [2, 1, 5, 0, 1.0, 2.0, 3.0, 4.0, 5.0].each do |value|
      @services.write_message(0, :coord, value, nil)
    end

    assert_raises(RuntimeError) do
      @services.write_message(0, :coord, 6.0, nil)
    end
  end

  def test_message_stream_reassembles_short_entity_update_from_baseline
    @engine.progs_baselines[5] = {
      model: "progs/flame.mdl",
      modelindex: 3,
      frame: 1,
      colormap: 0,
      skin: 2,
      effects: 0,
      origin: [10.0, 20.0, 30.0],
      angles: [0.0, 90.0, 0.0]
    }
    bits = Quake::Game::ProgsServices::U_FRAME |
           Quake::Game::ProgsServices::U_ORIGIN1 |
           Quake::Game::ProgsServices::U_ANGLE2

    @services.write_message(0, :byte, bits | Quake::Game::ProgsServices::U_SIGNAL, nil)
    @services.write_message(0, :byte, 5, nil)
    @services.write_message(0, :byte, 7, nil)
    @services.write_message(0, :coord, 11.0, nil)
    @services.write_message(0, :angle, 180.0, nil)

    update = @engine.entity_updates[5]
    assert_equal 5, update[:entity]
    assert_equal "progs/flame.mdl", update[:model]
    assert_equal 3, update[:modelindex]
    assert_equal 7, update[:frame]
    assert_equal 0, update[:colormap]
    assert_equal 2, update[:skin]
    assert_equal 0, update[:effects]
    assert_equal [11.0, 20.0, 30.0], update[:origin]
    assert_equal [0.0, 180.0, 0.0], update[:angles]
    refute update[:forcelink]
  end

  def test_message_stream_reassembles_morebits_long_entity_update
    @engine.progs_baselines[300] = {
      modelindex: 2,
      frame: 4,
      colormap: 0,
      skin: 1,
      effects: 0,
      origin: [1.0, 2.0, 3.0],
      angles: [4.0, 5.0, 6.0]
    }
    bits = Quake::Game::ProgsServices::U_MOREBITS |
           Quake::Game::ProgsServices::U_LONGENTITY |
           Quake::Game::ProgsServices::U_MODEL |
           Quake::Game::ProgsServices::U_COLORMAP |
           Quake::Game::ProgsServices::U_SKIN |
           Quake::Game::ProgsServices::U_EFFECTS |
           Quake::Game::ProgsServices::U_ANGLE1 |
           Quake::Game::ProgsServices::U_ORIGIN3 |
           Quake::Game::ProgsServices::U_NOLERP

    @services.write_message(0, :byte, (bits & 0x7f) | Quake::Game::ProgsServices::U_SIGNAL, nil)
    @services.write_message(0, :byte, bits >> 8, nil)
    @services.write_message(0, :short, 300, nil)
    [3, 9, 4, 12, 15.0, 128.0].each do |value|
      @services.write_message(0, :coord, value, nil)
    end

    update = @engine.entity_updates[300]
    assert_equal "progs/flame.mdl", update[:model]
    assert_equal 3, update[:modelindex]
    assert_equal 4, update[:frame]
    assert_equal 9, update[:colormap]
    assert_equal 4, update[:skin]
    assert_equal 12, update[:effects]
    assert_equal [1.0, 2.0, 128.0], update[:origin]
    assert_equal [15.0, 5.0, 6.0], update[:angles]
    assert update[:forcelink]
  end

  def test_message_stream_defaults_empty_entity_update_and_finishes_signon
    @engine.progs_signon(3)
    @engine.progs_baselines[4] = {
      modelindex: 2,
      frame: 1,
      colormap: 0,
      skin: 0,
      effects: 0,
      origin: [7.0, 8.0, 9.0],
      angles: [10.0, 20.0, 30.0]
    }

    @services.write_message(0, :byte, Quake::Game::ProgsServices::U_SIGNAL, nil)
    @services.write_message(0, :byte, 4, nil)

    update = @engine.entity_updates[4]
    assert_equal "*1", update[:model]
    assert_equal 2, update[:modelindex]
    assert_equal 1, update[:frame]
    assert_equal [7.0, 8.0, 9.0], update[:origin]
    assert_equal [10.0, 20.0, 30.0], update[:angles]
    assert_equal [3, 4], @engine.signons
  end

  def test_message_stream_reassembles_static_sound_from_precache_index
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SPAWNSTATICSOUND, nil)
    @services.write_message(0, :coord, 1.0, nil)
    @services.write_message(0, :coord, 2.0, nil)
    @services.write_message(0, :coord, 3.0, nil)
    @services.write_message(0, :byte, 1, nil)
    @services.write_message(0, :byte, 255, nil)
    @services.write_message(0, :byte, 192, nil)

    sound = @engine.ambient_sounds.first
    assert_equal "ambience/water1.wav", sound[:sample]
    assert_equal 255, sound[:volume]
    assert_equal 192, sound[:attenuation]
    assert_in_delta 1.0, sound[:origin].x
    assert_in_delta 2.0, sound[:origin].y
    assert_in_delta 3.0, sound[:origin].z
  end

  def test_message_stream_ignores_cdtrack_before_intermission
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_CDTRACK, nil)
    @services.write_message(0, :byte, 3, nil)
    @services.write_message(0, :byte, 3, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_INTERMISSION, nil)

    assert_equal 1, @engine.intermissions
  end

  def test_message_stream_reassembles_centerprint_and_finale_strings
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_CENTERPRINT, nil)
    @services.write_message(0, :string, "center", nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_FINALE, nil)
    @services.write_message(0, :string, "finale", nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_CUTSCENE, nil)
    @services.write_message(0, :string, "cutscene", nil)

    assert_equal ["center"], @engine.centerprints
    assert_equal [[:finale, "finale"], [:cutscene, "cutscene"]], @engine.finales
  end

  def test_routes_prints_and_engine_services
    @services.print(:center, "center", nil)
    @services.print(:client, "hello", nil)
    @services.print(:developer, "debug", nil)
    @services.stuffcmd(nil, "bf\n")
    @services.localcmd("restart\n")
    @services.lightstyle(3, "abc")
    @services.ambient_sound([4.0, 5.0, 6.0], "ambience/wind2.wav", 0.5, 1.5)
    @services.changelevel("e1m2")
    @services.make_static(model: "progs/player.mdl")

    assert_equal ["center"], @engine.centerprints
    assert_equal ["hello"], @engine.sprints
    assert_equal ["bf\n", "restart\n"], @engine.stuffcmds
    assert_equal [[3, "abc"]], @engine.lightstyles
    assert_equal "ambience/wind2.wav", @engine.ambient_sounds.first[:sample]
    assert_in_delta 4.0, @engine.ambient_sounds.first[:origin].x
    assert_equal 1.5, @engine.ambient_sounds.first[:attenuation]
    assert_equal ["e1m2"], @engine.changelevels
    assert_equal [{ model: "progs/player.mdl" }], @engine.statics
  end

  def start_serverinfo
    @services.write_message(0, :byte, Quake::Game::ProgsServices::SVC_SERVERINFO, nil)
    @services.write_message(0, :long, Quake::Game::ProgsServices::PROTOCOL_VERSION, nil)
    @services.write_message(0, :byte, 1, nil)
    @services.write_message(0, :byte, Quake::Game::ProgsServices::GAME_COOP, nil)
    @services.write_message(0, :string, "start", nil)
  end
end
