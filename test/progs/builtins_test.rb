# frozen_string_literal: true

require_relative "../test_helper"
require "quake/progs/program"
require "quake/progs/edicts"
require "quake/progs/builtins"

# The builtin table talks to two collaborators only: the VM (globals,
# parameters, strings) and the host (every engine service). Both are faked here
# so the semantics can be checked without the interpreter or the server.
class ProgsBuiltinsTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  # Stands in for Quake::Server::Trace until the world layer lands.
  Trace = Struct.new(:allsolid, :startsolid, :inopen, :inwater, :fraction,
                     :endpos, :plane_normal, :plane_dist, :ent,
                     keyword_init: true)

  # Records SV_LinkEdict / SV_Move traffic.
  class FakeWorld
    attr_reader :linked, :unlinked
    attr_accessor :trace, :contents

    def initialize
      @linked = []
      @unlinked = []
      @contents = -1
    end

    def link_edict(ed, touch_triggers: false)
      @linked << [ed.num, touch_triggers]
    end

    def unlink_edict(ed)
      @unlinked << ed.num
    end

    def move(*_args)
      @trace
    end

    def point_contents(_point)
      @contents
    end
  end

  # Implements the host protocol from the interface contract, recording every
  # call as [method, *args].
  class FakeHost
    attr_reader :calls
    attr_accessor :world, :loading, :max_clients, :models, :sounds, :aim_dir,
                  :walk_move_result, :drop_result, :bottom_result, :client,
                  :cvars

    def initialize
      @calls = []
      @world = FakeWorld.new
      @loading = true
      @max_clients = 1
      @models = {} # name => [index, mins, maxs]
      @sounds = {} # name => index
      @aim_dir = [1.0, 0.0, 0.0]
      @walk_move_result = true
      @drop_result = true
      @bottom_result = true
      @client = nil
      @cvars = {}
    end

    def loading?
      @loading
    end

    def calls_to(name)
      @calls.select { |c| c.first == name }
    end

    def model_index(name)
      @models[name]&.first
    end

    def model_bounds(name)
      entry = @models[name]
      entry && [entry[1], entry[2]]
    end

    def sound_index(name)
      @sounds[name]
    end

    def precache_model(name)
      @calls << [:precache_model, name]
      @models[name] ||= [@models.size, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
      @models[name].first
    end

    def precache_sound(name)
      @calls << [:precache_sound, name]
      @sounds[name] ||= @sounds.size
    end

    def precache_file(name)
      @calls << [:precache_file, name]
      0
    end

    def cvar(name)
      @calls << [:cvar, name]
      @cvars[name]
    end

    def cvar_set(name, value)
      @calls << [:cvar_set, name, value]
      @cvars[name] = value.to_f
    end

    def aim(ed, speed)
      @calls << [:aim, ed.num, speed]
      @aim_dir
    end

    def walk_move(ed, yaw, dist)
      @calls << [:walk_move, ed.num, yaw, dist]
      @walk_move_result
    end

    def drop_to_floor(ed)
      @calls << [:drop_to_floor, ed.num]
      @drop_result
    end

    def check_bottom(ed)
      @calls << [:check_bottom, ed.num]
      @bottom_result
    end

    def check_client
      @calls << [:check_client]
      @client
    end

    def entity_print(ed)
      "edict #{ed.num}\n"
    end

    %i[start_sound ambient_sound spawn_particle lightstyle bprint sprint
       centerprint dprint stuffcmd localcmd changelevel make_static
       set_spawn_parms move_to_goal error obj_error write_message].each do |name|
      define_method(name) { |*args| @calls << [name, *args] }
    end
  end

  # Minimal Quake::Progs::Vm stand-in: globals live in a real array indexed by
  # the real program's offsets, parameters go through OFS_PARM0 + i * 3.
  class FakeVm
    attr_reader :program, :edicts, :globals
    attr_accessor :argc, :trace

    def initialize(program, edicts)
      @program = program
      @edicts = edicts
      @globals = program.initial_globals.dup
      @runtime_strings = []
      @argc = 0
      @trace = false
    end

    def gf(ofs)
      @globals[ofs].to_f
    end

    def gi(ofs)
      @globals[ofs].to_i
    end

    def gv(ofs)
      @globals[ofs, 3].map(&:to_f)
    end

    def set_gf(ofs, value)
      @globals[ofs] = value.to_f
    end

    def set_gi(ofs, value)
      @globals[ofs] = value.to_i
    end

    def set_gv(ofs, vec)
      @globals[ofs] = vec[0].to_f
      @globals[ofs + 1] = vec[1].to_f
      @globals[ofs + 2] = vec[2].to_f
    end

    def global(name)
      @globals[@program.global_offset(name)]
    end

    def set_global(name, value)
      @globals[@program.global_offset(name)] = value
    end

    def self_edict
      @edicts[gi(@program.global_offset("self"))]
    end

    def self_edict=(ed)
      set_gi(@program.global_offset("self"), ed.num)
    end

    def param_float(index)
      @globals[Quake::Progs.parm_ofs(index)].to_f
    end

    def param_int(index)
      @globals[Quake::Progs.parm_ofs(index)].to_i
    end

    def param_vector(index)
      gv(Quake::Progs.parm_ofs(index))
    end

    def param_string(index)
      string(param_int(index))
    end

    def param_edict(index)
      @edicts[param_int(index)]
    end

    # Accepts Arrays as vectors, Edicts as entity references, Strings as
    # interned string handles and anything else as a raw word.
    def params=(args)
      @argc = args.size
      args.each_with_index do |value, i|
        ofs = Quake::Progs.parm_ofs(i)
        case value
        when Array then set_gv(ofs, value)
        when Quake::Progs::Edict then @globals[ofs] = value.num
        when String then @globals[ofs] = intern(value)
        else @globals[ofs] = value
        end
      end
    end

    def return_float(value)
      @globals[Quake::Progs::OFS_RETURN] = value.to_f
    end

    def return_int(value)
      @globals[Quake::Progs::OFS_RETURN] = value.to_i
    end

    def return_string(handle)
      @globals[Quake::Progs::OFS_RETURN] = handle
    end

    def return_edict(ed)
      @globals[Quake::Progs::OFS_RETURN] = ed.num
    end

    def return_vector(vec)
      set_gv(Quake::Progs::OFS_RETURN, vec)
    end

    def ret_float
      @globals[Quake::Progs::OFS_RETURN].to_f
    end

    def ret_int
      @globals[Quake::Progs::OFS_RETURN].to_i
    end

    def ret_vector
      gv(Quake::Progs::OFS_RETURN)
    end

    def ret_edict
      @edicts[ret_int]
    end

    def ret_string
      string(ret_int)
    end

    def string(handle)
      return @runtime_strings[-handle - 1] if handle.negative?

      @program.string(handle)
    end

    def intern(str)
      @runtime_strings << str
      -@runtime_strings.size
    end
  end

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
    @pak = Quake::Pak::Reader.new(PAK_PATH)
    @program = Quake::Progs::Program.new(@pak.read("progs.dat"))
    @edicts = Quake::Progs::Edicts.new(@program)
    @edicts.num_edicts = 1 # world only, like SV_SpawnServer
    @edicts.world.clear
    @fields = @edicts.fields
    @host = FakeHost.new
    @vm = FakeVm.new(@program, @edicts)
    @builtins = Quake::Progs::Builtins.new(@host)
  end

  def teardown
    @pak&.close
  end

  def call(number, *args)
    @vm.params = args
    @builtins.call(number, @vm)
  end

  def spawn(classname: nil, origin: [0.0, 0.0, 0.0], solid: 2.0)
    ed = @edicts.alloc
    ed.set_vector(@fields.origin, origin)
    ed.set(@fields.solid, solid)
    ed.set(@fields.classname, @vm.intern(classname)) if classname
    ed
  end

  # ------------------------------------------------------------------
  # table
  # ------------------------------------------------------------------

  CALLED_BY_PROGS = [1, 2, 3, 4, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17,
                     18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31,
                     32, 34, 35, 36, 37, 38, 40, 41, 43, 44, 45, 46, 47, 48,
                     49, 51, 52, 53, 54, 55, 56, 57, 58, 59, 67, 68, 69, 70,
                     72, 73, 74, 75, 76, 77, 78].freeze

  # PF_Fixme slots in the NQ table (pr_cmds.c:1984-2098)
  FIXME_SLOTS = [0, 5, 33, 39, 42, 50, 60, 61, 62, 63, 64, 65, 66, 71].freeze

  def test_table_matches_the_netquake_slot_layout
    table = Quake::Progs::Builtins::TABLE

    assert_equal 79, table.length
    assert_equal :pf_makevectors, table[1]
    assert_equal :pf_random, table[7]
    assert_equal :pf_traceline, table[16]
    assert_equal :pf_findradius, table[22]
    assert_equal :pf_changeyaw, table[49]
    assert_equal :pf_movetogoal, table[67]
    assert_equal :pf_setspawnparms, table[78]
  end

  def test_every_builtin_progs_dat_calls_is_implemented
    assert_equal 65, CALLED_BY_PROGS.size
    CALLED_BY_PROGS.each do |number|
      assert @builtins.implemented?(number), "builtin ##{number} missing"
      assert Quake::Progs::Builtins::NAMES.key?(number), "builtin ##{number} unnamed"
    end
  end

  def test_fixme_slots_raise_like_pf_fixme
    FIXME_SLOTS.each do |number|
      refute @builtins.implemented?(number)
      error = assert_raises(Quake::Progs::ExecutionError) { @builtins.call(number, @vm) }
      assert_equal "PF_Fixme: unimplemented builtin ##{number}", error.message
    end
    assert_raises(Quake::Progs::ExecutionError) { @builtins.call(200, @vm) }
  end

  # ------------------------------------------------------------------
  # maths
  # ------------------------------------------------------------------

  def vectors
    [@vm.gv(@program.global_offset("v_forward")),
     @vm.gv(@program.global_offset("v_right")),
     @vm.gv(@program.global_offset("v_up"))]
  end

  def assert_vector(expected, actual, delta = 1e-6)
    3.times { |i| assert_in_delta expected[i], actual[i], delta, "component #{i} of #{actual}" }
  end

  def test_makevectors_yaw
    call(1, [0.0, 90.0, 0.0])
    forward, right, up = vectors
    assert_vector [0.0, 1.0, 0.0], forward
    assert_vector [1.0, 0.0, 0.0], right # left-handed: +yaw right is +X
    assert_vector [0.0, 0.0, 1.0], up
  end

  def test_makevectors_pitch_is_negated
    call(1, [90.0, 0.0, 0.0])
    forward, right, up = vectors
    assert_vector [0.0, 0.0, -1.0], forward
    assert_vector [0.0, -1.0, 0.0], right
    assert_vector [1.0, 0.0, 0.0], up
  end

  def test_makevectors_roll
    call(1, [0.0, 0.0, 90.0])
    forward, right, up = vectors
    assert_vector [1.0, 0.0, 0.0], forward
    assert_vector [0.0, 0.0, -1.0], right
    assert_vector [0.0, -1.0, 0.0], up
  end

  def test_vectoangles_uses_positive_pitch_and_truncates
    call(51, [0.0, 0.0, 1.0])
    assert_equal [90.0, 0.0, 0.0], @vm.ret_vector

    call(51, [0.0, 0.0, -1.0])
    assert_equal [270.0, 0.0, 0.0], @vm.ret_vector

    call(51, [-1.0, 0.0, 0.0])
    assert_equal [0.0, 180.0, 0.0], @vm.ret_vector

    # atan2(1,1) is 45 exactly; atan2(0.1,1) is 5.71 and truncates to 5
    call(51, [1.0, 0.0, 1.0])
    assert_equal [45.0, 0.0, 0.0], @vm.ret_vector

    call(51, [1.0, 0.0, 0.1])
    assert_equal [5.0, 0.0, 0.0], @vm.ret_vector

    # downwards wraps by +360 after the truncation
    call(51, [1.0, 0.0, -1.0])
    assert_equal [315.0, 0.0, 0.0], @vm.ret_vector
  end

  def test_vectoyaw_truncates_and_wraps
    call(13, [0.0, 0.0, 0.0])
    assert_in_delta 0.0, @vm.ret_float

    call(13, [-1.0, -1.0, 0.0])
    assert_in_delta 225.0, @vm.ret_float

    call(13, [1.0, 0.1, 0.0])
    assert_in_delta 5.0, @vm.ret_float
  end

  def test_anglemod_is_16_bit_quantized
    quantized = (360.0 / 65_536) * ((-1.0 * (65_536 / 360.0)).to_i & 65_535)

    assert_in_delta quantized, Quake::Progs::Builtins.anglemod(-1.0), 1e-9
    assert_in_delta 0.0, Quake::Progs::Builtins.anglemod(0.0), 1e-9
    assert_in_delta 0.0, Quake::Progs::Builtins.anglemod(360.0), 1e-9
    assert_in_delta 90.0, Quake::Progs::Builtins.anglemod(90.0), 0.01
    assert_in_delta 10.0, Quake::Progs::Builtins.anglemod(370.0), 0.01
    assert_in_delta 350.0, Quake::Progs::Builtins.anglemod(-10.0), 0.01
    # 90 lands on an exact 16-bit step, 1 degree does not
    assert_in_delta 0.99975, Quake::Progs::Builtins.anglemod(1.0), 1e-5
    refute_equal 1.0, Quake::Progs::Builtins.anglemod(1.0)
  end

  def test_changeyaw_wraps_the_short_way
    ed = spawn
    @vm.self_edict = ed
    ed.set(@fields.angles + 1, 350.0)
    ed.set(@fields.ideal_yaw, 10.0)
    ed.set(@fields.yaw_speed, 20.0)

    call(49)
    assert_in_delta 10.0, ed.get(@fields.angles + 1), 0.02
  end

  def test_changeyaw_clamps_to_yaw_speed
    ed = spawn
    @vm.self_edict = ed
    ed.set(@fields.angles + 1, 0.0)
    ed.set(@fields.ideal_yaw, 170.0)
    ed.set(@fields.yaw_speed, 20.0)

    call(49)
    assert_in_delta 20.0, ed.get(@fields.angles + 1), 0.02

    # exactly 180 away turns the other way: move >= 180 subtracts a full turn
    ed.set(@fields.angles + 1, 0.0)
    ed.set(@fields.ideal_yaw, 180.0)
    call(49)
    assert_in_delta 340.0, ed.get(@fields.angles + 1), 0.02

    # negative direction: 10 -> 350 goes down through zero, not up
    ed.set(@fields.angles + 1, 10.0)
    ed.set(@fields.ideal_yaw, 350.0)
    call(49)
    assert_in_delta 350.0, ed.get(@fields.angles + 1), 0.02
  end

  def test_changeyaw_leaves_matching_angles_alone
    ed = spawn
    @vm.self_edict = ed
    exact = Quake::Progs::Builtins.anglemod(90.0)
    ed.set(@fields.angles + 1, exact)
    ed.set(@fields.ideal_yaw, exact)
    ed.set(@fields.yaw_speed, 20.0)

    call(49)
    assert_equal exact, ed.get(@fields.angles + 1)
  end

  def test_rint_rounds_half_away_from_zero
    { 2.5 => 3.0, 2.4 => 2.0, 1.5 => 2.0, 0.5 => 1.0, -0.5 => -1.0, -1.5 => -2.0,
      -2.5 => -3.0, -2.4 => -2.0, -2.6 => -3.0, 0.0 => 0.0 }.each do |input, expected|
      call(36, input)
      assert_in_delta expected, @vm.ret_float, 1e-9, "rint(#{input})"
    end
  end

  def test_floor_ceil_fabs_vlen_normalize
    call(37, -2.5)
    assert_in_delta(-3.0, @vm.ret_float)
    call(38, -2.5)
    assert_in_delta(-2.0, @vm.ret_float)
    call(43, -7.25)
    assert_in_delta 7.25, @vm.ret_float

    call(12, [3.0, 4.0, 0.0])
    assert_in_delta 5.0, @vm.ret_float

    call(9, [0.0, 3.0, 4.0])
    assert_vector [0.0, 0.6, 0.8], @vm.ret_vector
    call(9, [0.0, 0.0, 0.0])
    assert_vector [0.0, 0.0, 0.0], @vm.ret_vector
  end

  def test_random_is_in_the_inclusive_unit_range
    values = Array.new(500) do
      call(7)
      @vm.ret_float
    end
    values.each do |v|
      assert_operator v, :>=, 0.0
      assert_operator v, :<=, 1.0
      # every draw is a multiple of 1/32767
      assert_in_delta v, (v * 32_767).round / 32_767.0, 1e-9
    end
    assert_operator values.uniq.size, :>, 100
  end

  def test_ftos_and_vtos_formats
    call(26, 3.0)
    assert_equal "3", @vm.ret_string
    call(26, -12.0)
    assert_equal "-12", @vm.ret_string
    call(26, 2.25)
    assert_equal "  2.2", @vm.ret_string # %5.1f
    call(26, 1.75)
    assert_equal "  1.8", @vm.ret_string

    call(27, [1.0, -2.5, 30.0])
    assert_equal "'  1.0  -2.5  30.0'", @vm.ret_string
  end

  # ------------------------------------------------------------------
  # entities
  # ------------------------------------------------------------------

  def test_spawn_and_remove
    call(14)
    ed = @vm.ret_edict
    assert_equal 1, ed.num
    refute_predicate ed, :free?

    call(15, ed)
    assert_predicate ed, :free?
    assert_equal [1], @host.world.unlinked # ED_Free unlinks first
  end

  def test_find_scans_forward_and_returns_world_on_a_miss
    a = spawn(classname: "item_health")
    b = spawn(classname: "monster_army")
    c = spawn(classname: "monster_army")
    field = @fields.classname

    call(18, @edicts.world, field, "monster_army")
    assert_equal b.num, @vm.ret_edict.num

    call(18, b, field, "monster_army")
    assert_equal c.num, @vm.ret_edict.num

    call(18, c, field, "monster_army")
    assert_equal 0, @vm.ret_edict.num

    call(18, @edicts.world, field, "item_health")
    assert_equal a.num, @vm.ret_edict.num

    call(18, @edicts.world, field, "nothing_like_this")
    assert_equal 0, @vm.ret_edict.num
  end

  def test_find_skips_free_edicts
    spawn(classname: "monster_army")
    keep = spawn(classname: "monster_army")
    @edicts.free(@edicts[1])

    call(18, @edicts.world, @fields.classname, "monster_army")
    assert_equal keep.num, @vm.ret_edict.num
  end

  def test_findradius_measures_to_the_bbox_centre
    near = spawn(origin: [0.0, 0.0, 0.0])
    far = spawn(origin: [100.0, 0.0, 0.0])
    # the bbox centre pulls this one inside the radius even though its origin
    # is 60 units out
    offset = spawn(origin: [60.0, 0.0, 0.0])
    offset.set_vector(@fields.mins, [-40.0, 0.0, 0.0])
    offset.set_vector(@fields.maxs, [-20.0, 0.0, 0.0])

    call(22, [0.0, 0.0, 0.0], 50.0)

    chain = @vm.ret_edict
    assert_equal offset.num, chain.num, "chain head is the highest matching edict"
    order = []
    until chain.num.zero?
      order << chain.num
      chain = @edicts[chain.get(@fields.chain).to_i]
    end
    assert_equal [offset.num, near.num], order # descending, world terminated
    refute_includes order, far.num
  end

  def test_findradius_skips_solid_not_and_free_edicts
    solid = spawn(origin: [1.0, 0.0, 0.0], solid: 2.0)
    spawn(origin: [1.0, 0.0, 0.0], solid: 0.0)
    freed = spawn(origin: [1.0, 0.0, 0.0], solid: 2.0)
    @edicts.free(freed)

    call(22, [0.0, 0.0, 0.0], 50.0)
    assert_equal solid.num, @vm.ret_edict.num
    assert_equal 0, solid.get(@fields.chain).to_i
  end

  def test_nextent_walks_allocated_edicts_and_stops_at_world
    a = spawn
    b = spawn
    @edicts.free(a)

    call(47, @edicts.world)
    assert_equal b.num, @vm.ret_edict.num

    call(47, b)
    assert_equal 0, @vm.ret_edict.num
  end

  def test_makestatic_frees_the_edict
    ed = spawn
    call(69, ed)
    assert_equal [[:make_static, ed]], @host.calls_to(:make_static)
    assert_predicate ed, :free?
    assert_includes @host.world.unlinked, ed.num
  end

  def test_objerror_frees_self_and_raises
    ed = spawn
    @vm.self_edict = ed
    @vm.params = ["broken ", "monster"]

    error = assert_raises(Quake::Progs::ExecutionError) { @builtins.call(11, @vm) }
    assert_match(/broken monster/, error.message)
    assert_predicate ed, :free?
    assert_equal 1, @host.calls_to(:obj_error).size
  end

  def test_error_raises_without_freeing
    ed = spawn
    @vm.self_edict = ed
    @vm.params = ["fatal"]

    assert_raises(Quake::Progs::ExecutionError) { @builtins.call(10, @vm) }
    refute_predicate ed, :free?
    assert_equal 1, @host.calls_to(:error).size
  end

  # ------------------------------------------------------------------
  # sizes and models
  # ------------------------------------------------------------------

  def test_setorigin_moves_and_relinks
    ed = spawn
    call(2, ed, [8.0, -16.0, 32.0])
    assert_equal [8.0, -16.0, 32.0], ed.get_vector(@fields.origin)
    assert_equal [[ed.num, false]], @host.world.linked
  end

  def test_setsize_sets_size_and_relinks
    ed = spawn
    call(4, ed, [-16.0, -16.0, -24.0], [16.0, 16.0, 32.0])

    assert_equal [-16.0, -16.0, -24.0], ed.get_vector(@fields.mins)
    assert_equal [16.0, 16.0, 32.0], ed.get_vector(@fields.maxs)
    assert_equal [32.0, 32.0, 56.0], ed.get_vector(@fields.size)
    assert_equal [[ed.num, false]], @host.world.linked
  end

  def test_setsize_rejects_backwards_bounds
    ed = spawn
    error = assert_raises(Quake::Progs::ExecutionError) do
      call(4, ed, [0.0, 0.0, 8.0], [16.0, 16.0, 0.0])
    end
    assert_match(/backwards mins\/maxs/, error.message)
    assert_empty @host.world.linked
  end

  def test_setmodel_uses_the_precache_list_and_model_bounds
    @host.models["progs/player.mdl"] = [3, [-16.0, -16.0, -24.0], [16.0, 16.0, 32.0]]
    ed = spawn
    call(3, ed, "progs/player.mdl")

    assert_in_delta 3.0, ed.get(@fields.modelindex)
    assert_equal "progs/player.mdl", @vm.string(ed.get(@fields.model).to_i)
    assert_equal [-16.0, -16.0, -24.0], ed.get_vector(@fields.mins)
    assert_equal [32.0, 32.0, 56.0], ed.get_vector(@fields.size)
    assert_equal [[ed.num, false]], @host.world.linked
  end

  def test_setmodel_errors_when_not_precached
    ed = spawn
    error = assert_raises(Quake::Progs::ExecutionError) { call(3, ed, "progs/nope.mdl") }
    assert_match(%r{no precache: progs/nope\.mdl}, error.message)
  end

  def test_setmodel_turns_a_host_model_index_error_into_the_quakec_error
    host = Class.new(FakeHost) do
      def model_index(name)
        raise Quake::Progs::Error, "SV_ModelIndex: model #{name} not precached"
      end
    end.new
    @builtins = Quake::Progs::Builtins.new(host)

    ed = spawn
    error = assert_raises(Quake::Progs::ExecutionError) { call(3, ed, "progs/nope.mdl") }
    assert_match(%r{no precache: progs/nope\.mdl}, error.message)
  end

  # ------------------------------------------------------------------
  # precaching
  # ------------------------------------------------------------------

  def test_precache_returns_its_argument_and_records_the_name
    call(20, "progs/player.mdl")
    assert_equal "progs/player.mdl", @vm.ret_string
    assert_equal [[:precache_model, "progs/player.mdl"]], @host.calls_to(:precache_model)

    call(19, "weapons/rocket1i.wav")
    assert_equal "weapons/rocket1i.wav", @vm.ret_string
    assert_equal [[:precache_sound, "weapons/rocket1i.wav"]], @host.calls_to(:precache_sound)

    call(68, "sound/misc/menu1.wav")
    assert_equal "sound/misc/menu1.wav", @vm.ret_string
  end

  def test_precache_model2_and_sound2_are_the_same_builtins
    call(75, "progs/player.mdl")
    assert_equal [[:precache_model, "progs/player.mdl"]], @host.calls_to(:precache_model)
    call(76, "weapons/r_exp3.wav")
    assert_equal [[:precache_sound, "weapons/r_exp3.wav"]], @host.calls_to(:precache_sound)
    call(77, "gfx.wad")
    assert_equal "gfx.wad", @vm.ret_string
  end

  def test_precache_outside_spawn_functions_is_an_error
    @host.loading = false
    [19, 20, 75, 76].each do |number|
      error = assert_raises(Quake::Progs::ExecutionError) { call(number, "progs/player.mdl") }
      assert_match(/Precache can only be done in spawn functions/, error.message)
    end
    assert_empty @host.calls_to(:precache_model)
  end

  def test_precache_rejects_empty_strings
    error = assert_raises(Quake::Progs::ExecutionError) { call(20, "") }
    assert_match(/Bad string/, error.message)
    assert_raises(Quake::Progs::ExecutionError) { call(19, " ") }
  end

  # ------------------------------------------------------------------
  # varargs
  # ------------------------------------------------------------------

  def test_varargs_concatenate_from_the_first_vararg_slot
    @vm.params = ["a", "b", "c"]
    @builtins.call(25, @vm) # dprint(...) starts at slot 0
    assert_equal [[:dprint, "abc"]], @host.calls_to(:dprint)

    @vm.params = ["x", "y"]
    @builtins.call(23, @vm) # bprint(...) starts at slot 0 in NetQuake
    assert_equal [[:bprint, "xy"]], @host.calls_to(:bprint)
  end

  def test_sprint_and_centerprint_skip_the_client_entity_argument
    client = spawn # edict 1 is the client slot
    @vm.params = [client, "hello ", "world"]
    @builtins.call(24, @vm)
    assert_equal [[:sprint, client, "hello world"]], @host.calls_to(:sprint)

    @vm.params = [client, "center ", "text"]
    @builtins.call(73, @vm)
    assert_equal [[:centerprint, client, "center text"]], @host.calls_to(:centerprint)
  end

  def test_sprint_to_a_non_client_only_warns
    spawn # edict 1, the client
    other = spawn
    @vm.params = [other, "hi"]
    @builtins.call(24, @vm)

    assert_empty @host.calls_to(:sprint)
    assert_equal 1, @host.calls_to(:dprint).size
  end

  def test_stuffcmd_to_a_non_client_is_fatal
    spawn # edict 1, the client
    other = spawn
    error = assert_raises(Quake::Progs::ExecutionError) { call(21, other, "bf\n") }
    assert_match(/not a client/, error.message)
  end

  # ------------------------------------------------------------------
  # traces, movement and messaging
  # ------------------------------------------------------------------

  def test_traceline_writes_every_trace_global
    hit = spawn
    @host.world.trace = Trace.new(allsolid: false, startsolid: true, inopen: true,
                                  inwater: false, fraction: 0.25,
                                  endpos: [1.0, 2.0, 3.0],
                                  plane_normal: [0.0, 0.0, 1.0], plane_dist: 12.0,
                                  ent: hit)

    call(16, [0.0, 0.0, 0.0], [0.0, 0.0, -100.0], 0.0, @edicts.world)

    assert_in_delta 0.0, @vm.global("trace_allsolid")
    assert_in_delta 1.0, @vm.global("trace_startsolid")
    assert_in_delta 0.25, @vm.global("trace_fraction")
    assert_in_delta 1.0, @vm.global("trace_inopen")
    assert_in_delta 0.0, @vm.global("trace_inwater")
    assert_equal [1.0, 2.0, 3.0], @vm.gv(@program.global_offset("trace_endpos"))
    assert_equal [0.0, 0.0, 1.0], @vm.gv(@program.global_offset("trace_plane_normal"))
    assert_in_delta 12.0, @vm.global("trace_plane_dist")
    assert_equal hit.num, @vm.global("trace_ent")
  end

  def test_traceline_defaults_a_missing_hit_entity_to_world
    @host.world.trace = Trace.new(allsolid: false, startsolid: false, inopen: true,
                                  inwater: false, fraction: 1.0,
                                  endpos: [0.0, 0.0, -100.0],
                                  plane_normal: [0.0, 0.0, 0.0], plane_dist: 0.0,
                                  ent: nil)

    call(16, [0.0, 0.0, 0.0], [0.0, 0.0, -100.0], 0.0, @edicts.world)
    assert_equal 0, @vm.global("trace_ent")
  end

  def test_pointcontents_and_checkbottom_and_droptofloor
    @host.world.contents = -3
    call(41, [0.0, 0.0, 0.0])
    assert_in_delta(-3.0, @vm.ret_float)

    ed = spawn
    call(40, ed)
    assert_in_delta 1.0, @vm.ret_float

    @vm.self_edict = ed
    @host.drop_result = false
    call(34)
    assert_in_delta 0.0, @vm.ret_float
  end

  def test_walkmove_needs_ground_fly_or_swim
    ed = spawn
    @vm.self_edict = ed
    ed.set(@fields.flags, 0.0)

    call(32, 90.0, 16.0)
    assert_in_delta 0.0, @vm.ret_float
    assert_empty @host.calls_to(:walk_move)

    ed.set(@fields.flags, 512.0) # FL_ONGROUND
    call(32, 90.0, 16.0)
    assert_in_delta 1.0, @vm.ret_float
    assert_equal [[:walk_move, ed.num, 90.0, 16.0]], @host.calls_to(:walk_move)
  end

  def test_movetogoal_passes_self_and_distance
    ed = spawn
    @vm.self_edict = ed
    call(67, 32.0)
    assert_equal [[:move_to_goal, ed, 32.0]], @host.calls_to(:move_to_goal)
  end

  def test_sound_validates_channel_volume_and_attenuation
    ed = spawn
    call(8, ed, 3.0, "weapons/sshotgun.wav", 1.0, 1.0)
    assert_equal [[:start_sound, ed, 3, "weapons/sshotgun.wav", 255, 1.0]],
                 @host.calls_to(:start_sound)

    assert_raises(Quake::Progs::ExecutionError) { call(8, ed, 9.0, "x", 1.0, 1.0) }
    assert_raises(Quake::Progs::ExecutionError) { call(8, ed, 0.0, "x", 2.0, 1.0) }
    assert_raises(Quake::Progs::ExecutionError) { call(8, ed, 0.0, "x", 1.0, 5.0) }
  end

  def test_ambientsound_requires_a_precached_sample
    call(74, [1.0, 2.0, 3.0], "ambience/water1.wav", 1.0, 0.5)
    assert_empty @host.calls_to(:ambient_sound)
    assert_equal 1, @host.calls_to(:dprint).size

    @host.sounds["ambience/water1.wav"] = 7
    call(74, [1.0, 2.0, 3.0], "ambience/water1.wav", 1.0, 0.5)
    assert_equal [[:ambient_sound, [1.0, 2.0, 3.0], "ambience/water1.wav", 1.0, 0.5]],
                 @host.calls_to(:ambient_sound)
  end

  def test_particle_truncates_colour_and_count
    call(48, [1.0, 2.0, 3.0], [0.0, 0.0, 10.0], 73.9, 20.5)
    assert_equal [[:spawn_particle, [1.0, 2.0, 3.0], [0.0, 0.0, 10.0], 73, 20]],
                 @host.calls_to(:spawn_particle)
  end

  def test_write_builtins_route_through_the_host
    call(52, 0.0, 12.0)
    call(53, 0.0, -3.0)
    call(54, 2.0, 300.0)
    call(55, 3.0, 70_000.0)
    call(56, 0.0, 12.5)
    call(57, 0.0, 90.0)
    call(58, 0.0, "hello")
    call(59, 0.0, @edicts.world)

    written = @host.calls_to(:write_message)
    assert_equal %i[byte char short long coord angle string entity], written.map { |c| c[2] }
    assert_in_delta 12.0, written.first[3]
    assert_equal "hello", written[6][3]
    assert_equal 0, written[7][3]
  end

  def test_write_to_msg_one_needs_a_client_msg_entity
    client = spawn # edict 1
    @vm.set_global("msg_entity", client.num)
    call(52, 1.0, 5.0)
    assert_equal client, @host.calls_to(:write_message).first[4]

    @vm.set_global("msg_entity", 0)
    assert_raises(Quake::Progs::ExecutionError) { call(52, 1.0, 5.0) }
    assert_raises(Quake::Progs::ExecutionError) { call(52, 9.0, 5.0) }
  end

  # ------------------------------------------------------------------
  # misc host services
  # ------------------------------------------------------------------

  def test_cvar_localcmd_changelevel_and_lightstyle
    @host.cvars["sv_gravity"] = 800.0
    call(45, "sv_gravity")
    assert_in_delta 800.0, @vm.ret_float

    call(72, "sv_gravity", "700")
    assert_in_delta 700.0, @host.cvars["sv_gravity"]

    call(46, "restart\n")
    assert_equal [[:localcmd, "restart\n"]], @host.calls_to(:localcmd)

    call(70, "e1m2")
    assert_equal [[:changelevel, "e1m2"]], @host.calls_to(:changelevel)

    call(35, 2.0, "abcdefg")
    assert_equal [[:lightstyle, 2, "abcdefg"]], @host.calls_to(:lightstyle)
  end

  def test_cvar_defaults_to_zero_when_unknown
    call(45, "not_a_cvar")
    assert_in_delta 0.0, @vm.ret_float
  end

  def test_aim_returns_the_hosts_direction
    ed = spawn
    @host.aim_dir = [0.0, 1.0, 0.0]
    call(44, ed, 1000.0)
    assert_equal [0.0, 1.0, 0.0], @vm.ret_vector
  end

  def test_checkclient_falls_back_to_world
    call(17)
    assert_equal 0, @vm.ret_edict.num

    ed = spawn
    @host.client = ed
    call(17)
    assert_equal ed.num, @vm.ret_edict.num
  end

  def test_traceon_and_traceoff_toggle_vm_tracing
    call(29)
    assert @vm.trace
    call(30)
    refute @vm.trace
  end

  def test_eprint_and_coredump_go_through_the_developer_print
    ed = spawn
    call(31, ed)
    assert_equal [[:dprint, "edict #{ed.num}\n"]], @host.calls_to(:dprint)

    @host.calls.clear
    call(28)
    assert_equal 3, @host.calls_to(:dprint).size # header + world + ed
  end

  def test_setspawnparms_requires_a_client
    client = spawn # edict 1
    call(78, client)
    assert_equal [[:set_spawn_parms, client]], @host.calls_to(:set_spawn_parms)

    other = spawn
    assert_raises(Quake::Progs::ExecutionError) { call(78, other) }
  end

  def test_break_raises
    assert_raises(Quake::Progs::ExecutionError) { call(6) }
  end
end
