# frozen_string_literal: true

require_relative "../test_helper"
require "quake/server/physics"

# SV_Physics tests.  The VM, the world and the server are faked here (their
# real implementations are owned by other files); the geometry-sensitive cases
# run against the real e1m1 clipping hulls through BspWorld below.
class ServerPhysicsTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  include Quake::Server

  Physics = Quake::Server::Physics

  # --- fakes -----------------------------------------------------------

  FakeTrace = Struct.new(:allsolid, :startsolid, :inopen, :inwater, :fraction,
                         :endpos, :plane_normal, :plane_dist, :ent,
                         keyword_init: true)

  # An edict with the same accessor surface Progs::Edict generates.
  class FakeEdict
    VECTORS = %i[origin oldorigin velocity angles avelocity mins maxs absmin
                 absmax view_ofs v_angle movedir size punchangle].freeze
    SCALARS = %i[flags solid movetype nextthink think touch use blocked
                 groundentity enemy goalentity ideal_yaw yaw_speed watertype
                 waterlevel health ltime frame modelindex takedamage].freeze

    attr_reader :num
    attr_accessor :free

    VECTORS.each do |name|
      define_method(name) { @values[name].dup }
      define_method(:"#{name}=") do |v|
        @values[name] = [v[0].to_f, v[1].to_f, v[2].to_f]
      end
    end

    SCALARS.each do |name|
      define_method(name) { @values[name] }
      define_method(:"#{name}=") { |v| @values[name] = v }
    end

    def initialize(num, **attrs)
      @num = num
      @free = false
      @values = {}
      VECTORS.each { |name| @values[name] = [0.0, 0.0, 0.0] }
      SCALARS.each { |name| @values[name] = 0.0 }
      attrs.each { |k, v| public_send(:"#{k}=", v) }
    end

    def free?
      @free
    end

    def classname_string
      "fake_edict"
    end

    def get(_ofs)
      0.0
    end
  end

  class FakeEdicts
    attr_reader :list
    attr_accessor :num_edicts

    def initialize(count = 6)
      @list = Array.new(count) { |i| FakeEdict.new(i) }
      # sv_main.c: the world is SOLID_BSP / MOVETYPE_PUSH
      @list[0].solid = Quake::Server::SOLID_BSP.to_f
      @list[0].movetype = Quake::Server::MOVETYPE_PUSH.to_f
      @num_edicts = count
    end

    def [](num)
      @list[num]
    end

    def world
      @list[0]
    end

    def fields
      {}
    end
  end

  class FakeVm
    attr_accessor :self_edict, :other_edict
    attr_reader :globals, :calls, :returns

    def initialize
      @globals = {}
      @functions = {}
      @calls = []
      @returns = []
    end

    def global(name)
      @globals[name]
    end

    def set_global(name, value)
      @globals[name] = value
    end

    def define(index, &block)
      @functions[index] = block
    end

    def execute(index)
      @calls << { function: index, self: @self_edict&.num,
                  other: @other_edict&.num, time: @globals["time"] }
      @functions[index]&.call(self)
    end

    def return_float(value)
      @returns << value
    end
  end

  class FakeWorld
    attr_reader :links, :moves
    attr_accessor :trace_proc, :contents_proc, :position_proc

    def initialize
      @links = []
      @moves = []
    end

    def link_edict(ed, touch_triggers: false)
      @links << [ed.num, touch_triggers]
    end

    def unlink_edict(_ed); end

    def move(start, mins, maxs, stop, type, pass_edict)
      @moves << [start, mins, maxs, stop, type, pass_edict&.num]
      @trace_proc.call(start, stop, type, pass_edict)
    end

    def point_contents(point)
      @contents_proc ? @contents_proc.call(point) : Quake::Server::CONTENTS_EMPTY
    end

    def test_entity_position(ed)
      @position_proc&.call(ed)
    end
  end

  class FakeServer
    attr_accessor :time, :frametime, :gravity, :max_velocity, :num_clients,
                  :client_edicts
    attr_reader :vm, :edicts, :world, :sounds, :prints

    def initialize(world: FakeWorld.new, edicts: FakeEdicts.new)
      @vm = FakeVm.new
      @edicts = edicts
      @world = world
      @time = 0.0
      @frametime = 0.1
      @gravity = 800.0
      @max_velocity = 2000.0
      @num_clients = 0
      @client_edicts = []
      @sounds = []
      @prints = []
    end

    def program
      nil
    end

    def start_sound(ed, channel, sample, volume, attenuation)
      @sounds << [ed.num, channel, sample, volume, attenuation]
    end

    def dprint(text)
      @prints << text
    end
  end

  # SV_Move against the real e1m1 hulls, following SV_HullForEntity's size
  # based hull pick and its clip_mins offset.
  class BspWorld
    Vec3 = Quake::Math::Vec3

    attr_reader :links

    def initialize(level, edicts)
      @level = level
      @edicts = edicts
      @links = []
    end

    def link_edict(ed, touch_triggers: false)
      @links << [ed.num, touch_triggers]
    end

    def unlink_edict(_ed); end

    def point_contents(point)
      Quake::Physics::HullTrace.point_contents(
        hull0, @level.planes, @level.models[0].head_nodes[0], vec(point)
      )
    end

    def test_entity_position(ed)
      trace = move(ed.origin, ed.mins, ed.maxs, ed.origin, :normal, nil)
      trace.startsolid ? @edicts.world : nil
    end

    def move(start, mins, maxs, stop, _type, _pass_edict)
      size = maxs[0] - mins[0]
      hull_num = if size < 3
                   0
                 elsif size <= 32
                   1
                 else
                   2
                 end

      offset = [0.0, 0.0, 0.0]
      if hull_num.positive?
        clip_mins = @level.hulls[hull_num].clip_mins
        offset = [clip_mins.x - mins[0], clip_mins.y - mins[1],
                  clip_mins.z - mins[2]]
      end

      clipnodes = hull_num.zero? ? hull0 : @level.clipnodes
      head = @level.models[0].head_nodes[hull_num]

      p1 = vec(start, -offset[0], -offset[1], -offset[2])
      p2 = vec(stop, -offset[0], -offset[1], -offset[2])
      result = Quake::Physics::HullTrace.trace(clipnodes, @level.planes, head,
                                               p1, p2)

      endpos = [result.end_pos.x + offset[0], result.end_pos.y + offset[1],
                result.end_pos.z + offset[2]]
      normal = result.plane_normal
      hit = result.fraction < 1.0 || result.start_solid

      FakeTrace.new(
        allsolid: result.all_solid, startsolid: result.start_solid,
        inopen: result.in_open, inwater: result.in_water,
        fraction: result.fraction, endpos: endpos,
        plane_normal: normal ? [normal.x, normal.y, normal.z] : [0.0, 0.0, 0.0],
        plane_dist: result.plane_dist,
        ent: hit ? @edicts.world : nil
      )
    end

    private

    def hull0
      @hull0 ||= Quake::Physics::HullTrace.hull0_clipnodes(@level)
    end

    def vec(point, dx = 0.0, dy = 0.0, dz = 0.0)
      Vec3.new(point[0] + dx, point[1] + dy, point[2] + dz)
    end
  end

  def self.level
    @level ||= begin
      pak = Quake::Pak::Reader.new(PAK_PATH)
      lvl = Quake::Bsp::Reader.new(pak.read("maps/e1m1.bsp")).parse
      pak.close
      lvl
    end
  end

  # e1m1's info_player_start, which sits exactly on the floor
  FLOOR_ORIGIN = [480.0, -352.0, 88.0].freeze
  BOX_MINS = [-16.0, -16.0, -24.0].freeze
  BOX_MAXS = [16.0, 16.0, 32.0].freeze

  def setup
    @server = FakeServer.new
    @physics = Physics.new(@server)
    @edicts = @server.edicts
    @vm = @server.vm
    @world = @server.world
  end

  def bsp_setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    edicts = FakeEdicts.new
    world = BspWorld.new(self.class.level, edicts)
    @server = FakeServer.new(world: world, edicts: edicts)
    @physics = Physics.new(@server)
    @edicts = edicts
    @vm = @server.vm
    @world = world
  end

  def entity(num = 1, **attrs)
    ed = @edicts[num]
    attrs.each { |k, v| ed.public_send(:"#{k}=", v) }
    ed
  end

  # --- SV_RunThink -----------------------------------------------------

  def test_run_think_runs_when_nextthink_is_exactly_the_frame_end
    @server.time = 1.0
    @server.frametime = 0.1
    ran = []
    @vm.define(7) { ran << true }
    ed = entity(1, nextthink: 1.1, think: 7)

    assert @physics.run_think(ed)
    assert_equal [true], ran
  end

  def test_run_think_runs_when_nextthink_is_just_before_the_frame_end
    @server.time = 1.0
    @server.frametime = 0.1
    ran = []
    @vm.define(7) { ran << true }
    ed = entity(1, nextthink: 1.05, think: 7)

    assert @physics.run_think(ed)
    assert_equal [true], ran
    # pr_global_struct->time is the think time, not sv.time
    assert_in_delta 1.05, @vm.calls.first[:time], 1e-9
  end

  def test_run_think_skips_when_nextthink_is_just_past_the_frame_end
    @server.time = 1.0
    @server.frametime = 0.1
    ran = []
    @vm.define(7) { ran << true }
    ed = entity(1, nextthink: 1.1000001, think: 7)

    assert @physics.run_think(ed)
    assert_empty ran
    assert_in_delta 1.1000001, ed.nextthink, 1e-9
  end

  def test_run_think_skips_nonpositive_nextthink
    @server.time = 1.0
    ran = []
    @vm.define(7) { ran << true }

    assert @physics.run_think(entity(1, nextthink: 0.0, think: 7))
    assert @physics.run_think(entity(2, nextthink: -1.0, think: 7))
    assert_empty ran
  end

  def test_run_think_clamps_a_think_time_in_the_past_to_sv_time
    @server.time = 5.0
    @vm.define(7) { nil }
    ed = entity(1, nextthink: 1.0, think: 7)

    assert @physics.run_think(ed)
    assert_in_delta 5.0, @vm.calls.first[:time], 1e-9
  end

  def test_run_think_zeroes_nextthink_before_calling_and_sets_self_other
    @server.time = 1.0
    seen = nil
    ed = entity(3, nextthink: 1.0, think: 7)
    @vm.define(7) { seen = ed.nextthink }

    assert @physics.run_think(ed)
    assert_equal 0.0, seen
    assert_equal 3, @vm.calls.first[:self]
    assert_equal 0, @vm.calls.first[:other]
  end

  def test_run_think_returns_false_when_the_think_frees_the_entity
    @server.time = 1.0
    ed = entity(1, nextthink: 1.0, think: 7)
    @vm.define(7) { ed.free = true }

    refute @physics.run_think(ed)
  end

  # --- ClipVelocity ----------------------------------------------------

  def test_clip_velocity_on_a_floor_plane
    out, blocked = @physics.clip_velocity([0.0, 0.0, -100.0], [0.0, 0.0, 1.0], 1.0)

    assert_equal [0.0, 0.0, 0.0], out
    assert_equal Physics::MOVE_CLIP_FLOOR, blocked
  end

  def test_clip_velocity_on_a_vertical_wall
    out, blocked = @physics.clip_velocity([-100.0, 50.0, 0.0], [1.0, 0.0, 0.0], 1.0)

    assert_equal [0.0, 50.0, 0.0], out
    assert_equal Physics::MOVE_CLIP_WALL, blocked
  end

  def test_clip_velocity_bounce_overbounce
    out, = @physics.clip_velocity([0.0, 0.0, -100.0], [0.0, 0.0, 1.0], 1.5)

    assert_in_delta 50.0, out[2], 1e-6
  end

  def test_clip_velocity_snaps_tiny_components_to_zero
    out, = @physics.clip_velocity([0.05, 0.2, -100.0], [0.0, 0.0, 1.0], 1.0)

    assert_equal 0.0, out[0]
    assert_in_delta 0.2, out[1], 1e-6
  end

  # --- SV_FlyMove ------------------------------------------------------

  def flat_trace(normal, fraction: 0.5)
    @world.trace_proc = lambda do |start, stop, _type, _pass|
      FakeTrace.new(
        allsolid: false, startsolid: false, fraction: fraction,
        endpos: [start[0] + ((stop[0] - start[0]) * fraction),
                 start[1] + ((stop[1] - start[1]) * fraction),
                 start[2] + ((stop[2] - start[2]) * fraction)],
        plane_normal: normal, plane_dist: 0.0, ent: @edicts.world
      )
    end
  end

  def test_fly_move_reports_a_floor_hit_and_sets_onground
    flat_trace([0.0, 0.0, 1.0])
    ed = entity(1, velocity: [0.0, 0.0, -100.0], origin: [0.0, 0.0, 100.0])

    blocked = @physics.fly_move(ed, 0.1, nil)

    assert_equal Physics::MOVE_CLIP_FLOOR, blocked
    assert_equal Quake::Server::FL_ONGROUND, ed.flags.to_i
    assert_equal 0, ed.groundentity
    assert_equal [0.0, 0.0, 0.0], ed.velocity
  end

  def test_fly_move_reports_a_wall_hit_and_fills_the_steptrace
    flat_trace([1.0, 0.0, 0.0])
    ed = entity(1, velocity: [-100.0, 0.0, 0.0])
    steptrace = [nil]

    blocked = @physics.fly_move(ed, 0.1, steptrace)

    assert_equal Physics::MOVE_CLIP_WALL, blocked
    assert_equal 0, ed.flags.to_i
    refute_nil steptrace[0]
    assert_equal [1.0, 0.0, 0.0], steptrace[0].plane_normal
  end

  def test_fly_move_stops_dead_when_trapped_in_a_solid
    @world.trace_proc = lambda do |start, _stop, _type, _pass|
      FakeTrace.new(allsolid: true, startsolid: true, fraction: 0.0,
                    endpos: start, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end
    ed = entity(1, velocity: [100.0, 0.0, 0.0])

    blocked = @physics.fly_move(ed, 0.1, nil)

    assert_equal Physics::MOVE_CLIP_FLOOR | Physics::MOVE_CLIP_WALL, blocked
    assert_equal [0.0, 0.0, 0.0], ed.velocity
  end

  def test_fly_move_moves_the_whole_distance_when_nothing_is_hit
    @world.trace_proc = lambda do |_start, stop, _type, _pass|
      FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                    endpos: stop, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end
    ed = entity(1, velocity: [100.0, 0.0, 0.0], origin: [0.0, 0.0, 0.0])

    assert_equal Physics::MOVE_CLIP_NONE, @physics.fly_move(ed, 0.1, nil)
    assert_in_delta 10.0, ed.origin[0], 1e-6
  end

  # --- gravity / velocity ----------------------------------------------

  def test_add_gravity_accumulates_over_frames
    @server.frametime = 0.1
    ed = entity(1)

    @physics.add_gravity(ed)
    assert_in_delta(-80.0, ed.velocity[2], 1e-6)

    @physics.add_gravity(ed)
    assert_in_delta(-160.0, ed.velocity[2], 1e-6)
  end

  def test_check_velocity_clamps_at_sv_maxvelocity
    ed = entity(1, velocity: [5000.0, -5000.0, 1999.0])

    @physics.check_velocity(ed)

    assert_equal [2000.0, -2000.0, 1999.0], ed.velocity
  end

  def test_check_velocity_zeroes_nans
    ed = entity(1)
    ed.velocity = [Float::NAN, 0.0, 0.0]
    ed.origin = [0.0, Float::NAN, 0.0]

    @physics.check_velocity(ed)

    assert_equal [0.0, 0.0, 0.0], ed.velocity
    assert_equal [0.0, 0.0, 0.0], ed.origin
    assert_equal 2, @server.prints.size
  end

  # --- SV_CheckWater ---------------------------------------------------

  def test_check_water_walks_the_three_probe_points
    @world.contents_proc = ->(_point) { Quake::Server::CONTENTS_WATER }
    ed = entity(1, origin: [0.0, 0.0, 0.0], mins: BOX_MINS, maxs: BOX_MAXS,
                   view_ofs: [0.0, 0.0, 22.0])

    assert @physics.check_water(ed)
    assert_equal 3.0, ed.waterlevel
    assert_equal Quake::Server::CONTENTS_WATER.to_f, ed.watertype
  end

  def test_check_water_is_false_when_only_the_feet_are_wet
    @world.contents_proc = lambda do |point|
      point[2] < -20 ? Quake::Server::CONTENTS_WATER : Quake::Server::CONTENTS_EMPTY
    end
    ed = entity(1, origin: [0.0, 0.0, 0.0], mins: BOX_MINS, maxs: BOX_MAXS)

    refute @physics.check_water(ed)
    assert_equal 1.0, ed.waterlevel
  end

  # --- SV_Impact -------------------------------------------------------

  def test_impact_runs_both_touch_functions_and_restores_self_and_other
    e1 = entity(1, touch: 11, solid: Quake::Server::SOLID_SLIDEBOX.to_f)
    e2 = entity(2, touch: 12, solid: Quake::Server::SOLID_BBOX.to_f)
    keeper = entity(3)
    @vm.self_edict = keeper
    @vm.other_edict = keeper
    @vm.define(11) { nil }
    @vm.define(12) { nil }
    @server.time = 4.0

    @physics.impact(e1, e2)

    assert_equal [{ function: 11, self: 1, other: 2, time: 4.0 },
                  { function: 12, self: 2, other: 1, time: 4.0 }], @vm.calls
    assert_equal keeper, @vm.self_edict
    assert_equal keeper, @vm.other_edict
  end

  def test_impact_skips_solid_not_entities
    e1 = entity(1, touch: 11, solid: Quake::Server::SOLID_NOT.to_f)
    e2 = entity(2, touch: 0.0)
    @vm.define(11) { nil }

    @physics.impact(e1, e2)

    assert_empty @vm.calls
  end

  # --- SV_Physics ------------------------------------------------------

  def test_run_frame_calls_start_frame_and_advances_sv_time
    @vm.set_global("StartFrame", 42)
    @vm.define(42) { nil }
    @server.time = 2.0
    @server.frametime = 0.1

    @physics.run_frame

    assert_equal 42, @vm.calls.first[:function]
    assert_equal 0, @vm.calls.first[:self]
    assert_in_delta 2.1, @server.time, 1e-9
  end

  def test_run_frame_relinks_everything_while_force_retouch_is_set
    @vm.set_global("StartFrame", 42)
    @vm.define(42) { nil }
    @vm.set_global("force_retouch", 2.0)

    @physics.run_frame

    assert_equal @edicts.num_edicts, @world.links.size
    assert(@world.links.all? { |(_num, touch)| touch })
    assert_in_delta 1.0, @vm.global("force_retouch"), 1e-9
  end

  def test_run_frame_dispatches_step_entities_and_runs_clients
    @vm.set_global("StartFrame", 42)
    @vm.set_global("PlayerPreThink", 43)
    @vm.set_global("PlayerPostThink", 44)
    [42, 43, 44].each { |i| @vm.define(i) { nil } }
    @world.trace_proc = lambda do |_start, stop, _type, _pass|
      FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                    endpos: stop, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end
    player = entity(1, movetype: Quake::Server::MOVETYPE_NOCLIP.to_f,
                       velocity: [10.0, 0.0, 0.0])
    @server.num_clients = 1
    @server.client_edicts = [player]

    @physics.run_frame

    called = @vm.calls.map { |c| c[:function] }
    assert_includes called, 43
    assert_includes called, 44
    assert_in_delta 1.0, player.origin[0], 1e-9
  end

  def test_physics_noclip_moves_origin_and_angles
    ed = entity(1, movetype: Quake::Server::MOVETYPE_NOCLIP.to_f,
                   velocity: [10.0, 0.0, 0.0], avelocity: [0.0, 100.0, 0.0])

    @physics.physics_noclip(ed)

    assert_in_delta 1.0, ed.origin[0], 1e-9
    assert_in_delta 10.0, ed.angles[1], 1e-9
    assert_equal [[1, false]], @world.links
  end

  def test_physics_none_only_thinks
    @server.time = 1.0
    ran = []
    @vm.define(7) { ran << true }
    ed = entity(1, nextthink: 1.0, think: 7, velocity: [100.0, 0.0, 0.0])

    @physics.physics_none(ed)

    assert_equal [true], ran
    assert_equal [0.0, 0.0, 0.0], ed.origin
  end

  # --- SV_Physics_Pusher -----------------------------------------------

  def test_pusher_advances_ltime_and_thinks_when_the_move_completes
    @server.time = 1.0
    @server.frametime = 0.1
    ran = []
    @vm.define(9) { ran << true }
    pusher = entity(1, movetype: Quake::Server::MOVETYPE_PUSH.to_f,
                       solid: Quake::Server::SOLID_BSP.to_f,
                       velocity: [0.0, 0.0, 100.0], ltime: 1.0,
                       nextthink: 1.05, think: 9)
    @world.trace_proc = lambda do |_start, stop, _type, _pass|
      FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                    endpos: stop, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end

    @physics.physics_pusher(pusher)

    # movetime is clipped to the think time: 1.05 - 1.0
    assert_in_delta 1.05, pusher.ltime, 1e-9
    assert_in_delta 5.0, pusher.origin[2], 1e-6
    assert_equal [true], ran
    assert_equal 0.0, pusher.nextthink
  end

  def test_pusher_blocked_callback_rolls_the_pusher_back
    @server.frametime = 0.1
    blocked_calls = []
    @vm.define(21) { blocked_calls << [@vm.self_edict.num, @vm.other_edict.num] }
    pusher = entity(1, movetype: Quake::Server::MOVETYPE_PUSH.to_f,
                       solid: Quake::Server::SOLID_BSP.to_f,
                       velocity: [100.0, 0.0, 0.0], blocked: 21,
                       absmin: [-10.0, -10.0, -10.0], absmax: [10.0, 10.0, 10.0])
    rider = entity(2, movetype: Quake::Server::MOVETYPE_STEP.to_f,
                      solid: Quake::Server::SOLID_SLIDEBOX.to_f,
                      mins: BOX_MINS, maxs: BOX_MAXS,
                      absmin: [-5.0, -5.0, -5.0], absmax: [5.0, 5.0, 5.0])
    @world.trace_proc = lambda do |_start, stop, _type, _pass|
      FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                    endpos: stop, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end
    # the rider is always stuck, so the push has to fail
    @world.position_proc = ->(ed) { ed.num == 2 ? @edicts.world : nil }

    refute @physics.push(pusher, [10.0, 0.0, 0.0])

    assert_equal [[1, 2]], blocked_calls
    assert_equal [0.0, 0.0, 0.0], pusher.origin
    assert_equal [0.0, 0.0, 0.0], rider.origin
  end

  def test_push_carries_a_rider_standing_on_the_pusher
    pusher = entity(1, movetype: Quake::Server::MOVETYPE_PUSH.to_f,
                       solid: Quake::Server::SOLID_BSP.to_f,
                       absmin: [-10.0, -10.0, -10.0], absmax: [10.0, 10.0, 10.0])
    rider = entity(2, movetype: Quake::Server::MOVETYPE_STEP.to_f,
                      solid: Quake::Server::SOLID_SLIDEBOX.to_f,
                      flags: Quake::Server::FL_ONGROUND.to_f, groundentity: 1,
                      absmin: [100.0, 100.0, 100.0],
                      absmax: [110.0, 110.0, 110.0])
    @world.trace_proc = lambda do |_start, stop, _type, _pass|
      FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                    endpos: stop, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end

    assert @physics.push(pusher, [10.0, 0.0, 0.0])

    assert_in_delta 10.0, rider.origin[0], 1e-9
    # non-players lose FL_ONGROUND while being pushed
    assert_equal 0, rider.flags.to_i
  end

  # --- real geometry ---------------------------------------------------

  def test_toss_physics_comes_to_rest_on_the_floor
    bsp_setup
    ed = entity(1, movetype: Quake::Server::MOVETYPE_TOSS.to_f,
                   solid: Quake::Server::SOLID_BBOX.to_f,
                   mins: BOX_MINS, maxs: BOX_MAXS,
                   origin: [FLOOR_ORIGIN[0], FLOOR_ORIGIN[1], FLOOR_ORIGIN[2] + 0.5])

    @physics.physics_toss(ed)

    assert_equal Quake::Server::FL_ONGROUND, ed.flags.to_i & Quake::Server::FL_ONGROUND
    assert_equal [0.0, 0.0, 0.0], ed.velocity
    assert_in_delta FLOOR_ORIGIN[2], ed.origin[2], 0.1

    # a second frame leaves a resting entity alone
    origin = ed.origin
    @physics.physics_toss(ed)
    assert_equal origin, ed.origin
  end

  def test_step_physics_falls_and_lands_with_the_land_sound
    bsp_setup
    ed = entity(1, movetype: Quake::Server::MOVETYPE_STEP.to_f,
                   solid: Quake::Server::SOLID_SLIDEBOX.to_f,
                   mins: BOX_MINS, maxs: BOX_MAXS,
                   velocity: [0.0, 0.0, -100.0],
                   origin: [FLOOR_ORIGIN[0], FLOOR_ORIGIN[1], FLOOR_ORIGIN[2] + 7.0])

    @physics.physics_step(ed)

    assert_equal Quake::Server::FL_ONGROUND, ed.flags.to_i & Quake::Server::FL_ONGROUND
    assert_equal 0, ed.groundentity
    assert_in_delta FLOOR_ORIGIN[2], ed.origin[2], 0.1
    assert_equal [[1, 0, "demon/dland2.wav", 255, 1]], @server.sounds
  end

  def test_step_physics_keeps_falling_while_in_the_air
    bsp_setup
    ed = entity(1, movetype: Quake::Server::MOVETYPE_STEP.to_f,
                   solid: Quake::Server::SOLID_SLIDEBOX.to_f,
                   mins: BOX_MINS, maxs: BOX_MAXS,
                   origin: [FLOOR_ORIGIN[0], FLOOR_ORIGIN[1], FLOOR_ORIGIN[2] + 30.0])

    @physics.physics_step(ed)

    assert_equal 0, ed.flags.to_i & Quake::Server::FL_ONGROUND
    assert_in_delta(-80.0, ed.velocity[2], 1e-6)
    assert_in_delta FLOOR_ORIGIN[2] + 22.0, ed.origin[2], 1e-3
    assert_empty @server.sounds
  end

  def test_walk_move_steps_up_onto_a_ledge_without_a_wall_hit
    bsp_setup
    ed = entity(1, movetype: Quake::Server::MOVETYPE_WALK.to_f,
                   solid: Quake::Server::SOLID_SLIDEBOX.to_f,
                   mins: BOX_MINS, maxs: BOX_MAXS,
                   flags: Quake::Server::FL_ONGROUND.to_f,
                   velocity: [100.0, 0.0, 0.0],
                   origin: FLOOR_ORIGIN.dup)

    @physics.walk_move(ed)

    # nothing in the way: the plain fly move covers the whole distance
    assert_in_delta FLOOR_ORIGIN[0] + 10.0, ed.origin[0], 1e-3
  end
end
