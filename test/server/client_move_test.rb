# frozen_string_literal: true

require_relative "../test_helper"
require "quake/server/client_move"

class ServerClientMoveTest < Minitest::Test
  ClientMove = Quake::Server::ClientMove

  Trace = Struct.new(:allsolid, :startsolid, :inopen, :inwater, :fraction,
                     :endpos, :plane_normal, :plane_dist, :ent,
                     keyword_init: true)

  class FakeEdict
    VECTORS = %i[origin velocity angles v_angle punchangle movedir mins view_ofs].freeze
    SCALARS = %i[flags movetype health waterlevel teleport_time button0 button2
                 impulse fixangle idealpitch].freeze

    attr_accessor :free

    VECTORS.each do |name|
      define_method(name) { @values[name].dup }
      define_method(:"#{name}=") { |v| @values[name] = [v[0].to_f, v[1].to_f, v[2].to_f] }
    end

    SCALARS.each do |name|
      define_method(name) { @values[name] }
      define_method(:"#{name}=") { |v| @values[name] = v }
    end

    def initialize
      @free = false
      @values = {}
      VECTORS.each { |name| @values[name] = [0.0, 0.0, 0.0] }
      SCALARS.each { |name| @values[name] = 0.0 }
      self.health = 100.0
      self.movetype = Quake::Server::ClientMove::MOVETYPE_WALK.to_f
      self.mins = [-16.0, -16.0, -24.0]
      self.view_ofs = [0.0, 0.0, 22.0]
    end

    def free?
      @free
    end
  end

  class FakeWorld
    attr_reader :moves
    attr_accessor :trace_proc

    def initialize
      @moves = []
      @trace_proc = lambda do |_start, _mins, _maxs, stop, _type, _pass|
        Trace.new(allsolid: false, startsolid: false, fraction: 0.0,
                  endpos: stop, plane_normal: [0.0, 0.0, 1.0],
                  plane_dist: 0.0, ent: nil)
      end
    end

    def move(start, mins, maxs, stop, type, pass_edict)
      @moves << [start, mins, maxs, stop, type, pass_edict]
      @trace_proc.call(start, mins, maxs, stop, type, pass_edict)
    end
  end

  class FakeServer
    attr_reader :world
    attr_accessor :time, :frametime

    def initialize
      @world = FakeWorld.new
      @time = 1.0
      @frametime = 0.1
      @cvars = {
        "sv_maxspeed" => 320.0,
        "sv_accelerate" => 10.0,
        "sv_friction" => 4.0,
        "sv_stopspeed" => 100.0,
        "edgefriction" => 2.0
      }
    end

    def cvar(name)
      @cvars.fetch(name)
    end
  end

  def setup
    @server = FakeServer.new
    @move = ClientMove.new(@server)
    @player = FakeEdict.new
  end

  def test_think_writes_wire_fields_even_when_movetype_none
    @player.movetype = ClientMove::MOVETYPE_NONE.to_f
    @player.impulse = 7.0

    @move.think(@player, viewangles: [10.0, 20.0, 30.0],
                         buttons: ClientMove::BUTTON_ATTACK | ClientMove::BUTTON_JUMP,
                         impulse: 3)

    assert_equal [10.0, 20.0, 30.0], @player.v_angle
    assert_equal 1.0, @player.button0
    assert_equal 1.0, @player.button2
    assert_equal 3.0, @player.impulse
    assert_equal [0.0, 0.0, 0.0], @player.velocity
  end

  def test_think_projects_view_angles_and_roll_like_sv_clientthink
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.angles = [0.0, 0.0, 0.0]
    @player.velocity = [0.0, -200.0, 0.0]
    @player.punchangle = [3.0, 4.0, 0.0]

    @move.think(@player, viewangles: [15.0, 90.0, 0.0], forwardmove: 0.0)

    assert_in_delta(-5.8, @player.angles[0])
    assert_in_delta 93.2, @player.angles[1]
    assert_in_delta 8.0, @player.angles[2]
    assert_in_delta 2.4, @player.punchangle[0]
    assert_in_delta 3.2, @player.punchangle[1]
  end

  def test_noclip_copies_the_wish_velocity_including_upmove
    @player.movetype = ClientMove::MOVETYPE_NOCLIP.to_f
    @player.angles = [0.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 100.0, sidemove: 20.0, upmove: 30.0)

    assert_equal [100.0, -20.0, 30.0], @player.velocity
  end

  def test_teleport_time_blocks_backpedaling
    @player.movetype = ClientMove::MOVETYPE_NOCLIP.to_f
    @player.teleport_time = @server.time + 1.0

    @move.think(@player, forwardmove: -100.0, sidemove: 0.0)

    assert_equal [0.0, 0.0, 0.0], @player.velocity
  end

  def test_walk_move_applies_user_friction_then_accelerates_on_ground
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.velocity = [100.0, 0.0, 0.0]
    @player.angles = [0.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 320.0)

    assert_in_delta 320.0, @player.velocity[0]
    assert_in_delta 0.0, @player.velocity[1]
    assert_in_delta 0.0, @player.velocity[2]
  end

  def test_water_move_drifts_down_when_the_player_gives_no_input
    @player.waterlevel = 2.0
    @player.velocity = [0.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 0.0, sidemove: 0.0, upmove: 0.0)

    assert_in_delta(-42.0, @player.velocity[2])
  end

  def test_waterjump_copies_movedir_xy_and_clears_when_expired
    @player.flags = Quake::Server::FL_WATERJUMP.to_f
    @player.waterlevel = 1.0
    @player.teleport_time = @server.time - 0.1
    @player.movedir = [12.0, 34.0, 56.0]
    @player.velocity = [1.0, 2.0, 99.0]

    @move.think(@player, forwardmove: 320.0)

    assert_equal [12.0, 34.0, 99.0], @player.velocity
    assert_equal 0, @player.flags.to_i & Quake::Server::FL_WATERJUMP
    assert_in_delta 0.0, @player.teleport_time
  end

  def test_set_ideal_pitch_samples_six_points_and_scales_consistent_steps
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.origin = [0.0, 0.0, 0.0]
    @player.angles = [0.0, 0.0, 0.0]
    fractions = [0.10, 0.15, 0.20, 0.25, 0.30, 0.35]
    @server.world.trace_proc = lambda do |start, _mins, _maxs, stop, _type, _pass|
      fraction = fractions.shift
      z = start[2] + (fraction * (stop[2] - start[2]))
      Trace.new(allsolid: false, startsolid: false, fraction: fraction,
                endpos: [stop[0], stop[1], z], plane_normal: [0.0, 0.0, 1.0],
                plane_dist: 0.0, ent: nil)
    end

    @move.set_ideal_pitch(@player)

    assert_in_delta 6.4, @player.idealpitch
    assert_equal 6, @server.world.moves.length
  end
  # --- SV_UserFriction's dropoff probe (sv_user.c:118-128) --------------

  def test_friction_probes_16_units_ahead_and_34_units_down
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.origin = [10.0, 20.0, 30.0]
    @player.velocity = [100.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 0.0)

    start, mins, maxs, stop, type, = @server.world.moves.first

    assert_equal [26.0, 20.0, 6.0], start   # origin + dir * 16, z + mins[2]
    assert_equal [26.0, 20.0, -28.0], stop  # start z - 34
    assert_equal [0.0, 0.0, 0.0], mins
    assert_equal [0.0, 0.0, 0.0], maxs
    assert_equal Quake::Server::MOVE_NOMONSTERS, type
  end

  def test_edge_friction_doubles_friction_over_a_dropoff
    @server.world.trace_proc = lambda do |_start, _mins, _maxs, stop, _type, _pass|
      Trace.new(allsolid: false, startsolid: false, fraction: 1.0, endpos: stop,
                plane_normal: [0.0, 0.0, 1.0], plane_dist: 0.0, ent: nil)
    end
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.velocity = [100.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 0.0)

    # friction = sv_friction * edgefriction = 8; 100 - 0.1 * 100 * 8 = 20
    assert_in_delta 20.0, @player.velocity[0]
  end

  def test_ground_friction_uses_sv_stopspeed_as_the_control_floor
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.velocity = [10.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 0.0)

    # control = sv_stopspeed = 100; 10 - 0.1 * 100 * 4 = 0
    assert_in_delta 0.0, @player.velocity[0]
  end

  # --- SV_Accelerate (sv_user.c:157) ------------------------------------

  def test_wishspeed_is_capped_at_sv_maxspeed
    @player.flags = Quake::Server::FL_ONGROUND.to_f

    @move.think(@player, forwardmove: 800.0)

    assert_in_delta 320.0, @player.velocity[0]
  end

  def test_acceleration_never_overshoots_the_requested_speed
    @server.frametime = 0.001
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.velocity = [320.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 100.0)

    # friction only: 320 - 0.001 * 320 * 4 = 318.72, then the current speed
    # already exceeds wishspeed so SV_Accelerate returns early
    assert_in_delta 318.72, @player.velocity[0]
  end

  # --- SV_AirAccelerate (sv_user.c:175) ---------------------------------

  def test_air_acceleration_is_capped_at_30_units_and_skips_friction
    @player.flags = 0.0

    @move.think(@player, forwardmove: 400.0)

    assert_empty @server.world.moves
    assert_in_delta 30.0, @player.velocity[0]
  end

  def test_air_acceleration_adds_nothing_once_moving_at_the_cap
    @player.flags = 0.0
    @player.velocity = [30.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 400.0)

    assert_in_delta 30.0, @player.velocity[0]
  end

  # --- SV_WaterMove (sv_user.c:215) -------------------------------------

  def test_water_move_applies_water_friction_to_the_whole_velocity
    @player.waterlevel = 3.0
    @player.velocity = [0.0, 0.0, 100.0]

    @move.think(@player, forwardmove: 0.0, sidemove: 0.0, upmove: 1.0)

    # 100 - 0.1 * 100 * 4 = 60, and wishspeed 0.7 is below that so no
    # acceleration is added
    assert_in_delta 60.0, @player.velocity[2]
  end

  def test_water_move_follows_the_view_pitch_not_the_body_angles
    @player.waterlevel = 2.0
    @player.angles = [0.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 200.0, viewangles: [-90.0, 0.0, 0.0])

    # AngleVectors negates pitch, so looking up gives forward = [0, 0, 1]
    assert_in_delta 0.0, @player.velocity[0]
    assert_operator @player.velocity[2], :>, 100.0
  end

  def test_water_move_never_probes_the_ground_for_edge_friction
    @player.waterlevel = 3.0
    @player.flags = Quake::Server::FL_ONGROUND.to_f
    @player.velocity = [100.0, 0.0, 0.0]

    @move.think(@player, forwardmove: 0.0)

    assert_empty @server.world.moves
  end
end
