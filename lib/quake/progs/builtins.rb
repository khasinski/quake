# frozen_string_literal: true

require_relative "types"

module Quake
  module Progs
    # Also defined by lib/quake/progs/vm.rb; declared here so this file can be
    # required on its own.
    ExecutionError = Class.new(Error) unless defined?(ExecutionError)

    # The QuakeC builtin table (pr_cmds.c). Every entry is one of the negative
    # "first_statement" functions in progs.dat: QuakeC calls them like normal
    # functions and the engine services them here.
    #
    # Numbering follows the NetQuake table at pr_cmds.c:1984-2098 (the
    # NQ_HACK paths); ref/id-quake/WinQuake/pr_cmds.c:1832-1932 is identical
    # apart from PF_break aborting through a null pointer. Slots the original
    # fills with PF_Fixme raise, exactly like PF_Fixme (pr_cmds.c:1977-1981).
    #
    # Nothing in here touches the renderer, the mixer or the engine directly:
    # every engine service is a call on `host` (Quake::Server::Server).
    class Builtins
      # server.h / defs.qc
      FL_FLY = 1
      FL_SWIM = 2
      FL_ONGROUND = 512
      SOLID_NOT = 0
      CONTENTS_EMPTY = -1

      # WriteDest destinations (pr_cmds.c:1541-1545)
      MSG_BROADCAST = 0
      MSG_ONE = 1
      MSG_ALL = 2
      MSG_INIT = 3

      # movetype_t values accepted by traceline's "nomonsters" argument
      MOVE_TYPES = { 0 => :normal, 1 => :nomonsters, 2 => :missile }.freeze

      DEG_TO_RAD = ::Math::PI * 2 / 360

      # Dispatch table: index == builtin number, value == method name. An Array
      # beats a Hash here because the VM calls this on every OP_CALL to a
      # builtin and the numbers are dense.
      TABLE = [
        nil,                  # 0 PF_Fixme
        :pf_makevectors,      # 1
        :pf_setorigin,        # 2
        :pf_setmodel,         # 3
        :pf_setsize,          # 4
        nil,                  # 5 setabssize -- PF_Fixme in NQ
        :pf_break,            # 6
        :pf_random,           # 7
        :pf_sound,            # 8
        :pf_normalize,        # 9
        :pf_error,            # 10
        :pf_objerror,         # 11
        :pf_vlen,             # 12
        :pf_vectoyaw,         # 13
        :pf_spawn,            # 14
        :pf_remove,           # 15
        :pf_traceline,        # 16
        :pf_checkclient,      # 17
        :pf_find,             # 18
        :pf_precache_sound,   # 19
        :pf_precache_model,   # 20
        :pf_stuffcmd,         # 21
        :pf_findradius,       # 22
        :pf_bprint,           # 23
        :pf_sprint,           # 24
        :pf_dprint,           # 25
        :pf_ftos,             # 26
        :pf_vtos,             # 27
        :pf_coredump,         # 28
        :pf_traceon,          # 29
        :pf_traceoff,         # 30
        :pf_eprint,           # 31
        :pf_walkmove,         # 32
        nil,                  # 33 PF_Fixme
        :pf_droptofloor,      # 34
        :pf_lightstyle,       # 35
        :pf_rint,             # 36
        :pf_floor,            # 37
        :pf_ceil,             # 38
        nil,                  # 39 PF_Fixme
        :pf_checkbottom,      # 40
        :pf_pointcontents,    # 41
        nil,                  # 42 PF_Fixme
        :pf_fabs,             # 43
        :pf_aim,              # 44
        :pf_cvar,             # 45
        :pf_localcmd,         # 46
        :pf_nextent,          # 47
        :pf_particle,         # 48
        :pf_changeyaw,        # 49
        nil,                  # 50 PF_Fixme
        :pf_vectoangles,      # 51
        :pf_write_byte,       # 52
        :pf_write_char,       # 53
        :pf_write_short,      # 54
        :pf_write_long,       # 55
        :pf_write_coord,      # 56
        :pf_write_angle,      # 57
        :pf_write_string,     # 58
        :pf_write_entity,     # 59
        nil, nil, nil, nil, nil, nil, nil, # 60-66 PF_Fixme (QUAKE2 slots)
        :pf_movetogoal,       # 67 SV_MoveToGoal
        :pf_precache_file,    # 68
        :pf_makestatic,       # 69
        :pf_changelevel,      # 70
        nil,                  # 71 PF_Fixme
        :pf_cvar_set,         # 72
        :pf_centerprint,      # 73
        :pf_ambientsound,     # 74
        :pf_precache_model,   # 75 precache_model2
        :pf_precache_sound,   # 76 precache_sound2
        :pf_precache_file,    # 77 precache_file2
        :pf_setspawnparms     # 78
      ].freeze

      # Diagnostics only (PR_PrintStatement, error messages). QuakeC names, not
      # our method names.
      NAMES = {
        1 => "makevectors", 2 => "setorigin", 3 => "setmodel", 4 => "setsize",
        5 => "setabssize", 6 => "break", 7 => "random", 8 => "sound",
        9 => "normalize", 10 => "error", 11 => "objerror", 12 => "vlen",
        13 => "vectoyaw", 14 => "spawn", 15 => "remove", 16 => "traceline",
        17 => "checkclient", 18 => "find", 19 => "precache_sound",
        20 => "precache_model", 21 => "stuffcmd", 22 => "findradius",
        23 => "bprint", 24 => "sprint", 25 => "dprint", 26 => "ftos",
        27 => "vtos", 28 => "coredump", 29 => "traceon", 30 => "traceoff",
        31 => "eprint", 32 => "walkmove", 34 => "droptofloor",
        35 => "lightstyle", 36 => "rint", 37 => "floor", 38 => "ceil",
        40 => "checkbottom", 41 => "pointcontents", 43 => "fabs", 44 => "aim",
        45 => "cvar", 46 => "localcmd", 47 => "nextent", 48 => "particle",
        49 => "ChangeYaw", 51 => "vectoangles", 52 => "WriteByte",
        53 => "WriteChar", 54 => "WriteShort", 55 => "WriteLong",
        56 => "WriteCoord", 57 => "WriteAngle", 58 => "WriteString",
        59 => "WriteEntity", 67 => "movetogoal", 68 => "precache_file",
        69 => "makestatic", 70 => "changelevel", 72 => "cvar_set",
        73 => "centerprint", 74 => "ambientsound", 75 => "precache_model2",
        76 => "precache_sound2", 77 => "precache_file2", 78 => "setspawnparms"
      }.freeze

      attr_reader :host

      def initialize(host)
        @host = host
        @global_ofs = {}
        @global_ofs_program = nil
      end

      # Dispatch. Unknown or PF_Fixme slots raise like PF_Fixme
      # (pr_cmds.c:1977-1981).
      def call(number, vm)
        sym = TABLE[number] if number.is_a?(Integer) && number >= 0 && number < TABLE.size
        raise ExecutionError, "PF_Fixme: unimplemented builtin ##{number}" if sym.nil?

        __send__(sym, vm)
      end

      def implemented?(number)
        number.is_a?(Integer) && number >= 0 && number < TABLE.size && !TABLE[number].nil?
      end

      # ==================================================================
      # maths helpers -- shared with the rest of the server layer through
      # module methods so nobody re-derives them.
      # ==================================================================

      # AngleVectors (mathlib.c:280-305). Note the negated pitch in forward[2]
      # and that `right` is left-handed (Quake's "right" points the way a
      # right-handed cross product would call left).
      def self.angle_vectors(angles)
        angle = angles[1] * DEG_TO_RAD
        sy = ::Math.sin(angle)
        cy = ::Math.cos(angle)
        angle = angles[0] * DEG_TO_RAD
        sp = ::Math.sin(angle)
        cp = ::Math.cos(angle)
        angle = angles[2] * DEG_TO_RAD
        sr = ::Math.sin(angle)
        cr = ::Math.cos(angle)

        forward = [cp * cy, cp * sy, -sp]
        right = [(-1 * sr * sp * cy) + (-1 * cr * -sy),
                 (-1 * sr * sp * sy) + (-1 * cr * cy),
                 -1 * sr * cp]
        up = [(cr * sp * cy) + (-sr * -sy),
              (cr * sp * sy) + (-sr * cy),
              cr * cp]
        [forward, right, up]
      end

      # anglemod (mathlib.c:158-170): the 16-bit quantized version id shipped,
      # not a plain fmod. ChangeYaw depends on the quantization.
      def self.anglemod(a)
        (360.0 / 65_536) * ((a * (65_536 / 360.0)).to_i & 65_535)
      end

      # ==================================================================
      # #1 .. #15
      # ==================================================================

      # PF_makevectors (pr_cmds.c:128-133)
      def pf_makevectors(vm)
        forward, right, up = Builtins.angle_vectors(vm.param_vector(0))
        vm.set_gv(global_ofs(vm, "v_forward"), forward)
        vm.set_gv(global_ofs(vm, "v_right"), right)
        vm.set_gv(global_ofs(vm, "v_up"), up)
      end

      # PF_setorigin (pr_cmds.c:146-156)
      def pf_setorigin(vm)
        ed = vm.param_edict(0)
        ed.set_vector(vm.edicts.fields.origin, vm.param_vector(1))
        link(ed)
      end

      # PF_setmodel (pr_cmds.c:267-311), NQ path. The model must already be in
      # sv.model_precache; setmodel never adds one.
      def pf_setmodel(vm)
        ed = vm.param_edict(0)
        handle = vm.param_int(1)
        name = vm.string(handle)

        index = model_index(name)
        raise ExecutionError, "no precache: #{name}\n" if index.nil?

        fields = vm.edicts.fields
        ed.set(fields.model, handle)
        ed.set(fields.modelindex, index.to_f)

        mins, maxs = @host.model_bounds(name)
        set_min_max_size(vm, ed, mins || [0.0, 0.0, 0.0], maxs || [0.0, 0.0, 0.0])
        link(ed)
      end

      # PF_setsize (pr_cmds.c:236-260) -- NQ routes through SetMinMaxSize.
      def pf_setsize(vm)
        ed = vm.param_edict(0)
        set_min_max_size(vm, ed, vm.param_vector(1), vm.param_vector(2))
        link(ed)
      end

      # PF_break (pr_cmds.c:717-728). The original aborts into a debugger; a
      # QuakeC-level error is the closest sane thing here.
      def pf_break(_vm)
        @host.dprint("break statement\n")
        raise ExecutionError, "break statement"
      end

      # PF_random (pr_cmds.c:534-541). rand() & 0x7fff over 0x7fff, so 1.0 is
      # reachable -- QuakeC leans on the range being [0,1].
      def pf_random(vm)
        vm.return_float((rand(0x8000) & 0x7fff) / 32_767.0)
      end

      # PF_sound (pr_cmds.c:678-715)
      def pf_sound(vm)
        ed = vm.param_edict(0)
        channel = vm.param_float(1).to_i
        sample = vm.param_string(2)
        volume = (vm.param_float(3) * 255).to_i
        attenuation = vm.param_float(4)

        raise ExecutionError, "PF_sound: volume = #{volume}" if volume.negative? || volume > 255
        if attenuation.negative? || attenuation > 4
          raise ExecutionError, "PF_sound: attenuation = #{attenuation}"
        end
        raise ExecutionError, "PF_sound: channel = #{channel}" if channel.negative? || channel > 7

        @host.start_sound(ed, channel, sample, volume, attenuation)
      end

      # PF_normalize (pr_cmds.c:417-442)
      def pf_normalize(vm)
        x, y, z = vm.param_vector(0)
        length = ::Math.sqrt((x * x) + (y * y) + (z * z))
        if length.zero?
          vm.return_vector([0.0, 0.0, 0.0])
        else
          inv = 1 / length
          vm.return_vector([x * inv, y * inv, z * inv])
        end
      end

      # PF_error (pr_cmds.c:75-92). Terminal: kills the server.
      def pf_error(vm)
        message = var_string(vm, 0)
        @host.error("======SERVER ERROR:\n#{message}\n")
        raise ExecutionError, "Program error: #{message}"
      end

      # PF_objerror (pr_cmds.c:94-117). Removes self, then aborts.
      def pf_objerror(vm)
        message = var_string(vm, 0)
        ed = vm.self_edict
        @host.obj_error(ed, "======OBJECT ERROR:\n#{message}\n")
        free_edict(vm, ed) if ed
        raise ExecutionError, "Program error: #{message}"
      end

      # PF_vlen (pr_cmds.c:444-461)
      def pf_vlen(vm)
        x, y, z = vm.param_vector(0)
        vm.return_float(::Math.sqrt((x * x) + (y * y) + (z * z)))
      end

      # PF_vectoyaw (pr_cmds.c:463-484). Truncated to whole degrees, like the
      # original's (int) cast.
      def pf_vectoyaw(vm)
        x, y, = vm.param_vector(0)
        if y.zero? && x.zero?
          vm.return_float(0.0)
        else
          yaw = (::Math.atan2(y, x) * 180 / ::Math::PI).to_i
          yaw += 360 if yaw.negative?
          vm.return_float(yaw.to_f)
        end
      end

      # PF_spawn (pr_cmds.c:1067-1074)
      def pf_spawn(vm)
        vm.return_edict(vm.edicts.alloc)
      end

      # PF_remove (pr_cmds.c:1076-1083)
      def pf_remove(vm)
        free_edict(vm, vm.param_edict(0))
      end

      # ==================================================================
      # #16 .. #31
      # ==================================================================

      # PF_traceline (pr_cmds.c:730-772). Writes all nine trace_* globals; a
      # miss reports the world entity, never nil.
      def pf_traceline(vm)
        v1 = vm.param_vector(0)
        v2 = vm.param_vector(1)
        type = MOVE_TYPES.fetch(vm.param_float(2).to_i, :normal)
        pass = vm.param_edict(3)

        zero = [0.0, 0.0, 0.0]
        trace = @host.world&.move(v1, zero, zero, v2, type, pass)
        set_trace_globals(vm, trace, v2)
      end

      # PF_checkclient (pr_cmds.c:826-869). The PVS walk lives in the server.
      def pf_checkclient(vm)
        ent = @host.check_client || vm.edicts.world
        vm.return_edict(ent)
      end

      # PF_Find (pr_cmds.c:1086-1112). Scans forward from start+1 comparing the
      # contents of a .string field; the world entity means "not found".
      def pf_find(vm)
        edicts = vm.edicts
        index = vm.param_edict(0).num
        field = vm.param_int(1)
        match = vm.param_string(2)
        raise ExecutionError, "PF_Find: bad search string" if match.nil?

        index += 1
        while index < edicts.num_edicts
          ed = edicts[index]
          unless ed.free?
            if vm.string(ed.get(field).to_i) == match
              vm.return_edict(ed)
              return
            end
          end
          index += 1
        end

        vm.return_edict(edicts.world)
      end

      # PF_precache_sound (pr_cmds.c:1128-1163)
      def pf_precache_sound(vm)
        precache(vm, "PF_precache_sound") { |name| @host.precache_sound(name) }
      end

      # PF_precache_model (pr_cmds.c:1165-1201)
      def pf_precache_model(vm)
        precache(vm, "PF_precache_model") { |name| @host.precache_model(name) }
      end

      # PF_stuffcmd (pr_cmds.c:882-911)
      def pf_stuffcmd(vm)
        ed = vm.param_edict(0)
        entnum = ed.num
        raise ExecutionError, "PF_stuffcmd: Parm 0 not a client" if entnum < 1 || entnum > max_clients

        @host.stuffcmd(ed, vm.param_string(1))
      end

      # PF_findradius (pr_cmds.c:981-1013). Distance is measured to the bbox
      # centre, and the .chain list comes out in descending edict order with
      # the world entity as its terminator.
      def pf_findradius(vm)
        edicts = vm.edicts
        fields = edicts.fields
        origin = vm.param_vector(0)
        radius = vm.param_float(1)
        chain = edicts.world

        index = 1
        while index < edicts.num_edicts
          ed = edicts[index]
          index += 1
          next if ed.free?
          next if ed.get(fields.solid) == SOLID_NOT

          eorigin = ed.get_vector(fields.origin)
          emins = ed.get_vector(fields.mins)
          emaxs = ed.get_vector(fields.maxs)
          dx = origin[0] - (eorigin[0] + ((emins[0] + emaxs[0]) * 0.5))
          dy = origin[1] - (eorigin[1] + ((emins[1] + emaxs[1]) * 0.5))
          dz = origin[2] - (eorigin[2] + ((emins[2] + emaxs[2]) * 0.5))
          next if ::Math.sqrt((dx * dx) + (dy * dy) + (dz * dz)) > radius

          ed.set(fields.chain, chain.num)
          chain = ed
        end

        vm.return_edict(chain)
      end

      # PF_bprint (pr_cmds.c:313-334), NQ path -- no print level.
      def pf_bprint(vm)
        @host.bprint(var_string(vm, 0))
      end

      # PF_sprint (pr_cmds.c:336-380), NQ path.
      def pf_sprint(vm)
        ed = vm.param_edict(0)
        message = var_string(vm, 1)
        entnum = ed.num
        if entnum < 1 || entnum > max_clients
          @host.dprint("tried to sprint to a non-client\n")
          return
        end

        @host.sprint(ed, message)
      end

      # PF_dprint (pr_cmds.c:1015-1024)
      def pf_dprint(vm)
        @host.dprint(var_string(vm, 0))
      end

      # PF_ftos (pr_cmds.c:1028-1039)
      def pf_ftos(vm)
        value = vm.param_float(0)
        text = value == value.to_i ? format("%d", value.to_i) : format("%5.1f", value)
        vm.return_string(vm.intern(text))
      end

      # PF_vtos (pr_cmds.c:1050-1055)
      def pf_vtos(vm)
        x, y, z = vm.param_vector(0)
        vm.return_string(vm.intern(format("'%5.1f %5.1f %5.1f'", x, y, z)))
      end

      # PF_coredump (pr_cmds.c:1203-1207) -> ED_PrintEdicts. We have no console
      # of our own down here, so it goes out through the developer print.
      def pf_coredump(vm)
        edicts = vm.edicts
        @host.dprint("#{edicts.num_edicts} entities\n")
        edicts.each_active { |ed| @host.dprint(@host.entity_print(ed).to_s) }
      end

      # PF_traceon / PF_traceoff (pr_cmds.c:1209-1219)
      def pf_traceon(vm)
        vm.trace = true
      end

      def pf_traceoff(vm)
        vm.trace = false
      end

      # PF_eprint (pr_cmds.c:1221-1225)
      def pf_eprint(vm)
        @host.dprint(@host.entity_print(vm.param_edict(0)).to_s)
      end

      # ==================================================================
      # #32 .. #51
      # ==================================================================

      # PF_walkmove (pr_cmds.c:1227-1263). Only things that are standing,
      # flying or swimming can step.
      def pf_walkmove(vm)
        ed = vm.self_edict
        yaw = vm.param_float(0)
        dist = vm.param_float(1)

        flags = ed.get(vm.edicts.fields.flags).to_i
        if (flags & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?
          vm.return_float(0.0)
          return
        end

        vm.return_float(@host.walk_move(ed, yaw, dist) ? 1.0 : 0.0)
      end

      # PF_droptofloor (pr_cmds.c:1265-1294)
      def pf_droptofloor(vm)
        vm.return_float(@host.drop_to_floor(vm.self_edict) ? 1.0 : 0.0)
      end

      # PF_lightstyle (pr_cmds.c:1296-1338)
      def pf_lightstyle(vm)
        @host.lightstyle(vm.param_float(0).to_i, vm.param_string(1))
      end

      # PF_rint (pr_cmds.c:1340-1349). Round half away from zero via a
      # truncating cast -- NOT Ruby's banker's rounding.
      def pf_rint(vm)
        f = vm.param_float(0)
        vm.return_float((f.positive? ? (f + 0.5).to_i : (f - 0.5).to_i).to_f)
      end

      # PF_floor (pr_cmds.c:1351-1355)
      def pf_floor(vm)
        vm.return_float(vm.param_float(0).floor.to_f)
      end

      # PF_ceil (pr_cmds.c:1357-1361)
      def pf_ceil(vm)
        vm.return_float(vm.param_float(0).ceil.to_f)
      end

      # PF_checkbottom (pr_cmds.c:1364-1377)
      def pf_checkbottom(vm)
        vm.return_float(@host.check_bottom(vm.param_edict(0)) ? 1.0 : 0.0)
      end

      # PF_pointcontents (pr_cmds.c:1379-1391)
      def pf_pointcontents(vm)
        contents = @host.world&.point_contents(vm.param_vector(0)) || CONTENTS_EMPTY
        vm.return_float(contents.to_f)
      end

      # PF_fabs (pr_cmds.c:1041-1048)
      def pf_fabs(vm)
        vm.return_float(vm.param_float(0).abs)
      end

      # PF_aim (pr_cmds.c:1416-1502). Autoaim needs v_forward, traces and the
      # entity list, so the search itself lives in the server.
      def pf_aim(vm)
        dir = @host.aim(vm.param_edict(0), vm.param_float(1))
        vm.return_vector(dir || vm.gv(global_ofs(vm, "v_forward")))
      end

      # PF_cvar (pr_cmds.c:945-957)
      def pf_cvar(vm)
        vm.return_float((@host.cvar(vm.param_string(0)) || 0.0).to_f)
      end

      # PF_localcmd (pr_cmds.c:932-943)
      def pf_localcmd(vm)
        @host.localcmd(vm.param_string(0))
      end

      # PF_nextent (pr_cmds.c:1393-1414)
      def pf_nextent(vm)
        edicts = vm.edicts
        index = vm.param_edict(0).num
        loop do
          index += 1
          if index >= edicts.num_edicts
            vm.return_edict(edicts.world)
            return
          end

          ed = edicts[index]
          next if ed.free?

          vm.return_edict(ed)
          return
        end
      end

      # PF_particle (pr_cmds.c:543-562). SV_StartParticle takes int colour and
      # count, so the floats truncate here too.
      def pf_particle(vm)
        @host.spawn_particle(vm.param_vector(0), vm.param_vector(1),
                             vm.param_float(2).to_i, vm.param_float(3).to_i)
      end

      # PF_changeyaw (pr_cmds.c:1536-1565). Turns `self` toward its ideal_yaw
      # by at most yaw_speed. SV_StepDirection calls this directly in the C too
      # (sv_move.c forward-declares PF_changeyaw), so the module function is
      # the single implementation both paths share.
      def pf_changeyaw(vm)
        Builtins.change_yaw(vm)
      end

      def self.change_yaw(vm)
        ed = vm.self_edict
        return if ed.nil?

        angles = ed.angles
        current = anglemod(angles[1])
        ideal = ed.ideal_yaw.to_f
        speed = ed.yaw_speed.to_f
        return if current == ideal

        move = ideal - current
        if ideal > current
          move -= 360 if move >= 180
        elsif move < -180
          move += 360
        end

        if move.positive?
          move = speed if move > speed
        elsif move < -speed
          move = -speed
        end

        angles[1] = anglemod(current + move)
        ed.angles = angles
      end

      # PF_vectoangles (pr_cmds.c:487-521). Unlike makevectors this uses the
      # POSITIVE pitch convention, and truncates both angles to whole degrees.
      def pf_vectoangles(vm)
        x, y, z = vm.param_vector(0)
        if y.zero? && x.zero?
          yaw = 0
          pitch = z.positive? ? 90 : 270
        else
          yaw = (::Math.atan2(y, x) * 180 / ::Math::PI).to_i
          yaw += 360 if yaw.negative?

          forward = ::Math.sqrt((x * x) + (y * y))
          pitch = (::Math.atan2(z, forward) * 180 / ::Math::PI).to_i
          pitch += 360 if pitch.negative?
        end

        vm.return_vector([pitch.to_f, yaw.to_f, 0.0])
      end

      # ==================================================================
      # #52 .. #59 -- message writing (pr_cmds.c:1539-1706)
      # ==================================================================

      def pf_write_byte(vm)
        write_message(vm, :byte, vm.param_float(1))
      end

      def pf_write_char(vm)
        write_message(vm, :char, vm.param_float(1))
      end

      def pf_write_short(vm)
        write_message(vm, :short, vm.param_float(1))
      end

      def pf_write_long(vm)
        write_message(vm, :long, vm.param_float(1))
      end

      def pf_write_coord(vm)
        write_message(vm, :coord, vm.param_float(1))
      end

      def pf_write_angle(vm)
        write_message(vm, :angle, vm.param_float(1))
      end

      def pf_write_string(vm)
        write_message(vm, :string, vm.param_string(1))
      end

      # MSG_WriteShort(G_EDICTNUM) -- entities go over the wire as their number.
      def pf_write_entity(vm)
        write_message(vm, :entity, vm.param_edict(1).num)
      end

      # ==================================================================
      # #67 .. #78
      # ==================================================================

      # SV_MoveToGoal (sv_move.c:387-412). QuakeC declares it void; the body
      # (ground check, SV_CloseEnough, SV_NewChaseDir) is MonsterMove's.
      def pf_movetogoal(vm)
        @host.move_to_goal(vm.self_edict, vm.param_float(0))
      end

      # PF_precache_file (pr_cmds.c:1121-1126). qcc used this to pull files into
      # the pak; the engine only echoes its argument back. We still tell the
      # server, which tracks the list for completeness.
      def pf_precache_file(vm)
        handle = vm.param_int(0)
        vm.return_string(handle)
        @host.precache_file(vm.string(handle))
      end

      # PF_makestatic (pr_cmds.c:1708-1814). The edict is thrown away once the
      # static entity has been handed to the client.
      def pf_makestatic(vm)
        ed = vm.param_edict(0)
        @host.make_static(ed)
        free_edict(vm, ed)
      end

      # PF_changelevel (pr_cmds.c:1846-1870), NQ path.
      def pf_changelevel(vm)
        @host.changelevel(vm.param_string(0))
      end

      # PF_cvar_set (pr_cmds.c:959-973)
      def pf_cvar_set(vm)
        @host.cvar_set(vm.param_string(0), vm.param_string(1))
      end

      # PF_centerprint (pr_cmds.c:383-415)
      def pf_centerprint(vm)
        ed = vm.param_edict(0)
        message = var_string(vm, 1)
        entnum = ed.num
        if entnum < 1 || entnum > max_clients
          @host.dprint("tried to sprint to a non-client\n")
          return
        end

        @host.centerprint(ed, message)
      end

      # PF_ambientsound (pr_cmds.c:600-646). Must already be precached; a miss
      # is a warning, not an error. Volume and attenuation stay in QuakeC's
      # units (0..1 and 0..4) -- the wire scaling belongs to the server.
      def pf_ambientsound(vm)
        origin = vm.param_vector(0)
        sample = vm.param_string(1)
        volume = vm.param_float(2)
        attenuation = vm.param_float(3)

        if @host.sound_index(sample).nil?
          @host.dprint("no precache: #{sample}\n")
          return
        end

        @host.ambient_sound(origin, sample, volume, attenuation)
      end

      # PF_setspawnparms (pr_cmds.c:1818-1844)
      def pf_setspawnparms(vm)
        ed = vm.param_edict(0)
        entnum = ed.num
        if entnum < 1 || entnum > max_clients
          raise ExecutionError, "PF_setspawnparms: Entity is not a client"
        end

        @host.set_spawn_parms(ed)
      end

      private

      # PF_VarString (pr_cmds.c:54-71): concatenate every argument from `first`
      # up to pr_argc. The original truncates at 512 bytes; we keep the whole
      # string because nothing downstream is a fixed C buffer.
      def var_string(vm, first)
        out = +""
        i = first
        argc = vm.argc
        while i < argc
          out << vm.param_string(i).to_s
          i += 1
        end
        out
      end

      # SetMinMaxSize (pr_cmds.c:159-232). Rotation is disabled in the original
      # too ("FIXME: implement rotation properly again").
      def set_min_max_size(vm, ed, mins, maxs)
        3.times do |i|
          raise ExecutionError, "backwards mins/maxs" if mins[i] > maxs[i]
        end

        fields = vm.edicts.fields
        ed.set_vector(fields.mins, mins)
        ed.set_vector(fields.maxs, maxs)
        ed.set_vector(fields.size, maxs[0] - mins[0], maxs[1] - mins[1], maxs[2] - mins[2])
      end

      # PR_CheckEmptyString (pr_cmds.c:1114-1119) plus the ss_loading guard the
      # precache builtins share. The argument handle is returned untouched.
      def precache(vm, func)
        unless @host.loading?
          raise ExecutionError, "#{func}: Precache can only be done in spawn functions"
        end

        handle = vm.param_int(0)
        name = vm.string(handle)
        vm.return_string(handle)
        raise ExecutionError, "#{func}: Bad string" if name.empty? || name[0] <= " "

        yield name
      end

      # WriteDest (pr_cmds.c:1547-1600) folded into the send. The server owns
      # the actual message buffers (this port turns them into local effects).
      def write_message(vm, kind, value)
        dest = vm.param_float(0).to_i
        msg_entity = nil
        case dest
        when MSG_BROADCAST, MSG_ALL, MSG_INIT
          # sv.datagram / sv.reliable_datagram / sv.signon
        when MSG_ONE
          msg_entity = message_entity(vm)
          entnum = msg_entity&.num || 0
          raise ExecutionError, "WriteDest: not a client" if entnum < 1 || entnum > max_clients
        else
          raise ExecutionError, "WriteDest: bad destination"
        end

        @host.write_message(dest, kind, value, msg_entity)
      end

      def message_entity(vm)
        ofs = global_ofs(vm, "msg_entity")
        return nil unless ofs

        vm.edicts[vm.gi(ofs).to_i]
      end

      # trace_allsolid .. trace_ent (pr_cmds.c:763-772). All nine are written
      # every time; a trace that hit nothing reports the world entity.
      def set_trace_globals(vm, trace, endpos)
        allsolid = trace ? trace.allsolid : false
        startsolid = trace ? trace.startsolid : false
        fraction = trace ? trace.fraction : 1.0
        inwater = trace ? trace.inwater : false
        inopen = trace ? trace.inopen : false
        ent = (trace && trace.ent) || vm.edicts.world

        vm.set_gf(global_ofs(vm, "trace_allsolid"), allsolid ? 1.0 : 0.0)
        vm.set_gf(global_ofs(vm, "trace_startsolid"), startsolid ? 1.0 : 0.0)
        vm.set_gf(global_ofs(vm, "trace_fraction"), fraction.to_f)
        vm.set_gf(global_ofs(vm, "trace_inwater"), inwater ? 1.0 : 0.0)
        vm.set_gf(global_ofs(vm, "trace_inopen"), inopen ? 1.0 : 0.0)
        vm.set_gv(global_ofs(vm, "trace_endpos"), (trace && trace.endpos) || endpos)
        vm.set_gv(global_ofs(vm, "trace_plane_normal"),
                  (trace && trace.plane_normal) || [0.0, 0.0, 0.0])
        vm.set_gf(global_ofs(vm, "trace_plane_dist"), (trace ? trace.plane_dist : 0.0).to_f)
        vm.set_gi(global_ofs(vm, "trace_ent"), ent.num)
      end

      # ED_Free unlinks first (pr_edict.c:154-176); Edicts#free deliberately
      # leaves the world links to us.
      def free_edict(vm, ed)
        @host.world&.unlink_edict(ed)
        vm.edicts.free(ed)
      end

      def link(ed)
        @host.world&.link_edict(ed)
      end

      # SV_ModelIndex either answers nil or raises for a model that was never
      # precached, depending on the host; both mean "no precache" here.
      def model_index(name)
        @host.model_index(name)
      rescue Error
        nil
      end

      # svs.maxclients. Single player is 1, which is also the safe default when
      # the host has not brought clients up yet.
      def max_clients
        @host.max_clients || 1
      end

      def global_ofs(vm, name)
        program = vm.program
        if @global_ofs_program != program
          @global_ofs_program = program
          @global_ofs = {}
        end
        @global_ofs.fetch(name) { @global_ofs[name] = program.global_offset(name) }
      end
    end
  end
end
