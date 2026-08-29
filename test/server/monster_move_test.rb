# frozen_string_literal: true

require_relative "../test_helper"
require "quake/server/monster_move"

# SV_move.c tests.  Geometry-sensitive cases run against the real e1m1
# clipping hulls; the direction-search and ledge cases use small synthetic
# worlds so the expected answer is exact.
class ServerMonsterMoveTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  MonsterMove = Quake::Server::MonsterMove

  FakeTrace = Struct.new(:allsolid, :startsolid, :inopen, :inwater, :fraction,
                         :endpos, :plane_normal, :plane_dist, :ent,
                         keyword_init: true)

  class FakeEdict
    VECTORS = %i[origin oldorigin velocity angles avelocity mins maxs absmin
                 absmax view_ofs v_angle movedir size].freeze
    SCALARS = %i[flags solid movetype nextthink think touch use blocked
                 groundentity enemy goalentity ideal_yaw yaw_speed watertype
                 waterlevel health ltime frame].freeze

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
  end

  class FakeEdicts
    attr_accessor :num_edicts

    def initialize(count = 6)
      @list = Array.new(count) { |i| FakeEdict.new(i) }
      @list[0].solid = Quake::Server::SOLID_BSP.to_f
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
    attr_accessor :self_edict, :other_edict, :edicts
    attr_reader :returns

    def initialize(edicts = nil)
      @globals = {}
      @returns = []
      @edicts = edicts
    end

    def global(name)
      @globals[name]
    end

    def set_global(name, value)
      @globals[name] = value
    end

    def execute(_index); end

    def return_float(value)
      @returns << value
    end
  end

  # Flat floor at z = 0 that stops at ledge_x; nothing beyond it.
  class TableWorld
    attr_reader :links, :yaws

    def initialize(edicts, ledge_x: 1.0e9, actor: nil)
      @edicts = edicts
      @ledge_x = ledge_x
      @actor = actor
      @links = []
      @yaws = []
    end

    def link_edict(ed, touch_triggers: false)
      @links << [ed.num, touch_triggers]
    end

    def unlink_edict(_ed); end

    def point_contents(point)
      if point[2] < 0 && point[0] <= @ledge_x
        Quake::Server::CONTENTS_SOLID
      else
        Quake::Server::CONTENTS_EMPTY
      end
    end

    def test_entity_position(_ed)
      nil
    end

    def move(start, mins, maxs, stop, _type, _pass_edict)
      # only box moves come from SV_movestep; point traces are SV_CheckBottom
      @yaws << @actor.ideal_yaw if @actor && mins[0] != maxs[0]
      floor = -mins[2] # origin height at which the box rests on z = 0
      if start[0] > @ledge_x || stop[2] >= floor || start[2] < floor
        return FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                             endpos: stop, plane_normal: [0.0, 0.0, 0.0],
                             ent: nil)
      end

      fraction = (start[2] - floor) / (start[2] - stop[2])
      FakeTrace.new(allsolid: false, startsolid: false, fraction: fraction,
                    endpos: [stop[0], stop[1], floor],
                    plane_normal: [0.0, 0.0, 1.0], plane_dist: 0.0,
                    ent: @edicts.world)
    end
  end

  # Empty space: every move completes, nothing is ever solid.
  class OpenWorld
    attr_reader :links, :yaws
    attr_accessor :contents

    def initialize(edicts, actor: nil)
      @edicts = edicts
      @actor = actor
      @links = []
      @yaws = []
      @contents = Quake::Server::CONTENTS_EMPTY
    end

    def link_edict(ed, touch_triggers: false)
      @links << [ed.num, touch_triggers]
    end

    def unlink_edict(_ed); end

    def point_contents(_point)
      @contents
    end

    def test_entity_position(_ed)
      nil
    end

    def move(_start, mins, maxs, stop, _type, _pass_edict)
      @yaws << @actor.ideal_yaw if @actor && mins[0] != maxs[0]
      FakeTrace.new(allsolid: false, startsolid: false, fraction: 1.0,
                    endpos: stop, plane_normal: [0.0, 0.0, 0.0], ent: nil)
    end
  end

  # SV_Move against the real e1m1 hulls (SV_HullForEntity's size based hull
  # pick plus its clip_mins offset).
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

      FakeTrace.new(
        allsolid: result.all_solid, startsolid: result.start_solid,
        inopen: result.in_open, inwater: result.in_water,
        fraction: result.fraction, endpos: endpos,
        plane_normal: normal ? [normal.x, normal.y, normal.z] : [0.0, 0.0, 0.0],
        plane_dist: result.plane_dist,
        ent: result.fraction < 1.0 || result.start_solid ? @edicts.world : nil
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

  class FakeServer
    attr_accessor :time, :frametime, :world
    attr_reader :vm, :edicts

    def initialize(edicts)
      @vm = FakeVm.new(edicts)
      @edicts = edicts
      @time = 0.0
      @frametime = 0.1
    end

    def program
      nil
    end
  end

  # A rand() stub: hands back the given values, repeating the last one.
  class FakeRng
    def initialize(*values)
      @values = values
    end

    def rand(_limit)
      @values.size > 1 ? @values.shift : @values.first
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

  FLOOR_ORIGIN = [480.0, -352.0, 88.0].freeze
  BOX_MINS = [-16.0, -16.0, -24.0].freeze
  BOX_MAXS = [16.0, 16.0, 32.0].freeze

  def setup
    @edicts = FakeEdicts.new
    @server = FakeServer.new(@edicts)
    @vm = @server.vm
  end

  def monster(num = 1, **attrs)
    ed = @edicts[num]
    ed.mins = BOX_MINS
    ed.maxs = BOX_MAXS
    ed.flags = Quake::Server::FL_ONGROUND.to_f
    attrs.each { |k, v| ed.public_send(:"#{k}=", v) }
    @vm.self_edict = ed
    ed
  end

  def with_world(world, rng: Random)
    @server.world = world
    @mover = MonsterMove.new(@server, rng: rng)
  end

  def bsp_world
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    BspWorld.new(self.class.level, @edicts)
  end

  # --- SV_CheckBottom ---------------------------------------------------

  def test_check_bottom_is_true_standing_on_solid_ground
    with_world(bsp_world)
    ed = monster(1, origin: FLOOR_ORIGIN.dup)

    assert @mover.check_bottom(ed)
  end

  def test_check_bottom_is_false_hanging_over_a_ledge
    with_world(bsp_world)
    # 40 units up: no corner is over solid, and the midpoint trace down
    # 2 * STEPSIZE finds nothing
    ed = monster(1, origin: [FLOOR_ORIGIN[0], FLOOR_ORIGIN[1],
                             FLOOR_ORIGIN[2] + 40.0])

    refute @mover.check_bottom(ed)
  end

  def test_check_bottom_slow_path_accepts_ground_within_a_step
    with_world(bsp_world)
    # 12 units up: corners are in open air, but the traces down all reach the
    # same floor, so no corner dangles more than STEPSIZE below the midpoint
    ed = monster(1, origin: [FLOOR_ORIGIN[0], FLOOR_ORIGIN[1],
                             FLOOR_ORIGIN[2] + 12.0])

    assert @mover.check_bottom(ed)
  end

  # --- SV_movestep ------------------------------------------------------

  def test_move_step_walks_forward_on_flat_ground
    with_world(bsp_world)
    ed = monster(1, origin: FLOOR_ORIGIN.dup)

    assert @mover.move_step(ed, [40.0, 0.0, 0.0], true)
    assert_in_delta FLOOR_ORIGIN[0] + 40.0, ed.origin[0], 1e-6
    assert_in_delta FLOOR_ORIGIN[2], ed.origin[2], 0.1
    assert_equal 0, ed.groundentity
    assert_equal [[1, true]], @server.world.links
  end

  def test_move_step_refuses_to_walk_off_an_edge
    with_world(TableWorld.new(@edicts, ledge_x: 100.0))
    ed = monster(1, origin: [0.0, 0.0, 24.0])

    refute @mover.move_step(ed, [200.0, 0.0, 0.0], true)
    assert_equal [0.0, 0.0, 24.0], ed.origin
    assert_empty @server.world.links
  end

  def test_move_step_walks_up_to_the_edge
    with_world(TableWorld.new(@edicts, ledge_x: 100.0))
    ed = monster(1, origin: [0.0, 0.0, 24.0])

    assert @mover.move_step(ed, [40.0, 0.0, 0.0], true)
    assert_equal [40.0, 0.0, 24.0], ed.origin
  end

  def test_move_step_with_partial_ground_falls_off_the_edge
    with_world(TableWorld.new(@edicts, ledge_x: 100.0))
    ed = monster(1, origin: [0.0, 0.0, 24.0],
                    flags: (Quake::Server::FL_ONGROUND |
                            Quake::Server::FL_PARTIALGROUND).to_f)

    assert @mover.move_step(ed, [200.0, 0.0, 0.0], true)
    assert_equal [200.0, 0.0, 24.0], ed.origin
    assert_equal 0, ed.flags.to_i & Quake::Server::FL_ONGROUND
    assert_equal Quake::Server::FL_PARTIALGROUND,
                 ed.flags.to_i & Quake::Server::FL_PARTIALGROUND
  end

  def test_move_step_flying_monster_drops_toward_a_low_enemy
    with_world(OpenWorld.new(@edicts))
    enemy = @edicts[2]
    enemy.origin = [0.0, 0.0, 0.0]
    ed = monster(1, origin: [0.0, 0.0, 100.0], enemy: 2,
                    flags: Quake::Server::FL_FLY.to_f)

    assert @mover.move_step(ed, [10.0, 0.0, 0.0], false)
    # dz = 100 > 40, so the first try pulls the move 8 units down
    assert_equal [10.0, 0.0, 92.0], ed.origin
  end

  def test_move_step_flying_monster_rises_toward_a_high_enemy
    with_world(OpenWorld.new(@edicts))
    enemy = @edicts[2]
    enemy.origin = [0.0, 0.0, 100.0]
    ed = monster(1, origin: [0.0, 0.0, 90.0], enemy: 2,
                    flags: Quake::Server::FL_FLY.to_f)

    assert @mover.move_step(ed, [10.0, 0.0, 0.0], false)
    # dz = -10 < 30, so the move is nudged 8 units up
    assert_equal [10.0, 0.0, 98.0], ed.origin
  end

  def test_move_step_swimming_monster_will_not_leave_the_water
    world = OpenWorld.new(@edicts)
    world.contents = Quake::Server::CONTENTS_EMPTY
    with_world(world)
    ed = monster(1, origin: [0.0, 0.0, 0.0],
                    flags: Quake::Server::FL_SWIM.to_f)

    refute @mover.move_step(ed, [10.0, 0.0, 0.0], false)
    assert_equal [0.0, 0.0, 0.0], ed.origin
  end

  def test_move_step_swimming_monster_moves_inside_the_water
    world = OpenWorld.new(@edicts)
    world.contents = Quake::Server::CONTENTS_WATER
    with_world(world)
    ed = monster(1, origin: [0.0, 0.0, 0.0],
                    flags: Quake::Server::FL_SWIM.to_f)

    assert @mover.move_step(ed, [10.0, 0.0, 0.0], false)
    assert_equal [10.0, 0.0, 0.0], ed.origin
  end

  # --- PF_walkmove ------------------------------------------------------

  def test_walk_move_refuses_when_the_monster_is_airborne
    with_world(TableWorld.new(@edicts))
    ed = monster(1, origin: [0.0, 0.0, 24.0], flags: 0.0)

    refute @mover.walk_move(ed, 0.0, 40.0)
    assert_equal [0.0, 0.0, 24.0], ed.origin
  end

  def test_walk_move_moves_along_the_yaw_and_restores_self
    with_world(TableWorld.new(@edicts))
    ed = monster(1, origin: [0.0, 0.0, 24.0])
    keeper = @edicts[3]
    @vm.self_edict = keeper

    assert @mover.walk_move(ed, 90.0, 40.0)
    assert_in_delta 0.0, ed.origin[0], 1e-6
    assert_in_delta 40.0, ed.origin[1], 1e-6
    assert_equal keeper, @vm.self_edict
  end

  # --- SV_StepDirection / PF_changeyaw ----------------------------------

  def test_step_direction_rolls_back_when_the_turn_is_too_small
    with_world(TableWorld.new(@edicts))
    ed = monster(1, origin: [0.0, 0.0, 24.0], angles: [0.0, 90.0, 0.0],
                    yaw_speed: 10.0)

    # the turn from 90 toward 0 is capped at yaw_speed, leaving delta = 80
    assert @mover.step_direction(ed, 0.0, 40.0)
    assert_in_delta 80.0, ed.angles[1], 1e-2
    assert_equal [0.0, 0.0, 24.0], ed.origin
    assert_equal [[1, true]], @server.world.links
  end

  def test_step_direction_keeps_the_move_when_facing_the_direction
    with_world(TableWorld.new(@edicts))
    ed = monster(1, origin: [0.0, 0.0, 24.0], angles: [0.0, 0.0, 0.0],
                    yaw_speed: 20.0)

    assert @mover.step_direction(ed, 0.0, 40.0)
    assert_equal [40.0, 0.0, 24.0], ed.origin
  end

  def test_step_direction_returns_false_when_the_move_fails
    with_world(TableWorld.new(@edicts, ledge_x: 10.0))
    ed = monster(1, origin: [0.0, 0.0, 24.0], yaw_speed: 90.0)

    refute @mover.step_direction(ed, 0.0, 40.0)
    assert_equal [0.0, 0.0, 24.0], ed.origin
    assert_equal [[1, true]], @server.world.links
  end

  # --- SV_NewChaseDir ---------------------------------------------------

  def blocked_search(rng_value)
    ed = monster(1, origin: [0.0, 0.0, 24.0], yaw_speed: 360.0)
    world = TableWorld.new(@edicts, ledge_x: -1.0e9, actor: ed)
    with_world(world, rng: FakeRng.new(rng_value))
    [ed, world]
  end

  def test_new_chase_dir_tries_the_descending_direction_order
    ed, world = blocked_search(0)
    enemy = @edicts[2]
    enemy.origin = [100.0, 0.0, 24.0] # deltax > 10, deltay flat

    @mover.new_chase_dir(ed, enemy, 40.0)

    # d[1] (0), then olddir (0), then 315..0 skipping the turnaround, then
    # the turnaround itself
    assert_equal [0.0, 0.0, 315.0, 270.0, 225.0, 135.0, 90.0, 45.0, 0.0, 180.0],
                 world.yaws
    assert_equal 0.0, ed.ideal_yaw
  end

  def test_new_chase_dir_tries_the_ascending_direction_order
    ed, world = blocked_search(1)
    enemy = @edicts[2]
    enemy.origin = [100.0, 0.0, 24.0]

    @mover.new_chase_dir(ed, enemy, 40.0)

    # rand() & 3 & 1 swaps d[1] and d[2] first, and rand() & 1 picks the
    # ascending sweep
    assert_equal [0.0, 0.0, 0.0, 45.0, 90.0, 135.0, 225.0, 270.0, 315.0, 180.0],
                 world.yaws
  end

  def test_new_chase_dir_keeps_ids_215_degree_typo
    ed, world = blocked_search(0)
    enemy = @edicts[2]
    enemy.origin = [-100.0, -100.0, 24.0] # d[1] = 180, d[2] = 270

    @mover.new_chase_dir(ed, enemy, 40.0)

    assert_equal 215.0, world.yaws.first
  end

  def test_new_chase_dir_takes_the_direct_diagonal_route
    ed = monster(1, origin: [0.0, 0.0, 24.0], yaw_speed: 360.0)
    world = TableWorld.new(@edicts, ledge_x: 1.0e9, actor: ed)
    with_world(world, rng: FakeRng.new(0))
    enemy = @edicts[2]
    enemy.origin = [100.0, 100.0, 24.0] # d[1] = 0, d[2] = 90

    @mover.new_chase_dir(ed, enemy, 40.0)

    assert_equal [45.0], world.yaws
    assert_equal 45.0, ed.ideal_yaw
  end

  def test_new_chase_dir_marks_partial_ground_when_nothing_works
    ed, = blocked_search(0)
    enemy = @edicts[2]
    enemy.origin = [100.0, 0.0, 24.0]

    @mover.new_chase_dir(ed, enemy, 40.0)

    assert_equal Quake::Server::FL_PARTIALGROUND,
                 ed.flags.to_i & Quake::Server::FL_PARTIALGROUND
  end

  def test_fix_check_bottom_sets_partial_ground
    with_world(OpenWorld.new(@edicts))
    ed = monster(1)

    @mover.fix_check_bottom(ed)

    assert_equal Quake::Server::FL_PARTIALGROUND,
                 ed.flags.to_i & Quake::Server::FL_PARTIALGROUND
  end

  # --- SV_CloseEnough / SV_MoveToGoal -----------------------------------

  def test_close_enough_compares_the_absolute_boxes
    with_world(OpenWorld.new(@edicts))
    ed = monster(1, absmin: [0.0, 0.0, 0.0], absmax: [10.0, 10.0, 10.0])
    goal = @edicts[2]
    goal.absmin = [20.0, 0.0, 0.0]
    goal.absmax = [30.0, 10.0, 10.0]

    assert @mover.close_enough(ed, goal, 20.0)
    refute @mover.close_enough(ed, goal, 5.0)
  end

  def test_move_to_goal_returns_zero_when_airborne
    world = TableWorld.new(@edicts)
    with_world(world)
    ed = monster(1, origin: [0.0, 0.0, 24.0], flags: 0.0)

    @mover.move_to_goal(ed, 40.0)

    assert_equal [0.0], @vm.returns
    assert_empty world.links
  end

  def test_move_to_goal_leaves_the_return_untouched_when_close_enough
    world = TableWorld.new(@edicts)
    with_world(world)
    ed = monster(1, origin: [0.0, 0.0, 24.0], enemy: 2, goalentity: 2,
                    absmin: [0.0, 0.0, 0.0], absmax: [10.0, 10.0, 10.0])
    goal = @edicts[2]
    goal.absmin = [12.0, 0.0, 0.0]
    goal.absmax = [20.0, 10.0, 10.0]

    @mover.move_to_goal(ed, 40.0)

    assert_empty @vm.returns
    assert_empty world.links
    assert_equal [0.0, 0.0, 24.0], ed.origin
  end

  def test_move_to_goal_steps_toward_the_goal
    world = TableWorld.new(@edicts)
    with_world(world, rng: FakeRng.new(0))
    ed = monster(1, origin: [0.0, 0.0, 24.0], goalentity: 2,
                    yaw_speed: 360.0, ideal_yaw: 0.0)
    goal = @edicts[2]
    goal.origin = [200.0, 0.0, 24.0]

    @mover.move_to_goal(ed, 40.0)

    assert_in_delta 40.0, ed.origin[0], 1e-6
    assert_empty @vm.returns
  end

  # --- PF_droptofloor ---------------------------------------------------

  def test_drop_to_floor_lands_the_entity_and_sets_onground
    with_world(bsp_world)
    ed = monster(1, origin: [FLOOR_ORIGIN[0], FLOOR_ORIGIN[1],
                             FLOOR_ORIGIN[2] + 30.0], flags: 0.0)

    assert @mover.drop_to_floor(ed)
    assert_in_delta FLOOR_ORIGIN[2], ed.origin[2], 0.1
    assert_equal Quake::Server::FL_ONGROUND,
                 ed.flags.to_i & Quake::Server::FL_ONGROUND
    assert_equal 0, ed.groundentity
    assert_equal [[1, false]], @server.world.links
  end

  def test_drop_to_floor_fails_with_nothing_underneath
    with_world(OpenWorld.new(@edicts))
    ed = monster(1, origin: [0.0, 0.0, 1000.0], flags: 0.0)

    refute @mover.drop_to_floor(ed)
    assert_equal 0, ed.flags.to_i & Quake::Server::FL_ONGROUND
  end

  # --- anglemod / PF_changeyaw ------------------------------------------

  def test_anglemod_wraps_like_the_c_version
    with_world(OpenWorld.new(@edicts))

    assert_in_delta 0.0, @mover.anglemod(0.0), 1e-4
    assert_in_delta 90.0, @mover.anglemod(450.0), 1e-2
    assert_in_delta 270.0, @mover.anglemod(-90.0), 1e-2
  end

  def test_change_yaw_takes_the_short_way_round
    with_world(OpenWorld.new(@edicts))
    ed = monster(1, angles: [0.0, 350.0, 0.0], ideal_yaw: 10.0,
                    yaw_speed: 5.0)

    @mover.change_yaw

    assert_in_delta 355.0, ed.angles[1], 1e-2
  end
end
