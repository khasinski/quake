# frozen_string_literal: true

require_relative "../test_helper"
require "quake/progs/program"
require "quake/progs/edicts"
require "quake/server/world"

# SV_* world/collision tests (world.c). Real e1m1 geometry plus synthetic
# edicts; the QuakeC side is stubbed by FakeVm so touch dispatch is observable
# without progs execution.
class ServerWorldTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  W = Quake::Server
  PLAYER_START = [480.0, -352.0, 88.0].freeze
  PLAYER_MINS = [-16.0, -16.0, -24.0].freeze
  PLAYER_MAXS = [16.0, 16.0, 32.0].freeze
  POINT = [0.0, 0.0, 0.0].freeze

  # Records the SV_TouchLinks dispatch instead of running progs.
  class FakeVm
    attr_accessor :self_edict, :other_edict
    attr_reader :calls, :globals

    def initialize
      @self_edict = nil
      @other_edict = nil
      @calls = []
      @globals = {}
    end

    def set_global(name, value)
      @globals[name] = value
    end

    def call(func, self_edict: nil, other_edict: nil)
      self.self_edict = self_edict
      self.other_edict = other_edict
      @calls << { func: func, self: self_edict, other: other_edict }
      nil
    end
  end

  # e1m1 and progs.dat are read-only here, so parse them once for the suite.
  def self.assets
    @assets ||= begin
      pak = Quake::Pak::Reader.new(PAK_PATH)
      level = Quake::Bsp::Reader.new(pak.read("maps/e1m1.bsp")).parse
      program = Quake::Progs::Program.new(pak.read("progs.dat"))
      pak.close
      [level, program]
    end
  end

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    @level, @program = self.class.assets

    @edicts = Quake::Progs::Edicts.new(@program)
    @edicts.num_edicts = 1
    world_ed = @edicts.world
    world_ed.free = false
    world_ed.solid = W::SOLID_BSP.to_f
    world_ed.movetype = W::MOVETYPE_PUSH.to_f
    world_ed.modelindex = 1.0

    @vm = FakeVm.new
    @world = W::World.new(level: @level, edicts: @edicts, program: @program, vm: @vm)
    @world.time = 1.0
  end

  # --- helpers -------------------------------------------------------------

  def spawn(solid:, origin:, mins: [-16.0, -16.0, -16.0], maxs: [16.0, 16.0, 16.0],
            flags: 0, touch: 0, movetype: W::MOVETYPE_NONE, modelindex: 0)
    ed = @edicts.alloc
    ed.origin = origin
    ed.mins = mins
    ed.maxs = maxs
    ed.size = [maxs[0] - mins[0], maxs[1] - mins[1], maxs[2] - mins[2]]
    ed.solid = solid.to_f
    ed.movetype = movetype.to_f
    ed.flags = flags.to_f
    ed.modelindex = modelindex.to_f
    ed.touch = touch
    ed
  end

  def absbox(ed)
    [ed.absmin, ed.absmax]
  end

  # --- SV_ClearWorld / SV_CreateAreaNode -----------------------------------

  def test_clear_world_builds_the_full_area_node_tree
    # AREA_DEPTH 4 -> 2^5 - 1 nodes (world.c:219-274)
    assert_equal 31, @world.area_nodes.size

    root = @world.area_nodes[0]
    # e1m1 is longer in Y than X, so the root splits on axis 1
    assert_equal 1, root.axis
    assert_in_delta 0.5 * (@level.models[0].maxs.y + @level.models[0].mins.y), root.dist

    leaves = @world.area_nodes.count { |n| n.axis == -1 }
    assert_equal 16, leaves
  end

  # --- SV_LinkEdict / SV_UnlinkEdict ---------------------------------------

  def test_link_and_unlink_round_trip
    ed = spawn(solid: W::SOLID_BBOX, origin: [480.0, 0.0, 100.0])

    @world.link_edict(ed)
    assert ed.area.linked?
    assert_includes @world.edicts_in_box([400.0, -100.0, 0.0], [560.0, 100.0, 200.0]), ed

    @world.unlink_edict(ed)
    refute ed.area.linked?
    refute_includes @world.edicts_in_box([400.0, -100.0, 0.0], [560.0, 100.0, 200.0]), ed

    # unlinking twice is a no-op, exactly like the C early-out
    @world.unlink_edict(ed)
    refute ed.area.linked?
  end

  def test_link_edict_relinks_instead_of_duplicating
    ed = spawn(solid: W::SOLID_BBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(ed)
    @world.link_edict(ed)

    found = @world.edicts_in_box([400.0, -100.0, 0.0], [560.0, 100.0, 200.0])
    assert_equal 1, found.count { |e| e.equal?(ed) }
  end

  def test_link_edict_expands_abs_box_by_one_unit
    ed = spawn(solid: W::SOLID_BBOX, origin: [100.0, 200.0, 300.0],
               mins: [-16.0, -16.0, -24.0], maxs: [16.0, 16.0, 32.0])
    @world.link_edict(ed)

    absmin, absmax = absbox(ed)
    assert_equal [83.0, 183.0, 275.0], absmin
    assert_equal [117.0, 217.0, 333.0], absmax
  end

  def test_link_edict_expands_items_by_fifteen_in_x_and_y_only
    ed = spawn(solid: W::SOLID_TRIGGER, origin: [100.0, 200.0, 300.0],
               mins: [-16.0, -16.0, -24.0], maxs: [16.0, 16.0, 32.0],
               flags: W::FL_ITEM)
    @world.link_edict(ed)

    absmin, absmax = absbox(ed)
    assert_equal [69.0, 169.0, 276.0], absmin
    assert_equal [131.0, 231.0, 332.0], absmax
  end

  def test_link_edict_skips_area_list_for_solid_not_but_still_sets_abs_box
    ed = spawn(solid: W::SOLID_NOT, origin: [480.0, 0.0, 100.0])
    @world.link_edict(ed)

    assert_equal [463.0, -17.0, 83.0], ed.absmin
    assert_nil ed.area
    refute_includes @world.edicts_in_box([400.0, -100.0, 0.0], [560.0, 100.0, 200.0]), ed
  end

  def test_link_edict_never_links_the_world
    @world.link_edict(@edicts.world)
    assert_nil @edicts.world.area
  end

  def test_link_edict_fills_the_leaf_list_for_entities_with_a_model
    ed = spawn(solid: W::SOLID_BBOX, origin: PLAYER_START.dup,
               mins: PLAYER_MINS.dup, maxs: PLAYER_MAXS.dup, modelindex: 5)
    @world.link_edict(ed)

    assert_operator ed.num_leafs, :>, 0
    assert_operator ed.num_leafs, :<=, W::MAX_ENT_LEAFS
    ed.num_leafs.times do |i|
      leafnum = ed.leafnums[i]
      assert_operator leafnum, :>=, 0
      refute_equal W::CONTENTS_SOLID, @level.leafs[leafnum + 1].contents
    end
  end

  def test_link_edict_skips_leaf_list_without_a_model
    ed = spawn(solid: W::SOLID_BBOX, origin: PLAYER_START.dup)
    @world.link_edict(ed)

    assert_equal 0, ed.num_leafs
  end

  # --- edicts_in_box / areanode traversal ----------------------------------

  def test_edicts_in_box_finds_an_entity_straddling_the_root_area_node
    split = @world.area_nodes[0].dist
    straddler = spawn(solid: W::SOLID_BBOX, origin: [480.0, split, 0.0],
                      mins: [-64.0, -64.0, -64.0], maxs: [64.0, 64.0, 64.0])
    far = spawn(solid: W::SOLID_BBOX, origin: [480.0, split + 900.0, 0.0])
    @world.link_edict(straddler)
    @world.link_edict(far)

    # the straddler sits in the root node's list, the far one deep in a child
    assert_same @world.area_nodes[0].solid_edicts, straddler.area.next_link
    refute_same @world.area_nodes[0].solid_edicts, far.area.next_link

    low = @world.edicts_in_box([400.0, split - 300.0, -100.0], [560.0, split - 20.0, 100.0])
    assert_includes low, straddler
    refute_includes low, far

    high = @world.edicts_in_box([400.0, split + 880.0, -100.0], [560.0, split + 920.0, 100.0])
    assert_includes high, far
    refute_includes high, straddler
  end

  def test_edicts_in_box_returns_triggers_as_well_as_solids
    trigger = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 7)
    solid = spawn(solid: W::SOLID_BBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(trigger)
    @world.link_edict(solid)

    found = @world.edicts_in_box([400.0, -100.0, 0.0], [560.0, 100.0, 200.0])
    assert_includes found, trigger
    assert_includes found, solid
  end

  # --- SV_HullForEntity ----------------------------------------------------

  def test_hull_for_entity_picks_hull_zero_for_a_point_sized_box
    hull, offset = @world.hull_for_entity(@edicts.world, POINT.dup, POINT.dup)

    assert_equal @level.models[0].head_nodes[0], hull.first_clipnode
    assert_equal @level.nodes.size, hull.clipnodes.size # Mod_MakeHull0
    assert_equal [0.0, 0.0, 0.0], offset
  end

  def test_hull_for_entity_picks_hull_one_for_a_player_sized_box
    hull, offset = @world.hull_for_entity(@edicts.world, PLAYER_MINS.dup, PLAYER_MAXS.dup)

    assert_equal @level.models[0].head_nodes[1], hull.first_clipnode
    assert_same @level.clipnodes, hull.clipnodes
    assert_equal [-16.0, -16.0, -24.0], hull.clip_mins
    # offset = hull->clip_mins - mins + ent->v.origin
    assert_equal [0.0, 0.0, 0.0], offset
  end

  def test_hull_for_entity_picks_hull_two_for_a_big_box_and_offsets_by_clip_mins
    hull, offset = @world.hull_for_entity(@edicts.world,
                                          [-32.0, -32.0, -24.0], [32.0, 32.0, 64.0])

    assert_equal @level.models[0].head_nodes[2], hull.first_clipnode
    assert_equal [-32.0, -32.0, -24.0], hull.clip_mins
    assert_equal [0.0, 0.0, 0.0], offset

    # a mismatched test box shifts the trace by clip_mins - mins
    _, shifted = @world.hull_for_entity(@edicts.world, [-40.0, -32.0, -24.0], [40.0, 32.0, 64.0])
    assert_equal [8.0, 0.0, 0.0], shifted
  end

  def test_hull_for_entity_uses_a_box_hull_for_non_bsp_entities
    ed = spawn(solid: W::SOLID_BBOX, origin: [10.0, 20.0, 30.0],
               mins: [-16.0, -16.0, -24.0], maxs: [16.0, 16.0, 32.0])

    hull, offset = @world.hull_for_entity(ed, PLAYER_MINS.dup, PLAYER_MAXS.dup)

    assert_equal 6, hull.clipnodes.size # SV_HullForBox
    assert_equal [10.0, 20.0, 30.0], offset
    # hullmins = ent.mins - maxs, hullmaxs = ent.maxs - mins
    assert_equal [32.0, -32.0, 32.0, -32.0, 56.0, -56.0], hull.planes.map(&:dist)
  end

  def test_hull_for_entity_rejects_solid_bsp_without_movetype_push
    ed = spawn(solid: W::SOLID_BSP, origin: [0.0, 0.0, 0.0],
               movetype: W::MOVETYPE_NONE, modelindex: 2)

    error = assert_raises(RuntimeError) do
      @world.hull_for_entity(ed, POINT.dup, POINT.dup)
    end
    assert_equal "SOLID_BSP without MOVETYPE_PUSH", error.message
  end

  # --- SV_Move against the world -------------------------------------------

  def test_point_trace_hits_a_known_e1m1_wall
    start = [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0]
    stop = [start[0] + 2000.0, start[1], start[2]]

    trace = @world.move(start, POINT.dup, POINT.dup, stop, :normal, nil)

    refute trace.allsolid
    refute trace.startsolid
    assert_operator trace.fraction, :<, 1.0
    # wall plane at x = 552, backed off by DIST_EPSILON (1/32)
    assert_in_delta 552.0 - W::DIST_EPSILON, trace.endpos[0], 1e-3
    assert_equal [-1.0, -0.0, 0.0], trace.plane_normal
    assert_same @edicts.world, trace.ent
  end

  def test_open_move_reports_no_impact
    start = [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0]
    stop = [start[0], start[1] + 400.0, start[2]]

    trace = @world.move(start, POINT.dup, POINT.dup, stop, :normal, nil)

    assert_in_delta 1.0, trace.fraction
    assert_equal stop, trace.endpos
    assert_nil trace.ent
    refute trace.allsolid
  end

  def test_move_outside_the_map_is_all_solid
    trace = @world.move([-5000.0, -5000.0, -5000.0], POINT.dup, POINT.dup,
                        [-5000.0, -5000.0, -4900.0], :normal, nil)

    assert trace.allsolid
    assert trace.startsolid
  end

  # --- SV_ClipToLinks ------------------------------------------------------

  def test_solid_slidebox_blocks_a_normal_move_but_not_nomonsters
    start = [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0]
    stop = [start[0], start[1] + 400.0, start[2]]
    blocker = spawn(solid: W::SOLID_SLIDEBOX, origin: [start[0], start[1] + 200.0, start[2]])
    @world.link_edict(blocker)

    normal = @world.move(start, POINT.dup, POINT.dup, stop, :normal, nil)
    assert_operator normal.fraction, :<, 1.0
    assert_same blocker, normal.ent

    nomonsters = @world.move(start, POINT.dup, POINT.dup, stop, :nomonsters, nil)
    assert_in_delta 1.0, nomonsters.fraction
    assert_nil nomonsters.ent
  end

  def test_solid_trigger_never_blocks_a_move
    start = [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0]
    stop = [start[0], start[1] + 400.0, start[2]]
    trigger = spawn(solid: W::SOLID_TRIGGER, origin: [start[0], start[1] + 200.0, start[2]],
                    touch: 9)
    @world.link_edict(trigger)

    trace = @world.move(start, POINT.dup, POINT.dup, stop, :normal, nil)

    assert_in_delta 1.0, trace.fraction
    assert_nil trace.ent
  end

  def test_move_skips_the_pass_edict_and_its_owner_chain
    start = [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0]
    stop = [start[0], start[1] + 400.0, start[2]]
    owner = spawn(solid: W::SOLID_SLIDEBOX, origin: [start[0], start[1] + 200.0, start[2]])
    @world.link_edict(owner)
    missile = spawn(solid: W::SOLID_BBOX, origin: start.dup)
    missile.owner = owner.num

    assert_same owner, @world.move(start, POINT.dup, POINT.dup, stop, :normal, nil).ent
    assert_nil @world.move(start, POINT.dup, POINT.dup, stop, :normal, missile).ent
    assert_nil @world.move(start, POINT.dup, POINT.dup, stop, :normal, owner).ent
  end

  def test_move_missile_uses_the_fifteen_unit_monster_box
    start = [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0]
    stop = [start[0], start[1] + 400.0, start[2]]
    # 20 units off the path: a point move misses, a MOVE_MISSILE monster box hits
    monster = spawn(solid: W::SOLID_SLIDEBOX,
                    origin: [start[0] + 20.0, start[1] + 200.0, start[2]],
                    mins: [-8.0, -8.0, -8.0], maxs: [8.0, 8.0, 8.0],
                    flags: W::FL_MONSTER)
    @world.link_edict(monster)

    assert_in_delta 1.0, @world.move(start, POINT.dup, POINT.dup, stop, :normal, nil).fraction

    missile = @world.move(start, POINT.dup, POINT.dup, stop, :missile, nil)
    assert_operator missile.fraction, :<, 1.0
    assert_same monster, missile.ent
  end

  # --- SV_TestEntityPosition ----------------------------------------------

  def test_test_entity_position_detects_being_stuck_in_the_world
    stuck = spawn(solid: W::SOLID_BBOX, origin: [-5000.0, -5000.0, -5000.0],
                  mins: PLAYER_MINS.dup, maxs: PLAYER_MAXS.dup)
    @world.link_edict(stuck)

    assert_same @edicts.world, @world.test_entity_position(stuck)
  end

  def test_test_entity_position_is_nil_in_open_space
    free = spawn(solid: W::SOLID_BBOX,
                 origin: [PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 8.0],
                 mins: PLAYER_MINS.dup, maxs: PLAYER_MAXS.dup)
    @world.link_edict(free)

    assert_nil @world.test_entity_position(free)
  end

  # --- SV_PointContents ----------------------------------------------------

  def test_point_contents_in_open_air
    assert_equal W::CONTENTS_EMPTY,
                 @world.point_contents([PLAYER_START[0], PLAYER_START[1], PLAYER_START[2] + 24.0])
  end

  def test_point_contents_inside_e1m1_water
    # centre of the water leaf under the slipgate approach
    assert_equal W::CONTENTS_WATER, @world.point_contents([1312.0, 1100.0, -368.0])
  end

  def test_point_contents_outside_the_map_is_solid
    assert_equal W::CONTENTS_SOLID, @world.point_contents([-5000.0, -5000.0, -5000.0])
  end

  # --- SV_TouchLinks -------------------------------------------------------

  def test_touch_links_fires_once_per_link_with_self_and_other_set
    trigger = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0],
                    mins: [-32.0, -32.0, -32.0], maxs: [32.0, 32.0, 32.0], touch: 42)
    @world.link_edict(trigger)

    mover = spawn(solid: W::SOLID_SLIDEBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(mover, touch_triggers: true)

    assert_equal 1, @vm.calls.size
    call = @vm.calls.first
    assert_equal 42, call[:func]
    assert_same trigger, call[:self]
    assert_same mover, call[:other]
    assert_equal 1.0, @vm.globals["time"]

    # a second link is a second touch, one call each time
    @world.link_edict(mover, touch_triggers: true)
    assert_equal 2, @vm.calls.size
  end

  def test_touch_links_restores_self_and_other
    outer_self = spawn(solid: W::SOLID_NOT, origin: [0.0, 0.0, 0.0])
    outer_other = spawn(solid: W::SOLID_NOT, origin: [0.0, 0.0, 0.0])
    @vm.self_edict = outer_self
    @vm.other_edict = outer_other

    trigger = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 42)
    @world.link_edict(trigger)
    mover = spawn(solid: W::SOLID_SLIDEBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(mover, touch_triggers: true)

    assert_equal 1, @vm.calls.size
    assert_same outer_self, @vm.self_edict
    assert_same outer_other, @vm.other_edict
  end

  def test_touch_links_skips_non_overlapping_untouchable_and_freed_triggers
    near = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 1)
    far = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 900.0, 100.0], touch: 2)
    no_touch = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 0)
    freed = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 3)
    [near, far, no_touch, freed].each { |e| @world.link_edict(e) }
    freed.free = true

    mover = spawn(solid: W::SOLID_SLIDEBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(mover, touch_triggers: true)

    assert_equal [1], @vm.calls.map { |c| c[:func] }
  end

  def test_touch_links_never_touches_the_moving_entity_itself
    mover = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 5)
    @world.link_edict(mover, touch_triggers: true)

    assert_empty @vm.calls
  end

  def test_a_trigger_that_unlinks_itself_does_not_break_the_touch_walk
    world = @world
    first = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 11)
    second = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 12)
    @world.link_edict(first)
    @world.link_edict(second)

    # SV_TouchLinks fixes the loop's `next` pointer through sv_link_next when a
    # touch function unlinks the entity we are standing on (world.c:286-289).
    @vm.define_singleton_method(:call) do |func, self_edict: nil, other_edict: nil|
      @calls << { func: func, self: self_edict, other: other_edict }
      world.unlink_edict(self_edict)
      world.unlink_edict(other_edict)
      nil
    end

    mover = spawn(solid: W::SOLID_SLIDEBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(mover, touch_triggers: true)

    assert_equal [11, 12], @vm.calls.map { |c| c[:func] }
  end

  def test_touch_dispatch_is_reentrancy_guarded
    world = @world
    trigger = spawn(solid: W::SOLID_TRIGGER, origin: [480.0, 0.0, 100.0], touch: 21)
    @world.link_edict(trigger)
    mover = spawn(solid: W::SOLID_SLIDEBOX, origin: [480.0, 0.0, 100.0])

    @vm.define_singleton_method(:call) do |func, self_edict: nil, other_edict: nil|
      @calls << { func: func, self: self_edict, other: other_edict }
      world.link_edict(other_edict, touch_triggers: true) if @calls.size < 10
      nil
    end

    @world.link_edict(mover, touch_triggers: true)

    assert_equal 1, @vm.calls.size
  end

  def test_clear_drops_every_link
    ed = spawn(solid: W::SOLID_BBOX, origin: [480.0, 0.0, 100.0])
    @world.link_edict(ed)

    @world.clear

    assert_nil ed.area
    assert_empty @world.edicts_in_box([-4000.0, -4000.0, -4000.0], [4000.0, 4000.0, 4000.0])
  end
end
