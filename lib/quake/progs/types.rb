# frozen_string_literal: true

module Quake
  module Progs
    # progs.dat is the compiled QuakeC program: a small stack machine with
    # 8-byte statements, a flat global block and a per-entity field block.
    # Layout mirrors pr_comp.h from the original source.
    PROG_VERSION = 6
    PROGHEADER_CRC = 5927

    STATEMENT_SIZE = 8
    DEF_SIZE = 8
    FUNCTION_SIZE = 36

    # ddef_t / dfunction_t type codes (etype_t)
    EV_VOID = 0
    EV_STRING = 1
    EV_FLOAT = 2
    EV_VECTOR = 3
    EV_ENTITY = 4
    EV_FIELD = 5
    EV_FUNCTION = 6
    EV_POINTER = 7

    # High bit of ddef_t.type marks globals written to savegames.
    DEF_SAVEGLOBAL = 1 << 15
    TYPE_MASK = DEF_SAVEGLOBAL - 1

    # Reserved global offsets (see pr_comp.h). OFS_PARM0..7 are three wide so a
    # vector argument fits in a single parameter slot.
    OFS_NULL = 0
    OFS_RETURN = 1
    OFS_PARM0 = 4
    OFS_PARM1 = 7
    OFS_PARM2 = 10
    OFS_PARM3 = 13
    OFS_PARM4 = 16
    OFS_PARM5 = 19
    OFS_PARM6 = 22
    OFS_PARM7 = 25
    RESERVED_OFS = 28
    MAX_PARMS = 8

    def self.parm_ofs(index)
      OFS_PARM0 + (index * 3)
    end

    # Opcodes in exact numeric order; the compiler emits these indices.
    OP_DONE = 0
    OP_MUL_F = 1
    OP_MUL_V = 2
    OP_MUL_FV = 3
    OP_MUL_VF = 4
    OP_DIV_F = 5
    OP_ADD_F = 6
    OP_ADD_V = 7
    OP_SUB_F = 8
    OP_SUB_V = 9
    OP_EQ_F = 10
    OP_EQ_V = 11
    OP_EQ_S = 12
    OP_EQ_E = 13
    OP_EQ_FNC = 14
    OP_NE_F = 15
    OP_NE_V = 16
    OP_NE_S = 17
    OP_NE_E = 18
    OP_NE_FNC = 19
    OP_LE = 20
    OP_GE = 21
    OP_LT = 22
    OP_GT = 23
    OP_LOAD_F = 24
    OP_LOAD_V = 25
    OP_LOAD_S = 26
    OP_LOAD_ENT = 27
    OP_LOAD_FLD = 28
    OP_LOAD_FNC = 29
    OP_ADDRESS = 30
    OP_STORE_F = 31
    OP_STORE_V = 32
    OP_STORE_S = 33
    OP_STORE_ENT = 34
    OP_STORE_FLD = 35
    OP_STORE_FNC = 36
    OP_STOREP_F = 37
    OP_STOREP_V = 38
    OP_STOREP_S = 39
    OP_STOREP_ENT = 40
    OP_STOREP_FLD = 41
    OP_STOREP_FNC = 42
    OP_RETURN = 43
    OP_NOT_F = 44
    OP_NOT_V = 45
    OP_NOT_S = 46
    OP_NOT_ENT = 47
    OP_NOT_FNC = 48
    OP_IF = 49
    OP_IFNOT = 50
    OP_CALL0 = 51
    OP_CALL1 = 52
    OP_CALL2 = 53
    OP_CALL3 = 54
    OP_CALL4 = 55
    OP_CALL5 = 56
    OP_CALL6 = 57
    OP_CALL7 = 58
    OP_CALL8 = 59
    OP_STATE = 60
    OP_GOTO = 61
    OP_AND = 62
    OP_OR = 63
    OP_BITAND = 64
    OP_BITOR = 65

    OPCODE_NAMES = %w[
      DONE MUL_F MUL_V MUL_FV MUL_VF DIV_F ADD_F ADD_V SUB_F SUB_V
      EQ_F EQ_V EQ_S EQ_E EQ_FNC NE_F NE_V NE_S NE_E NE_FNC
      LE GE LT GT LOAD_F LOAD_V LOAD_S LOAD_ENT LOAD_FLD LOAD_FNC
      ADDRESS STORE_F STORE_V STORE_S STORE_ENT STORE_FLD STORE_FNC
      STOREP_F STOREP_V STOREP_S STOREP_ENT STOREP_FLD STOREP_FNC
      RETURN NOT_F NOT_V NOT_S NOT_ENT NOT_FNC IF IFNOT
      CALL0 CALL1 CALL2 CALL3 CALL4 CALL5 CALL6 CALL7 CALL8
      STATE GOTO AND OR BITAND BITOR
    ].freeze

    Statement = Data.define(:op, :a, :b, :c)
    # type carries DEF_SAVEGLOBAL already stripped; save_global keeps the flag.
    Def = Data.define(:type, :ofs, :name, :save_global)
    # first_statement < 0 means "builtin number -first_statement".
    Function = Data.define(:first_statement, :parm_start, :locals, :profile,
                           :name, :file, :numparms, :parm_size)

    class Error < RuntimeError; end
  end
end
