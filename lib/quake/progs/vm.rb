# frozen_string_literal: true

require_relative "types"
require_relative "program"
require_relative "edicts"

module Quake
  module Progs
    # PR_RunError (pr_exec.c:236-262). The C original prints the failing
    # statement plus a stack trace and then longjmps out through Host_Error; we
    # carry the same text in the exception message and unwind the QC stack the
    # same way (pr_depth = 0).
    class ExecutionError < Error; end

    # PR_ExecuteProgram (pr_exec.c:333-693): the QuakeC stack machine.
    #
    # Representation notes (see the port contract):
    #   * globals are one Ruby Array holding a Float or an Integer per word,
    #     standing in for C's eval_t union. Word copies move the value as-is.
    #   * an `entity` value is the edict INDEX, not a byte offset from
    #     sv.edicts. OP_NOT_ENT is therefore "index == 0" (is world).
    #   * a `pointer` value is a byte offset into edicts.memory, exactly like
    #     the C engine's `(byte *)ptr - (byte *)sv.edicts`; see Edicts#pointer.
    #     Unlike the C we bounds-check it before writing through it.
    #   * strings: handle >= 0 is a byte offset into the progs string lump,
    #     handle < 0 is -index-1 into a runtime table (PR_SetString,
    #     pr_exec.c:696-757).
    class Vm
      MAX_STACK_DEPTH = 32   # pr_exec.c:41
      LOCALSTACK_SIZE = 2048 # pr_exec.c:45
      RUNAWAY = 1_000_000    # pr_exec.c:399

      attr_reader :program, :edicts, :globals, :argc, :depth
      attr_accessor :builtins, :server_active, :trace

      def initialize(program, edicts: nil, builtins: nil, max_edicts: Edicts::MAX_EDICTS)
        @program = program
        @edicts = edicts || Edicts.new(program, max_edicts: max_edicts)
        @builtins = builtins
        @globals = program.initial_globals.dup
        @statement_words = program.statement_words
        @functions = program.functions
        @entityfields = @edicts.entityfields

        # pr_stack / pr_depth / localstack (pr_exec.c:37-46). PR_StackTrace may
        # touch pr_stack[pr_depth], so keep one extra slot.
        @stack_s = Array.new(MAX_STACK_DEPTH + 1, 0)
        @stack_f = Array.new(MAX_STACK_DEPTH + 1)
        @depth = 0
        @localstack = Array.new(LOCALSTACK_SIZE, 0)
        @localstack_used = 0

        @xfunction = nil
        @xstatement = 0
        @argc = 0
        @trace = false
        @server_active = false

        strings_reset!
        cache_offsets
      end

      # ---------------------------------------------------------------- globals

      def gf(ofs)
        v = @globals[ofs]
        v.is_a?(Float) ? v : v.to_f
      end

      def gi(ofs)
        v = @globals[ofs]
        v.is_a?(Integer) ? v : v.to_i
      end

      def gv(ofs)
        g = @globals
        [g[ofs].to_f, g[ofs + 1].to_f, g[ofs + 2].to_f]
      end

      def set_gf(ofs, value)
        @globals[ofs] = value.to_f
      end

      def set_gi(ofs, value)
        @globals[ofs] = value.to_i
      end

      def set_gv(ofs, vec, y = nil, z = nil)
        g = @globals
        if y.nil?
          g[ofs] = vec[0].to_f
          g[ofs + 1] = vec[1].to_f
          g[ofs + 2] = vec[2].to_f
        else
          g[ofs] = vec.to_f
          g[ofs + 1] = y.to_f
          g[ofs + 2] = z.to_f
        end
      end

      # Named globals, resolved through the progs globaldefs. Vector defs come
      # back as [x, y, z]; everything else is the raw word.
      def global(name)
        d = @program.global_def(name)
        raise Error, "no such global: #{name}" unless d

        d.type == EV_VECTOR ? gv(d.ofs) : @globals[d.ofs]
      end

      def set_global(name, value)
        d = @program.global_def(name)
        raise Error, "no such global: #{name}" unless d

        if d.type == EV_VECTOR
          set_gv(d.ofs, value)
        else
          @globals[d.ofs] = value
        end
        value
      end

      def global?(name)
        !@program.global_def(name).nil?
      end

      def self_edict
        @edicts[gi(self_ofs)]
      end

      def self_edict=(value)
        @globals[self_ofs] = edict_number(value)
      end

      def other_edict
        @edicts[gi(other_ofs)]
      end

      def other_edict=(value)
        @globals[other_ofs] = edict_number(value)
      end

      # ----------------------------------------------------- parameters/return

      def param_float(index)
        gf(OFS_PARM0 + (index * 3))
      end

      def param_int(index)
        gi(OFS_PARM0 + (index * 3))
      end

      def param_vector(index)
        gv(OFS_PARM0 + (index * 3))
      end

      def param_string(index)
        string(gi(OFS_PARM0 + (index * 3)))
      end

      def param_edict(index)
        @edicts[gi(OFS_PARM0 + (index * 3))]
      end

      def set_param_float(index, value)
        set_gf(OFS_PARM0 + (index * 3), value)
      end

      def set_param_int(index, value)
        set_gi(OFS_PARM0 + (index * 3), value)
      end

      def set_param_vector(index, vec)
        set_gv(OFS_PARM0 + (index * 3), vec)
      end

      def set_param_edict(index, ed)
        @globals[OFS_PARM0 + (index * 3)] = edict_number(ed)
      end

      def return_float(value)
        set_gf(OFS_RETURN, value)
      end

      def return_vector(vec)
        set_gv(OFS_RETURN, vec)
      end

      def return_int(value)
        set_gi(OFS_RETURN, value)
      end

      def return_string(handle)
        set_gi(OFS_RETURN, handle)
      end

      def return_edict(ed)
        @globals[OFS_RETURN] = edict_number(ed)
      end

      # --------------------------------------------------------------- strings

      # PR_GetString (pr_exec.c:711-733).
      def string(handle)
        handle = handle.to_i unless handle.is_a?(Integer)
        return @program.string(handle) if handle >= 0

        s = @runtime_strings[-handle - 1]
        raise ExecutionError, "invalid string offset #{handle}" if s.nil?

        s
      end

      # PR_SetString (pr_exec.c:735-757). The C keeps pointer identity, so the
      # same char* interned twice returns the same handle; we key on Ruby object
      # identity for the same effect.
      def intern(str)
        str = str.to_s
        existing = @runtime_index[str]
        return existing if existing

        @runtime_strings << str
        handle = -@runtime_strings.length
        @runtime_index[str] = handle
        handle
      end

      # PR_InitStringTable (pr_exec.c:700-709).
      def strings_reset!
        @runtime_strings = []
        @runtime_index = {}.compare_by_identity
        self
      end

      def runtime_strings
        @runtime_strings
      end

      # ------------------------------------------------------------- execution

      def function_index(name)
        @program.function_index(name)
      end

      # Convenience wrapper for engine -> QC entry points.
      def call(name_or_index, self_edict: nil, other_edict: nil)
        index = if name_or_index.is_a?(Numeric)
                  name_or_index.to_i
                else
                  function_index(name_or_index)
                end
        raise ExecutionError, "unknown QuakeC function #{name_or_index.inspect}" if index.nil?

        self.self_edict = self_edict unless self_edict.nil?
        self.other_edict = other_edict unless other_edict.nil?
        execute(index)
        nil
      end

      # PR_ExecuteProgram (pr_exec.c:333-693).
      #
      # The dispatch below switches on literal opcode numbers rather than the
      # OP_* constants so Ruby can compile the whole thing to a single
      # opt_case_dispatch jump table -- with named constants it degrades into 66
      # chained comparisons, which this loop runs millions of times per second.
      # test/progs/vm_test.rb pins the literals to types.rb.
      def execute(fnum)
        fnum = fnum.is_a?(Numeric) ? fnum.to_i : (function_index(fnum) || 0)
        if fnum <= 0 || fnum >= @functions.length
          raise run_error("PR_ExecuteProgram: NULL function")
        end

        f = @functions[fnum]
        runaway = RUNAWAY
        exitdepth = @depth
        s = enter_function(f)

        words = @statement_words
        globals = @globals
        functions = @functions
        memory = @edicts.memory
        mem_len = memory.length
        entityfields = @entityfields

        while true # rubocop:disable Style/InfiniteLoop
          s += 1
          i = s * 4
          op = words[i]
          a = words[i + 1]
          b = words[i + 2]
          c = words[i + 3]

          runaway -= 1
          raise run_error("runaway loop error", s) if runaway.zero?

          print_statement(s) if @trace

          case op
          when 6 # OP_ADD_F
            globals[c] = globals[a] + globals[b]
          when 7 # OP_ADD_V
            globals[c] = globals[a] + globals[b]
            globals[c + 1] = globals[a + 1] + globals[b + 1]
            globals[c + 2] = globals[a + 2] + globals[b + 2]
          when 8 # OP_SUB_F
            globals[c] = globals[a] - globals[b]
          when 9 # OP_SUB_V
            globals[c] = globals[a] - globals[b]
            globals[c + 1] = globals[a + 1] - globals[b + 1]
            globals[c + 2] = globals[a + 2] - globals[b + 2]
          when 1 # OP_MUL_F
            globals[c] = globals[a] * globals[b]
          when 2 # OP_MUL_V -- dot product, produces a float
            globals[c] = (globals[a] * globals[b]) +
                         (globals[a + 1] * globals[b + 1]) +
                         (globals[a + 2] * globals[b + 2])
          when 3 # OP_MUL_FV
            v = globals[a]
            globals[c] = v * globals[b]
            globals[c + 1] = v * globals[b + 1]
            globals[c + 2] = v * globals[b + 2]
          when 4 # OP_MUL_VF
            v = globals[b]
            globals[c] = v * globals[a]
            globals[c + 1] = v * globals[a + 1]
            globals[c + 2] = v * globals[a + 2]
          when 5 # OP_DIV_F -- C divides floats, so 1/0 is an infinity
            globals[c] = globals[a] / globals[b].to_f

          when 64 # OP_BITAND -- C truncates both operands to int, result float
            globals[c] = (globals[a].to_i & globals[b].to_i).to_f
          when 65 # OP_BITOR
            globals[c] = (globals[a].to_i | globals[b].to_i).to_f

          when 21 # OP_GE
            globals[c] = globals[a] >= globals[b] ? 1.0 : 0.0
          when 20 # OP_LE
            globals[c] = globals[a] <= globals[b] ? 1.0 : 0.0
          when 23 # OP_GT
            globals[c] = globals[a] > globals[b] ? 1.0 : 0.0
          when 22 # OP_LT
            globals[c] = globals[a] < globals[b] ? 1.0 : 0.0
          when 62 # OP_AND
            globals[c] = globals[a] != 0 && globals[b] != 0 ? 1.0 : 0.0
          when 63 # OP_OR
            globals[c] = globals[a] != 0 || globals[b] != 0 ? 1.0 : 0.0

          when 44 # OP_NOT_F
            globals[c] = globals[a] == 0 ? 1.0 : 0.0
          when 45 # OP_NOT_V
            globals[c] = globals[a] == 0 && globals[a + 1] == 0 && globals[a + 2] == 0 ? 1.0 : 0.0
          when 46 # OP_NOT_S -- null handle or empty string
            h = globals[a]
            globals[c] = h == 0 || string(h).empty? ? 1.0 : 0.0
          when 48 # OP_NOT_FNC
            globals[c] = globals[a] == 0 ? 1.0 : 0.0
          when 47 # OP_NOT_ENT -- true when the entity is the world edict
            globals[c] = globals[a] == 0 ? 1.0 : 0.0

          when 10 # OP_EQ_F
            globals[c] = globals[a] == globals[b] ? 1.0 : 0.0
          when 11 # OP_EQ_V
            globals[c] = globals[a] == globals[b] &&
                         globals[a + 1] == globals[b + 1] &&
                         globals[a + 2] == globals[b + 2] ? 1.0 : 0.0
          when 12 # OP_EQ_S -- compares string CONTENT, not the handles
            globals[c] = string(globals[a]) == string(globals[b]) ? 1.0 : 0.0
          when 13 # OP_EQ_E
            globals[c] = globals[a] == globals[b] ? 1.0 : 0.0
          when 14 # OP_EQ_FNC
            globals[c] = globals[a] == globals[b] ? 1.0 : 0.0

          when 15 # OP_NE_F
            globals[c] = globals[a] == globals[b] ? 0.0 : 1.0
          when 16 # OP_NE_V
            globals[c] = globals[a] == globals[b] &&
                         globals[a + 1] == globals[b + 1] &&
                         globals[a + 2] == globals[b + 2] ? 0.0 : 1.0
          when 17 # OP_NE_S -- the raw strcmp() sign, not a boolean
            globals[c] = (string(globals[a]) <=> string(globals[b])).to_f
          when 18 # OP_NE_E
            globals[c] = globals[a] == globals[b] ? 0.0 : 1.0
          when 19 # OP_NE_FNC
            globals[c] = globals[a] == globals[b] ? 0.0 : 1.0

          when 31, 33, 34, 35, 36 # OP_STORE_F/_S/_ENT/_FLD/_FNC -- raw word copy
            globals[b] = globals[a]
          when 32 # OP_STORE_V
            globals[b] = globals[a]
            globals[b + 1] = globals[a + 1]
            globals[b + 2] = globals[a + 2]

          when 37, 39, 40, 41, 42 # OP_STOREP_F/_S/_ENT/_FLD/_FNC
            ptr = globals[b]
            raise run_error("bad pointer #{ptr.inspect}", s) unless
              ptr.is_a?(Integer) && ptr >= 0 && (ptr & 3).zero? && (ptr >> 2) < mem_len

            memory[ptr >> 2] = globals[a]
          when 38 # OP_STOREP_V
            ptr = globals[b]
            raise run_error("bad pointer #{ptr.inspect}", s) unless
              ptr.is_a?(Integer) && ptr >= 0 && (ptr & 3).zero? && (ptr >> 2) + 2 < mem_len

            j = ptr >> 2
            memory[j] = globals[a]
            memory[j + 1] = globals[a + 1]
            memory[j + 2] = globals[a + 2]

          when 30 # OP_ADDRESS -- Edicts#pointer, inlined for speed
            ednum = globals[a]
            raise run_error("assignment to world entity", s) if ednum == 0 && @server_active

            globals[c] = (((ednum * entityfields) + globals[b]) * 4).to_i

          when 24, 26, 27, 28, 29 # OP_LOAD_F/_S/_ENT/_FLD/_FNC
            globals[c] = memory[(globals[a] * entityfields) + globals[b]]
          when 25 # OP_LOAD_V
            j = (globals[a] * entityfields) + globals[b]
            globals[c] = memory[j]
            globals[c + 1] = memory[j + 1]
            globals[c + 2] = memory[j + 2]

          when 50 # OP_IFNOT -- tests the raw word, and the jump is relative
            s += b - 1 if globals[a] == 0
          when 49 # OP_IF
            s += b - 1 if globals[a] != 0
          when 61 # OP_GOTO -- uses operand a, not b
            s += a - 1

          when 51, 52, 53, 54, 55, 56, 57, 58, 59 # OP_CALL0..OP_CALL8
            @argc = op - 51
            fnum2 = globals[a]
            raise run_error("NULL function", s) if fnum2 == 0

            fnum2 = fnum2.to_i
            newf = functions[fnum2]
            raise run_error("bad function number #{fnum2}", s) if newf.nil?

            @xstatement = s
            first = newf.first_statement
            if first.negative?
              # Negative statements are builtins; no stack frame is pushed.
              raise run_error("no builtins installed", s) if @builtins.nil?

              @builtins.call(-first, self)
            else
              s = enter_function(newf)
            end

          when 0, 43 # OP_DONE / OP_RETURN -- both copy three words to OFS_RETURN
            # The copies are sequential, exactly like the C: OP_DONE has a == 0,
            # so globals[2] and globals[3] pick up the value just written.
            globals[1] = globals[a]
            globals[2] = globals[a + 1]
            globals[3] = globals[a + 2]

            @xstatement = s
            s = leave_function
            return nil if @depth == exitdepth

          when 60 # OP_STATE
            ednum = globals[@self_ofs]
            base = (ednum * entityfields).to_i
            memory[base + @f_nextthink] = globals[@time_ofs] + 0.1
            memory[base + @f_frame] = globals[a]
            memory[base + @f_think] = globals[b]

          else
            raise run_error("Bad opcode #{op.inspect}", s)
          end
        end
      end

      # ------------------------------------------------------------ diagnostics

      # PR_StackTrace (pr_exec.c:180-199), with the statement index added.
      def stack_trace(statement = @xstatement)
        return ["<NO STACK>"] if @depth.zero?

        lines = [frame_line(@xfunction, statement)]
        (@depth - 1).downto(0) { |i| lines << frame_line(@stack_f[i], @stack_s[i]) }
        lines
      end

      # PR_PrintStatement (pr_exec.c:146-176).
      def statement_text(index)
        words = @statement_words
        i = index * 4
        op = words[i]
        return "bad statement #{index}" if op.nil?

        a = words[i + 1]
        b = words[i + 2]
        c = words[i + 3]
        text = +"#{(OPCODE_NAMES[op] || op.to_s).ljust(10)} "
        case op
        when OP_IF, OP_IFNOT
          text << "#{global_string(a)}branch #{b}"
        when OP_GOTO
          text << "branch #{a}"
        when OP_STORE_F..OP_STORE_FNC
          text << global_string(a) << global_string_no_contents(b)
        else
          text << global_string(a) unless a.zero?
          text << global_string(b) unless b.zero?
          text << global_string_no_contents(c) unless c.zero?
        end
        text
      end

      def print_statement(index)
        $stderr.puts(statement_text(index))
      end

      # PR_RunError (pr_exec.c:236-262). Builds the exception (message = failing
      # statement + stack trace + reason) and then dumps the QC stack so the
      # next execute starts clean, exactly like the C's `pr_depth = 0`.
      def run_error(message, statement = @xstatement)
        lines = []
        lines << statement_text(statement) if statement && statement >= 0
        lines.concat(stack_trace(statement))
        lines << message
        @depth = 0
        @localstack_used = 0
        @xfunction = nil
        ExecutionError.new(lines.join("\n"))
      end

      private

      def cache_offsets
        @self_ofs = @program.global_offset("self")
        @other_ofs = @program.global_offset("other")
        @time_ofs = @program.global_offset("time")
        fields = @edicts.fields
        @f_nextthink = fields.nextthink
        @f_frame = fields.frame
        @f_think = fields.think
      end

      def self_ofs
        @self_ofs || raise(Error, "progs.dat has no 'self' global")
      end

      def other_ofs
        @other_ofs || raise(Error, "progs.dat has no 'other' global")
      end

      def edict_number(value)
        case value
        when nil then 0
        when Integer then value
        when Numeric then value.to_i
        else value.num
        end
      end

      # PR_EnterFunction (pr_exec.c:271-310). Returns the new statement counter,
      # already offset by -1 for the loop's s++.
      def enter_function(f)
        @stack_s[@depth] = @xstatement
        @stack_f[@depth] = @xfunction
        @depth += 1
        raise run_error("stack overflow") if @depth >= MAX_STACK_DEPTH

        # Save off any locals that the new function steps on. Locals live in the
        # globals block; they are never zeroed, only saved and restored.
        locals = f.locals
        raise run_error("PR_ExecuteProgram: locals stack overflow") if @localstack_used + locals > LOCALSTACK_SIZE

        globals = @globals
        stack = @localstack
        used = @localstack_used
        parm_start = f.parm_start
        i = 0
        while i < locals
          stack[used + i] = globals[parm_start + i]
          i += 1
        end
        @localstack_used = used + locals

        # Copy parameters out of the OFS_PARM0 slots (stride 3) into the
        # function's locals, one word per parm_size.
        o = parm_start
        parm_size = f.parm_size
        numparms = f.numparms
        i = 0
        while i < numparms
          src = OFS_PARM0 + (i * 3)
          size = parm_size[i]
          j = 0
          while j < size
            globals[o] = globals[src + j]
            o += 1
            j += 1
          end
          i += 1
        end

        @xfunction = f
        f.first_statement - 1
      end

      # PR_LeaveFunction (pr_exec.c:317-341).
      def leave_function
        raise run_error("prog stack underflow") if @depth <= 0

        f = @xfunction
        locals = f.locals
        used = @localstack_used - locals
        raise run_error("PR_ExecuteProgram: locals stack underflow") if used.negative?

        @localstack_used = used
        globals = @globals
        stack = @localstack
        parm_start = f.parm_start
        i = 0
        while i < locals
          globals[parm_start + i] = stack[used + i]
          i += 1
        end

        @depth -= 1
        @xfunction = @stack_f[@depth]
        @stack_s[@depth]
      end

      def frame_line(f, statement)
        return "<NO FUNCTION>" if f.nil?

        format("%12s : %s (statement %d)", f.file, f.name, statement.to_i)
      end

      # PR_GlobalString / PR_GlobalStringNoContents (pr_edict.c:437-482).
      def global_string(ofs)
        d = global_def_at(ofs)
        line = d ? "#{ofs}(#{d.name})#{value_string(d.type, ofs)}" : "#{ofs}(???)"
        "#{line.ljust(20)} "
      end

      def global_string_no_contents(ofs)
        d = global_def_at(ofs)
        line = d ? "#{ofs}(#{d.name})" : "#{ofs}(???)"
        "#{line.ljust(20)} "
      end

      def global_def_at(ofs)
        @global_defs_at ||= @program.globaldefs.each_with_object({}) do |d, h|
          h[d.ofs] ||= d
        end
        @global_defs_at[ofs]
      end

      # PR_ValueString (pr_edict.c:373-425), trimmed to what tracing needs.
      def value_string(type, ofs)
        g = @globals
        case type
        when EV_STRING then string(g[ofs])
        when EV_ENTITY then "entity #{g[ofs].to_i}"
        when EV_FUNCTION then @functions[g[ofs].to_i]&.name.to_s
        when EV_FIELD then @program.fielddefs.find { |d| d.ofs == g[ofs].to_i }&.name.to_s
        when EV_VOID then "void"
        when EV_VECTOR then format("'%5.1f %5.1f %5.1f'", g[ofs].to_f, g[ofs + 1].to_f, g[ofs + 2].to_f)
        when EV_POINTER then "pointer"
        else g[ofs].to_s
        end
      end
    end
  end
end
