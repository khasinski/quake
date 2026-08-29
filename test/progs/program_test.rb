# frozen_string_literal: true

require_relative "../test_helper"
require "quake/progs/edicts"
require "quake/progs/program"

class ProgsProgramTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
    @pak = Quake::Pak::Reader.new(PAK_PATH)
    @program = Quake::Progs::Program.new(@pak.read("progs.dat"))
  end

  def teardown
    @pak&.close
  end

  def test_header_matches_v106_progs
    assert_equal Quake::Progs::PROG_VERSION, @program.version
    assert_equal Quake::Progs::PROGHEADER_CRC, @program.crc
    assert_equal 195, @program.entityfields
  end

  def test_lump_counts
    assert_equal 20_940, @program.statements.size
    assert_equal 2091, @program.functions.size
    assert_equal 218, @program.fielddefs.size
  end

  def test_engine_entry_points_are_present
    %w[main StartFrame PlayerPreThink PlayerPostThink ClientConnect
       PutClientInServer ClientDisconnect SetNewParms SetChangeParms].each do |name|
      assert @program.function_named?(name), "missing entry point #{name}"
    end
  end

  def test_builtins_are_negative_first_statements
    makevectors = @program.function("makevectors")
    assert_equal(-1, makevectors.first_statement)
    assert_equal "setorigin", @program.functions.find { |f| f.first_statement == -2 }.name
  end

  def test_reserved_global_offsets
    assert_equal 28, @program.global_offset("self")
    assert_equal 29, @program.global_offset("other")
    assert_equal 30, @program.global_offset("world")
    assert_equal 31, @program.global_offset("time")
  end

  def test_entity_fields_are_addressable_by_name
    assert_equal 10, @program.field_offset("origin")
    refute_nil @program.field_offset("nextthink")
    refute_nil @program.field_offset("think")
    assert_nil @program.field_offset("no_such_field")
  end

  def test_strings_are_read_by_byte_offset
    origin = @program.fielddefs.find { |d| d.name == "origin" }
    assert_equal Quake::Progs::EV_VECTOR, origin.type
    assert_equal "", @program.string(0)
  end

  def test_statement_operands_keep_sign_for_jumps
    goto = @program.statements.find { |s| s.op == Quake::Progs::OP_GOTO && s.a.negative? }
    refute_nil goto, "progs.dat should contain a backwards goto"
  end

  def test_globals_are_typed_from_the_definition_lump
    time_ofs = @program.global_offset("time")
    assert_kind_of Float, @program.initial_globals[time_ofs]
    self_ofs = @program.global_offset("self")
    assert_kind_of Integer, @program.initial_globals[self_ofs]
  end

  def test_globaldefs_preserve_quake_saveglobal_flag
    program = Quake::Progs::Program.new(minimal_program(global_type: Quake::Progs::DEF_SAVEGLOBAL | Quake::Progs::EV_FLOAT))

    assert program.global_def("global").save_global
    assert_equal Quake::Progs::EV_FLOAT, program.global_def("global").type
  end

  def test_rejects_quake_fielddefs_with_saveglobal_flag
    data = minimal_program(field_type: Quake::Progs::DEF_SAVEGLOBAL | Quake::Progs::EV_FLOAT)

    error = assert_raises(Quake::Progs::Error) { Quake::Progs::Program.new(data) }

    assert_equal "PR_LoadProgs: pr_fielddefs[i].type & DEF_SAVEGLOBAL", error.message
  end

  def test_rejects_a_foreign_program
    bad = +"\x07\x00\x00\x00"
    bad << ("\x00" * 56)
    assert_raises(Quake::Progs::Error) { Quake::Progs::Program.new(bad) }
  end

  def test_ed_alloc_default_skips_world_and_single_player_client_slots
    edicts = Quake::Progs::Edicts.new(@program)
    edicts.num_edicts = 3
    edicts[1].free = true
    edicts[1].free_time = 0.0
    edicts[2].free = true
    edicts[2].free_time = 0.0
    edicts.time = 3.0

    allocated = edicts.alloc

    assert_equal 2, allocated.num
    refute allocated.free?
    assert edicts[1].free?
  end

  def test_ed_free_matches_quake_cleared_runtime_fields
    edicts = Quake::Progs::Edicts.new(@program)
    edicts.num_edicts = 2
    ed = edicts.alloc
    fields = edicts.fields
    ed.set(fields.model, @program.global_offset("self"))
    ed.set(fields.takedamage, 2.0)
    ed.set(fields.modelindex, 7.0)
    ed.set(fields.colormap, 3.0)
    ed.set(fields.skin, 4.0)
    ed.set(fields.frame, 5.0)
    ed.set_vector(fields.origin, 1.0, 2.0, 3.0)
    ed.set_vector(fields.angles, 4.0, 5.0, 6.0)
    ed.set(fields.nextthink, 12.0)
    ed.set(fields.solid, 1.0)
    edicts.time = 9.0

    edicts.free(ed)

    assert ed.free?
    assert_equal 9.0, ed.free_time
    assert_equal 0, ed.get(fields.model)
    assert_equal 0.0, ed.get(fields.takedamage)
    assert_equal 0.0, ed.get(fields.modelindex)
    assert_equal 0.0, ed.get(fields.colormap)
    assert_equal 0.0, ed.get(fields.skin)
    assert_equal 0.0, ed.get(fields.frame)
    assert_equal [0.0, 0.0, 0.0], ed.get_vector(fields.origin)
    assert_equal [0.0, 0.0, 0.0], ed.get_vector(fields.angles)
    assert_equal(-1.0, ed.get(fields.nextthink))
    assert_equal 0.0, ed.get(fields.solid)
  end

  def test_edict_pointers_use_quake_byte_offsets_for_address_and_storep
    edicts = Quake::Progs::Edicts.new(@program)
    edicts.num_edicts = 2
    ed = edicts.alloc
    ptr = edicts.pointer(ed, edicts.fields.health)

    assert_equal ((ed.num * @program.entityfields) + edicts.fields.health) * 4, ptr

    edicts.write_pointer(ptr, 88.0)

    assert_equal 88.0, ed.health
    assert_equal 88.0, edicts.read_pointer(ptr)
  end

  def test_edict_pointers_reject_non_quake_aligned_offsets
    edicts = Quake::Progs::Edicts.new(@program)

    refute edicts.valid_pointer?(1)
    assert_raises(Quake::Progs::Error) { edicts.read_pointer(1) }
  end

  def minimal_program(global_type: Quake::Progs::EV_FLOAT, field_type: Quake::Progs::EV_FLOAT)
    statements = [Quake::Progs::OP_DONE, 0, 0, 0].pack("S<s<s<s<")
    strings = "\0global\0field\0main\0test.qc\0".b
    global_name = 1
    field_name = 8
    function_name = 14
    file_name = 19
    globaldefs = [global_type, 0, global_name].pack("S<S<l<")
    fielddefs = [field_type, 1, field_name].pack("S<S<l<")
    functions = [0, 0, 0, 0, function_name, file_name, 0].pack("l<7") + ("\0" * 8)
    globals = [0.0, 0.0].pack("e2")
    offset = Quake::Progs::Program::HEADER_SIZE
    ofs_statements = offset
    offset += statements.bytesize
    ofs_globaldefs = offset
    offset += globaldefs.bytesize
    ofs_fielddefs = offset
    offset += fielddefs.bytesize
    ofs_functions = offset
    offset += functions.bytesize
    ofs_strings = offset
    offset += strings.bytesize
    ofs_globals = offset

    [
      Quake::Progs::PROG_VERSION,
      Quake::Progs::PROGHEADER_CRC,
      ofs_statements, 1,
      ofs_globaldefs, 1,
      ofs_fielddefs, 1,
      ofs_functions, 1,
      ofs_strings, strings.bytesize,
      ofs_globals, 2,
      2
    ].pack("l<15") + statements + globaldefs + fielddefs + functions + strings + globals
  end
end
