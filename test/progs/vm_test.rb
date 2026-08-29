# frozen_string_literal: true

require_relative "../test_helper"
require "quake/progs/vm"
require "stringio"

# Assembles a synthetic progs.dat image so the opcode tests can drive the real
# Program/Edicts loaders instead of a hand-rolled double. The layout follows
# dprograms_t (pr_comp.h:163-186).
class ProgsBuilder
  include Quake::Progs

  DEFAULT_FIELDS = [
    ["nextthink", 0, EV_FLOAT],
    ["frame", 1, EV_FLOAT],
    ["think", 2, EV_FUNCTION],
    ["health", 3, EV_FLOAT],
    ["origin", 4, EV_VECTOR]
  ].freeze

  def initialize(entityfields: 16, fields: DEFAULT_FIELDS)
    @strings = +"\0"
    @statements = [[OP_DONE, 0, 0, 0]] # statement 0 is never executed, as in progs.dat
    @functions = [[0, 0, 0, 0, 0, 0, 0, []]] # function 0 is the "NULL function" slot
    @globaldefs = []
    @fielddefs = fields.map { |name, ofs, type| [type, ofs, name] }
    @globals = {}
    @entityfields = entityfields
  end

  # Declares a named global so Program can type its initial word and so
  # Vm#global / global_offset can find it.
  def global(name, ofs, type, value)
    @globaldefs << [type, ofs, name]
    @globals[ofs] = value
    ofs
  end

  def float(ofs, value)
    @globals[ofs] = value.to_f
    ofs
  end

  # Appends a function body; statements are [op, a, b, c] arrays.
  def function(name, statements, parm_start: 200, locals: 0, numparms: 0,
               parm_size: [], file: "test.qc")
    first = @statements.length
    @statements.concat(statements)
    @functions << [first, parm_start, locals, 0, name, file, numparms, parm_size]
    @functions.length - 1
  end

  # Builtins carry a negative first_statement (pr_exec.c:646-652).
  def builtin(name, number, file: "builtins.qc")
    @functions << [-number, 0, 0, 0, name, file, 0, []]
    @functions.length - 1
  end

  def num_globals
    [(@globals.keys.max || 0) + 8, 512].max
  end

  def to_binary
    strings = @strings.dup
    intern = lambda do |text|
      ofs = strings.bytesize
      strings << text << "\0"
      ofs
    end
    statements = @statements.map { |op, a, b, c| [op & 0xffff, a & 0xffff, b & 0xffff, c & 0xffff] }
                            .flatten.pack("S<*")
    globaldefs = @globaldefs.map { |type, ofs, name| [type, ofs, intern.call(name)].pack("S<S<l<") }.join
    fielddefs = @fielddefs.map { |type, ofs, name| [type, ofs, intern.call(name)].pack("S<S<l<") }.join
    functions = @functions.map do |first, parm_start, locals, profile, name, file, numparms, parm_size|
      name_ofs = name.is_a?(String) ? intern.call(name) : name
      file_ofs = file.is_a?(String) ? intern.call(file) : file
      [first, parm_start, locals, profile, name_ofs, file_ofs, numparms].pack("l<7") +
        Array.new(MAX_PARMS) { |i| parm_size[i] || 0 }.pack("C8")
    end.join
    count = num_globals
    globals = Array.new(count) { |i| @globals[i] || 0.0 }
                   .map { |v| v.is_a?(Integer) ? [v].pack("l<") : [v].pack("e") }.join

    ofs = Quake::Progs::Program::HEADER_SIZE
    ofs_strings = ofs
    ofs += strings.bytesize
    ofs_statements = ofs
    ofs += statements.bytesize
    ofs_globaldefs = ofs
    ofs += globaldefs.bytesize
    ofs_fielddefs = ofs
    ofs += fielddefs.bytesize
    ofs_functions = ofs
    ofs += functions.bytesize
    ofs_globals = ofs

    header = [PROG_VERSION, PROGHEADER_CRC,
              ofs_statements, @statements.length,
              ofs_globaldefs, @globaldefs.length,
              ofs_fielddefs, @fielddefs.length,
              ofs_functions, @functions.length,
              ofs_strings, strings.bytesize,
              ofs_globals, count,
              @entityfields].pack("l<15")

    header + strings + statements + globaldefs + fielddefs + functions + globals
  end

  def program
    Quake::Progs::Program.new(to_binary)
  end

  def vm(builtins: nil, max_edicts: 8)
    Quake::Progs::Vm.new(program, edicts: Quake::Progs::Edicts.new(program, max_edicts: max_edicts),
                                  builtins: builtins)
  end
end

# Stand-in for Quake::Progs::Builtins: records every dispatch and lets a test
# block supply the return value.
class RecordingBuiltins
  attr_reader :calls

  def initialize(&block)
    @calls = []
    @block = block
  end

  def call(number, vm)
    @calls << { number: number, argc: vm.argc, depth: vm.depth }
    @block&.call(number, vm)
  end
end

class ProgsVmTest < Minitest::Test
  include Quake::Progs

  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  # The interpreter dispatches on literal opcode numbers for speed; if types.rb
  # ever renumbers an opcode this test fails before anything else does.
  def test_opcode_numbers_match_the_dispatch_literals
    assert_equal 66, OPCODE_NAMES.length
    OPCODE_NAMES.each_with_index do |name, index|
      assert_equal index, Quake::Progs.const_get(:"OP_#{name}"), "OP_#{name} is no longer #{index}"
    end
  end

  # ----------------------------------------------------------------- arithmetic

  def test_float_arithmetic
    b = ProgsBuilder.new
    b.float(40, 7.0)
    b.float(41, 2.0)
    fn = b.function("arith", [[OP_ADD_F, 40, 41, 50], [OP_SUB_F, 40, 41, 51],
                              [OP_MUL_F, 40, 41, 52], [OP_DIV_F, 40, 41, 53],
                              [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_in_delta 9.0, vm.gf(50)
    assert_in_delta 5.0, vm.gf(51)
    assert_in_delta 14.0, vm.gf(52)
    assert_in_delta 3.5, vm.gf(53)
  end

  def test_division_by_zero_is_float_infinity_not_an_error
    b = ProgsBuilder.new
    b.float(40, 1.0)
    b.float(41, 0.0)
    fn = b.function("div", [[OP_DIV_F, 40, 41, 50], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_predicate vm.gf(50), :infinite?
  end

  def test_vector_arithmetic_and_mul_v_dot_product
    b = ProgsBuilder.new
    [1.0, 2.0, 3.0].each_with_index { |v, i| b.float(40 + i, v) }
    [4.0, 5.0, 6.0].each_with_index { |v, i| b.float(50 + i, v) }
    b.float(60, 2.0)
    fn = b.function("vec", [[OP_ADD_V, 40, 50, 70], [OP_SUB_V, 50, 40, 80],
                            [OP_MUL_V, 40, 50, 90], # dot product -> a single float
                            [OP_MUL_FV, 60, 40, 100], [OP_MUL_VF, 40, 60, 110],
                            [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_equal [5.0, 7.0, 9.0], vm.gv(70)
    assert_equal [3.0, 3.0, 3.0], vm.gv(80)
    assert_in_delta 32.0, vm.gf(90)
    assert_equal [2.0, 4.0, 6.0], vm.gv(100)
    assert_equal [2.0, 4.0, 6.0], vm.gv(110)
  end

  def test_bit_ops_truncate_through_integer
    b = ProgsBuilder.new
    b.float(40, 6.9)
    b.float(41, 3.2)
    fn = b.function("bits", [[OP_BITAND, 40, 41, 50], [OP_BITOR, 40, 41, 51], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_in_delta 2.0, vm.gf(50)
    assert_in_delta 7.0, vm.gf(51)
    assert_kind_of Float, vm.globals[50]
  end

  def test_comparisons_and_logic
    b = ProgsBuilder.new
    b.float(40, 1.0)
    b.float(41, 2.0)
    b.float(42, 0.0)
    fn = b.function("cmp", [[OP_LT, 40, 41, 50], [OP_GT, 40, 41, 51],
                            [OP_LE, 40, 40, 52], [OP_GE, 40, 41, 53],
                            [OP_EQ_F, 40, 40, 54], [OP_NE_F, 40, 41, 55],
                            [OP_AND, 40, 41, 56], [OP_AND, 40, 42, 57],
                            [OP_OR, 40, 42, 58], [OP_OR, 42, 42, 59],
                            [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_equal [1.0, 0.0, 1.0, 0.0, 1.0, 1.0, 1.0, 0.0, 1.0, 0.0],
                 (50..59).map { |o| vm.gf(o) }
  end

  def test_vector_equality
    b = ProgsBuilder.new
    [1.0, 2.0, 3.0].each_with_index { |v, i| b.float(40 + i, v) }
    [1.0, 2.0, 3.0].each_with_index { |v, i| b.float(50 + i, v) }
    [1.0, 2.0, 4.0].each_with_index { |v, i| b.float(60 + i, v) }
    fn = b.function("veq", [[OP_EQ_V, 40, 50, 70], [OP_EQ_V, 40, 60, 71],
                            [OP_NE_V, 40, 50, 72], [OP_NE_V, 40, 60, 73],
                            [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_equal [1.0, 0.0, 0.0, 1.0], (70..73).map { |o| vm.gf(o) }
  end

  # -------------------------------------------------------------------- NOT_*

  def test_not_family
    b = ProgsBuilder.new
    b.float(40, 0.0)
    b.float(41, 3.0)
    [0.0, 0.0, 0.0].each_with_index { |v, i| b.float(50 + i, v) }
    [0.0, 1.0, 0.0].each_with_index { |v, i| b.float(60 + i, v) }
    fn = b.function("not", [[OP_NOT_F, 40, 0, 70], [OP_NOT_F, 41, 0, 71],
                            [OP_NOT_V, 50, 0, 72], [OP_NOT_V, 60, 0, 73],
                            [OP_NOT_ENT, 80, 0, 74], [OP_NOT_ENT, 81, 0, 75],
                            [OP_NOT_FNC, 80, 0, 76], [OP_NOT_FNC, 81, 0, 77],
                            [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[80] = 0 # world edict / null function
    vm.globals[81] = 2
    vm.execute(fn)

    assert_equal [1.0, 0.0, 1.0, 0.0, 1.0, 0.0, 1.0, 0.0], (70..77).map { |o| vm.gf(o) }
  end

  def test_not_s_is_true_for_the_null_handle_and_for_an_empty_string
    b = ProgsBuilder.new
    fn = b.function("nots", [[OP_NOT_S, 40, 0, 50], [OP_NOT_S, 41, 0, 51],
                             [OP_NOT_S, 42, 0, 52], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[40] = 0                    # null handle
    vm.globals[41] = vm.intern(+"")       # runtime empty string
    vm.globals[42] = vm.intern(+"hello")
    vm.execute(fn)

    assert_in_delta 1.0, vm.gf(50)
    assert_in_delta 1.0, vm.gf(51)
    assert_in_delta 0.0, vm.gf(52)
  end

  # ------------------------------------------------------------------- strings

  def test_eq_s_compares_content_and_ne_s_returns_the_strcmp_sign
    b = ProgsBuilder.new
    fn = b.function("strs", [[OP_EQ_S, 40, 41, 50], [OP_EQ_S, 40, 42, 51],
                             [OP_NE_S, 40, 41, 52], [OP_NE_S, 40, 42, 53],
                             [OP_NE_S, 42, 40, 54], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[40] = vm.intern(+"alpha")
    vm.globals[41] = vm.intern(+"alpha") # different handle, identical content
    vm.globals[42] = vm.intern(+"beta")
    refute_equal vm.globals[40], vm.globals[41]
    vm.execute(fn)

    assert_in_delta 1.0, vm.gf(50)
    assert_in_delta 0.0, vm.gf(51)
    assert_in_delta 0.0, vm.gf(52)
    assert_in_delta(-1.0, vm.gf(53)) # "alpha" < "beta"
    assert_in_delta 1.0, vm.gf(54)
  end

  def test_string_interning_and_reset
    vm = ProgsBuilder.new.vm
    text = +"runtime string"
    handle = vm.intern(text)

    assert_equal(-1, handle)
    assert_equal "runtime string", vm.string(handle)
    assert_equal handle, vm.intern(text) # PR_SetString keeps pointer identity
    assert_equal(-2, vm.intern(+"another"))
    assert_equal "", vm.string(0) # the lump always starts with a NUL

    vm.strings_reset!
    assert_raises(Quake::Progs::ExecutionError) { vm.string(-1) }
    assert_equal(-1, vm.intern(+"fresh"))
  end

  # ---------------------------------------------------------- entities/pointers

  def test_address_load_and_storep_round_trip_through_edict_memory
    b = ProgsBuilder.new
    fn = b.function("fields", [[OP_ADDRESS, 40, 41, 50],  # &ent.health
                               [OP_STOREP_F, 42, 50, 0],  # ent.health = 42
                               [OP_LOAD_F, 40, 41, 51],   # 51 = ent.health
                               [OP_DONE, 0, 0, 0]])
    vm = b.vm
    ed = vm.edicts[3]
    health = vm.edicts.fields.health
    vm.globals[40] = 3
    vm.globals[41] = health
    vm.globals[42] = 99.0
    vm.execute(fn)

    assert_equal vm.edicts.pointer(ed, health), vm.globals[50]
    assert_in_delta 99.0, ed.get(health)
    assert_in_delta 99.0, vm.gf(51)
  end

  def test_load_v_and_storep_v
    b = ProgsBuilder.new
    fn = b.function("vecfield", [[OP_ADDRESS, 40, 41, 50], [OP_STOREP_V, 60, 50, 0],
                                 [OP_LOAD_V, 40, 41, 70], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    origin = vm.edicts.fields.origin
    vm.globals[40] = 2
    vm.globals[41] = origin
    vm.set_gv(60, [10.0, 20.0, 30.0])
    vm.execute(fn)

    assert_equal [10.0, 20.0, 30.0], vm.edicts[2].get_vector(origin)
    assert_equal [10.0, 20.0, 30.0], vm.gv(70)
  end

  def test_address_to_world_raises_only_when_the_server_is_active
    b = ProgsBuilder.new
    fn = b.function("world", [[OP_ADDRESS, 40, 41, 50], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[40] = 0
    vm.globals[41] = vm.edicts.fields.health

    vm.execute(fn) # server idle: the C only guards while sv.state == ss_active
    assert_equal 0, vm.depth

    vm.server_active = true
    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "assignment to world entity"
  end

  def test_storep_bounds_check
    b = ProgsBuilder.new
    fn = b.function("badptr", [[OP_STOREP_F, 40, 41, 0], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[40] = 1.0
    vm.globals[41] = 1_000_000

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "bad pointer"

    vm.globals[41] = 6 # not a whole word offset
    assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
  end

  # ------------------------------------------------------------ store/branching

  def test_store_family_copies_the_raw_word
    b = ProgsBuilder.new
    fn = b.function("store", [[OP_STORE_F, 40, 50, 0], [OP_STORE_ENT, 41, 51, 0],
                              [OP_STORE_V, 60, 70, 0], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[40] = 1.5
    vm.globals[41] = 7 # an entity index stays an Integer, it is never floated
    vm.set_gv(60, [1.0, 2.0, 3.0])
    vm.execute(fn)

    assert_in_delta 1.5, vm.gf(50)
    assert_equal 7, vm.globals[51]
    assert_equal [1.0, 2.0, 3.0], vm.gv(70)
  end

  def test_if_ifnot_and_goto
    b = ProgsBuilder.new
    b.float(40, 1.0)
    b.float(41, 0.0)
    b.float(42, 5.0)
    # if (40) skip the poison store; ifnot (41) skip another; goto over a third.
    fn = b.function("branch", [[OP_IF, 40, 2, 0],
                               [OP_STORE_F, 42, 50, 0],
                               [OP_IFNOT, 41, 2, 0],
                               [OP_STORE_F, 42, 51, 0],
                               [OP_GOTO, 2, 0, 0],
                               [OP_STORE_F, 42, 52, 0],
                               [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_in_delta 0.0, vm.gf(50)
    assert_in_delta 0.0, vm.gf(51)
    assert_in_delta 0.0, vm.gf(52)
  end

  def test_if_tests_the_raw_word_so_an_entity_handle_is_truthy
    b = ProgsBuilder.new
    b.float(42, 5.0)
    fn = b.function("ifent", [[OP_IF, 40, 2, 0], [OP_STORE_F, 42, 50, 0],
                              [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[40] = 3 # entity index, not a float

    vm.execute(fn)
    assert_in_delta 0.0, vm.gf(50)

    vm.globals[40] = 0
    vm.execute(fn)
    assert_in_delta 5.0, vm.gf(50)
  end

  def test_goto_uses_operand_a_and_can_jump_backwards
    b = ProgsBuilder.new
    b.float(40, 1.0)
    # 0: c = c + 1 ; 1: if (c < 3) goto 0 ; 2: done
    fn = b.function("loop", [[OP_ADD_F, 50, 40, 50],
                             [OP_LT, 50, 41, 51],
                             [OP_IFNOT, 51, 2, 0],
                             [OP_GOTO, -3, 0, 0],
                             [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[41] = 3.0
    vm.execute(fn)

    assert_in_delta 3.0, vm.gf(50)
  end

  # ------------------------------------------------------------------ returning

  def test_op_done_copies_three_words_sequentially_from_operand_a
    b = ProgsBuilder.new
    b.float(0, 9.0) # OFS_NULL, which OP_DONE's a == 0 points at
    fn = b.function("done", [[OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[1] = 1.0
    vm.globals[2] = 2.0
    vm.globals[3] = 3.0
    vm.execute(fn)

    # The C assigns OFS_RETURN[0..2] in order, so the value written first is
    # read back by the next two copies.
    assert_equal [9.0, 9.0, 9.0], [vm.globals[1], vm.globals[2], vm.globals[3]]
  end

  def test_op_return_copies_three_words_to_ofs_return
    b = ProgsBuilder.new
    [4.0, 5.0, 6.0].each_with_index { |v, i| b.float(60 + i, v) }
    fn = b.function("ret", [[OP_RETURN, 60, 0, 0], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.execute(fn)

    assert_equal [4.0, 5.0, 6.0], vm.gv(OFS_RETURN)
  end

  # ---------------------------------------------------------------- call/frames

  def test_builtin_dispatch_passes_argc_and_pushes_no_frame
    b = ProgsBuilder.new
    b.float(40, 11.0)
    b.float(41, 22.0)
    fn = b.function("callb", [[OP_STORE_F, 40, OFS_PARM0, 0],
                              [OP_STORE_F, 41, OFS_PARM1, 0],
                              [OP_CALL2, 60, 0, 0],
                              [OP_STORE_F, OFS_RETURN, 50, 0],
                              [OP_DONE, 0, 0, 0]])
    bi = b.builtin("bi", 12)
    seen = []
    builtins = RecordingBuiltins.new do |_number, vm|
      seen << [vm.param_float(0), vm.param_float(1)]
      vm.return_float(33.0)
    end
    vm = b.vm(builtins: builtins)
    vm.globals[60] = bi
    vm.execute(fn)

    assert_equal [[11.0, 22.0]], seen
    assert_equal [{ number: 12, argc: 2, depth: 1 }], builtins.calls
    assert_in_delta 33.0, vm.gf(50)
    assert_equal 0, vm.depth
  end

  def test_recursion_saves_and_restores_locals_on_the_local_stack
    b = ProgsBuilder.new
    b.float(100, 1.0) # the constant 1
    parm = 300
    # float rec(float n) { if (!n) return 0; return n + rec(n - 1); }
    fn = b.function("rec", [[OP_IFNOT, parm, 5, 0],
                            [OP_SUB_F, parm, 100, OFS_PARM0],
                            [OP_CALL1, 60, 0, 0],
                            [OP_ADD_F, parm, OFS_RETURN, parm + 1],
                            [OP_RETURN, parm + 1, 0, 0],
                            [OP_RETURN, 0, 0, 0]],
                    parm_start: parm, locals: 2, numparms: 1, parm_size: [1])
    vm = b.vm
    vm.globals[60] = fn
    vm.set_param_float(0, 5.0)
    vm.execute(fn)

    assert_in_delta 15.0, vm.gf(OFS_RETURN) # 5+4+3+2+1
    assert_equal 0, vm.depth
  end

  def test_stack_overflow
    b = ProgsBuilder.new
    fn = b.function("deep", [[OP_CALL0, 60, 0, 0], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[60] = fn

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "stack overflow"
    assert_equal 0, vm.depth # PR_RunError dumps the stack
  end

  def test_locals_stack_overflow
    b = ProgsBuilder.new
    fn = b.function("fat", [[OP_CALL0, 60, 0, 0], [OP_DONE, 0, 0, 0]],
                    parm_start: 400, locals: 900)
    vm = b.vm
    vm.globals[60] = fn

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "locals stack overflow"
  end

  def test_null_function_call_is_an_error
    b = ProgsBuilder.new
    fn = b.function("nullcall", [[OP_CALL0, 60, 0, 0], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.globals[60] = 0

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "NULL function"
  end

  def test_execute_rejects_function_zero
    vm = ProgsBuilder.new.vm
    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(0) }
    assert_includes error.message, "NULL function"
  end

  def test_runaway_loop
    b = ProgsBuilder.new
    fn = b.function("spin", [[OP_GOTO, 0, 0, 0]])
    vm = b.vm

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "runaway loop error"
  end

  def test_bad_opcode
    b = ProgsBuilder.new
    fn = b.function("bad", [[200, 0, 0, 0]])
    vm = b.vm

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(fn) }
    assert_includes error.message, "Bad opcode"
  end

  # ---------------------------------------------------------------------- STATE

  def test_op_state_sets_nextthink_frame_and_think
    b = ProgsBuilder.new
    b.global("self", 40, EV_ENTITY, 0)
    b.global("time", 41, EV_FLOAT, 0.0)
    b.float(42, 3.0) # the frame number
    fn = b.function("state", [[OP_STATE, 42, 43, 0], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.set_global("time", 5.0)
    vm.globals[40] = 2
    vm.globals[43] = 17 # think function number
    vm.execute(fn)

    ed = vm.edicts[2]
    f = vm.edicts.fields
    assert_in_delta 5.1, ed.get(f.nextthink)
    assert_in_delta 3.0, ed.get(f.frame)
    assert_equal 17, ed.get(f.think)
  end

  # ---------------------------------------------------------------- diagnostics

  def test_stack_trace_names_the_failing_frames
    b = ProgsBuilder.new
    inner = b.function("inner", [[OP_STOREP_F, 40, 41, 0], [OP_DONE, 0, 0, 0]], file: "inner.qc")
    outer = b.function("outer", [[OP_CALL0, 60, 0, 0], [OP_DONE, 0, 0, 0]], file: "outer.qc")
    vm = b.vm
    vm.globals[60] = inner
    vm.globals[40] = 1.0
    vm.globals[41] = 1_000_000

    error = assert_raises(Quake::Progs::ExecutionError) { vm.execute(outer) }
    assert_includes error.message, "inner.qc : inner"
    assert_includes error.message, "outer.qc : outer"
    assert_includes error.message, "STOREP_F"
    assert_equal ["<NO STACK>"], vm.stack_trace
  end

  def test_trace_writes_statements_to_stderr
    b = ProgsBuilder.new
    b.global("counter", 40, EV_FLOAT, 1.0)
    fn = b.function("traced", [[OP_ADD_F, 40, 40, 41], [OP_DONE, 0, 0, 0]])
    vm = b.vm
    vm.trace = true
    out = +""
    saved = $stderr
    begin
      $stderr = StringIO.new(out)
      vm.execute(fn)
      out = $stderr.string
    ensure
      $stderr = saved
    end

    assert_includes out, "ADD_F"
    assert_includes out, "40(counter)"
    assert_includes out, "DONE"
  end

  # -------------------------------------------------------- the real progs.dat

  def real_vm(builtins: nil)
    pak = Quake::Pak::Reader.new(PAK_PATH)
    program = Quake::Progs::Program.new(pak.read("progs.dat"))
    pak.close
    Quake::Progs::Vm.new(program, edicts: Quake::Progs::Edicts.new(program), builtins: builtins)
  end

  def test_real_progs_loads_into_the_vm
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    vm = real_vm
    assert_equal 11_471, vm.globals.length
    assert_equal 28, vm.program.global_offset("self")
    assert_equal 0, vm.depth
    assert vm.function_index("main").positive?
  end

  def test_real_progs_crandom_calls_the_random_builtin
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    builtins = RecordingBuiltins.new { |_n, vm| vm.return_float(0.75) }
    vm = real_vm(builtins: builtins)
    vm.execute(vm.function_index("crandom"))

    # crandom() = 2 * (random() - 0.5)
    assert_in_delta 0.5, vm.gf(OFS_RETURN)
    assert_equal 1, builtins.calls.length
    assert_equal 7, builtins.calls.first[:number] # PF_random is builtin #7
    assert_equal 0, builtins.calls.first[:argc]
    assert_equal 1, builtins.calls.first[:depth] # builtins never push a frame
  end

  def test_real_progs_sub_remove_passes_self_to_the_remove_builtin
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    passed = nil
    builtins = RecordingBuiltins.new { |_n, vm| passed = vm.param_edict(0) }
    vm = real_vm(builtins: builtins)
    vm.edicts.alloc
    ed = vm.edicts.alloc
    vm.self_edict = ed
    vm.execute(vm.function_index("SUB_Remove"))

    assert_equal ed.num, passed.num
    assert_equal 15, builtins.calls.first[:number] # PF_Remove is builtin #15
    assert_equal 1, builtins.calls.first[:argc]
    assert_equal 0, vm.depth
  end

  # SUB_AttackFinished(normal) is
  #   self.cnt = 0;
  #   if (skill != 3) self.attack_finished = time + normal;
  # which exercises ADDRESS/STOREP_F/NE_F/IFNOT/ADD_F plus parameter marshalling
  # against the shipped progs.dat.
  def test_real_progs_sub_attack_finished
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    vm = real_vm
    vm.edicts.alloc
    ed = vm.edicts.alloc
    vm.self_edict = ed
    vm.set_global("time", 10.0)
    vm.set_global("skill", 1.0)
    ed["attack_finished"] = 0.0
    vm.set_param_float(0, 3.0)
    vm.execute(vm.function_index("SUB_AttackFinished"))

    assert_in_delta 13.0, ed["attack_finished"]
    assert_in_delta 0.0, ed["cnt"]

    # On nightmare the branch is taken and attack_finished is left alone.
    vm.set_global("skill", 3.0)
    vm.set_global("time", 100.0)
    vm.set_param_float(0, 3.0)
    vm.execute(vm.function_index("SUB_AttackFinished"))

    assert_in_delta 13.0, ed["attack_finished"]
  end

  def test_real_progs_string_table_resolves_lump_offsets
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    vm = real_vm
    offset = vm.program.strings.index("player\0")
    refute_nil offset
    assert_equal "player", vm.string(offset)
    assert_equal "", vm.string(0)
    assert_equal "runtime", vm.string(vm.intern(+"runtime"))
  end

  def test_real_progs_call_by_name_sets_self_and_other
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)

    vm = real_vm
    vm.edicts.alloc
    a = vm.edicts.alloc
    c = vm.edicts.alloc
    assert_nil vm.call("SUB_Null", self_edict: a, other_edict: c)
    assert_equal a.num, vm.self_edict.num
    assert_equal c.num, vm.other_edict.num
    assert_equal 0, vm.depth
  end
end
