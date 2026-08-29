# frozen_string_literal: true

require_relative "../math/vec3"
require_relative "../entity"
require_relative "../bsp/vis"
require_relative "../progs/program"
require_relative "../progs/edicts"
require_relative "../progs/vm"
require_relative "../progs/builtins"
require_relative "services"
require_relative "world"
require_relative "physics"
require_relative "monster_move"

module Quake
  module Server
    NUM_SPAWN_PARMS = 16
    MAX_LIGHTSTYLES = 64
    # Original NetQuake writes model and sound indices as protocol bytes.
    MAX_MODELS = 256
    MAX_SOUNDS = 256

    # server.h:170-173
    SPAWNFLAG_NOT_EASY = 256
    SPAWNFLAG_NOT_MEDIUM = 512
    SPAWNFLAG_NOT_HARD = 1024
    SPAWNFLAG_NOT_DEATHMATCH = 2048

    # One connected player. In a single-player game there is exactly one, on
    # edict 1. spawn_parms are the parm1..parm16 globals carried across levels.
    Client = Struct.new(:edict, :active, :spawned, :spawn_parms, :name, :colors, :old_frags) do
      def initialize(*)
        super
        self.spawn_parms ||= Array.new(NUM_SPAWN_PARMS, 0.0)
        self.colors ||= 0
        self.old_frags ||= 0
      end
    end

    # Drives the real progs.dat: owns the edicts, the VM, the world and the
    # physics loop, and implements every engine service the builtins need.
    # This is sv_main.c plus the host half of pr_cmds.c.
    class Server
      # Cvars QuakeC reads through the cvar() builtin, with id's defaults.
      DEFAULT_CVARS = {
        "deathmatch" => 0.0, "coop" => 0.0, "teamplay" => 0.0, "skill" => 1.0,
        "samelevel" => 0.0, "noexit" => 0.0, "registered" => 0.0,
        "temp1" => 0.0, "timelimit" => 0.0, "fraglimit" => 0.0,
        "sv_gravity" => 800.0, "sv_maxvelocity" => 2000.0, "sv_friction" => 4.0,
        "sv_stopspeed" => 100.0, "sv_maxspeed" => 320.0, "sv_accelerate" => 10.0,
        "sv_nostep" => 0.0, "sv_aim" => 0.93, "edgefriction" => 2.0,
        "saved1" => 0.0, "saved2" => 0.0, "saved3" => 0.0, "saved4" => 0.0,
        "savedgamecfg" => 0.0
      }.freeze

      attr_reader :program, :edicts, :vm, :builtins, :world, :physics,
                  :monster_move, :level, :map_name, :services, :cvars,
                  :clients, :model_precache, :sound_precache, :lightstyles,
                  :max_clients, :inhibited
      attr_accessor :frametime, :state, :serverflags, :changelevel_issued

      def initialize(program:, services: Services.new, max_edicts: Progs::Edicts::MAX_EDICTS,
                     max_clients: 1)
        @program = program
        @services = services
        @max_clients = max_clients
        @edicts = Progs::Edicts.new(program, max_edicts: max_edicts)
        @builtins = Progs::Builtins.new(self)
        @vm = Progs::Vm.new(program, edicts: @edicts, builtins: @builtins)
        @cvars = DEFAULT_CVARS.dup
        @clients = Array.new(max_clients) { |i| Client.new(@edicts[i + 1], false, false) }
        @serverflags = 0
        @changelevel_issued = false
        @time = 0.0
        @frametime = 0.0
        @state = :dead
        reset_precaches
      end

      def time
        @time
      end

      def time=(value)
        @time = value
        @edicts.time = value
        @world&.time = value
      end

      def active?
        @state == :active
      end

      def loading?
        @state == :loading
      end

      def cvar(name)
        @cvars.fetch(name.to_s, 0.0)
      end

      def cvar_set(name, value)
        @cvars[name.to_s] = value.to_f
      end

      # --- SV_SpawnServer (sv_main.c:1237-1387) ---------------------------
      #
      # `level` is a parsed Quake::Bsp::Level; `map_name` is the bare name
      # ("e1m1"), matching sv.name.
      def spawn_server(map_name, level)
        @changelevel_issued = false
        @map_name = map_name
        @level = level
        @inhibited = 0
        # sv_main.c:1261-1269: coop wins over deathmatch, and skill is rounded
        # and clamped into 0..3 before the entity lump is filtered against it.
        cvar_set("deathmatch", 0) if cvar("coop").positive?
        @current_skill = (cvar("skill") + 0.5).to_i.clamp(0, 3)
        cvar_set("skill", @current_skill)

        @edicts.clear_all
        # A fresh VM per level: globals go back to the progs image and the
        # runtime string table is emptied, matching PR_LoadProgs per map.
        @vm = Progs::Vm.new(@program, edicts: @edicts, builtins: @builtins)
        @state = :loading
        @vm.server_active = false
        self.time = 1.0
        @edicts.num_edicts = @max_clients + 1
        @clients.each_with_index do |client, i|
          client.edict = @edicts[i + 1]
          client.edict.clear
          client.spawned = false
        end

        # sv.model_precache[1] is always the world; submodels follow as "*1"..
        reset_precaches
        @model_precache[1] = "maps/#{map_name}.bsp"
        (1...level.models.length).each { |i| @model_precache[1 + i] = "*#{i}" }
        # sv.models[], parallel to the precache table, for SV_HullForEntity.
        @brush_models = [nil] + level.models

        @world = World.new(level: level, edicts: @edicts, program: @program, vm: @vm,
                           models: @brush_models)
        @world.clear
        @world.time = @time
        @physics = Physics.new(self)
        @monster_move = MonsterMove.new(self)

        setup_world_edict
        setup_spawn_globals

        load_entities(level.entities)

        @state = :active
        @vm.server_active = true
        # Two frames at a fixed 0.1 to let entities settle (droptofloor, the
        # walkmonster_start chain) before anybody sees the level.
        2.times { run_frame(0.1) }
        self
      end

      # --- One server frame (Host_ServerFrame + SV_Physics) ----------------
      def run_frame(frametime)
        @frametime = frametime
        @vm.set_global("frametime", frametime)
        @physics.run_frame
        self
      end

      # --- Clients ---------------------------------------------------------

      # SV_ConnectClient's slot and spawn-parm setup. The QuakeC entrance
      # scripts run later from Host_Spawn_f, after the client has prespawned.
      def connect_client(index = 0, name: "unconnected", new_game: true)
        client = @clients[index]
        raise Progs::Error, "no client slot #{index}" unless client

        client.name = name
        client.active = true
        client.spawned = false
        if new_game
          @vm.call("SetNewParms")
          NUM_SPAWN_PARMS.times { |i| client.spawn_parms[i] = @vm.global("parm#{i + 1}") }
        end
        client
      end

      # Host_Name_f: names are truncated to 15 chars and copied to the
      # client edict immediately when it exists.
      def set_client_name(index, name)
        client = @clients[index]
        raise Progs::Error, "no client slot #{index}" unless client

        client.name = name.to_s[0, 15]
        client.edict.netname = @vm.intern(client.name) if client.edict
        client
      end

      # Host_Color_f: top/bottom colors are 0..13 after Quake's low-nibble
      # mask, and the bottom color also drives the player team.
      def set_client_colors(index, top, bottom = nil)
        client = @clients[index]
        raise Progs::Error, "no client slot #{index}" unless client

        top = quake_player_color_component(top)
        bottom = quake_player_color_component(bottom.nil? ? top : bottom)
        client.colors = (top * 16) + bottom
        client.edict.team = (bottom + 1).to_f if client.edict
        client
      end

      # Host_Spawn_f's server-side setup and entrance scripts.
      def spawn_client(index = 0)
        client = @clients[index]
        raise Progs::Error, "no client slot #{index}" unless client
        raise Progs::Error, "client #{index} is already spawned" if client.spawned

        ent = client.edict
        ent.clear
        ent.colormap = (index + 1).to_f
        ent.team = ((client.colors.to_i & 15) + 1).to_f
        ent.netname = @vm.intern(client.name.to_s)
        load_spawn_parms(client)

        @vm.set_global("time", @time)
        @vm.call("ClientConnect", self_edict: ent)
        @vm.call("PutClientInServer", self_edict: ent)
        client
      end

      # Host_Begin_f: normal datagrams start only after the signon handshake.
      def begin_client(index = 0)
        client = @clients[index]
        raise Progs::Error, "no client slot #{index}" unless client

        client.spawned = true
        client
      end

      def disconnect_client(index = 0)
        client = @clients[index]
        return unless client&.active

        @vm.call("ClientDisconnect", self_edict: client.edict)
        client.active = false
        client.spawned = false
      end

      def client_for(edict)
        return nil unless edict

        @clients[edict.num - 1] if edict.num >= 1 && edict.num <= @max_clients
      end

      def client_edicts
        @clients.map(&:edict)
      end

      # svs.clients[playernum - 1].active, with playernum 1-based as in the C.
      def client_active?(playernum)
        client = @clients[playernum - 1]
        !client.nil? && client.active
      end

      def num_clients
        @max_clients
      end

      # SV_SaveSpawnparms (sv_main.c:1210-1226) -- run before a level change.
      # The runes QuakeC ORed into the serverflags global during the level are
      # carried out here; without this every sigil is lost on changelevel.
      def save_spawn_parms
        @serverflags = @vm.global("serverflags").to_i
        @clients.each do |client|
          next unless client.active

          @vm.call("SetChangeParms", self_edict: client.edict)
          NUM_SPAWN_PARMS.times { |i| client.spawn_parms[i] = @vm.global("parm#{i + 1}") }
        end
      end

      def load_spawn_parms(client)
        NUM_SPAWN_PARMS.times { |i| @vm.set_global("parm#{i + 1}", client.spawn_parms[i]) }
      end

      def quake_player_color_component(value)
        color = value.to_i & 15
        color > 13 ? 13 : color
      end

      # ==== Builtin host protocol =========================================

      def gravity = cvar("sv_gravity")
      def max_velocity = cvar("sv_maxvelocity")

      def precache_model(name)
        precache_into(@model_precache, name, MAX_MODELS, "model")
      end

      def precache_sound(name)
        precache_into(@sound_precache, name, MAX_SOUNDS, "sound")
      end

      def precache_file(name)
        name
      end

      def model_index(name)
        return 0 if name.nil? || name.empty?

        index = @model_precache.index(name)
        raise Progs::Error, "SV_ModelIndex: model #{name} not precached" unless index

        index
      end

      def sound_index(name)
        @sound_precache.index(name)
      end

      # Brush submodels get their bounds from the BSP. Alias models all get a
      # fixed +/-16 box (Mod_LoadAliasModel, model.c:1645-1646) -- monsters
      # call setsize right after setmodel anyway. Anything else (sprites) is
      # left to the services adapter.
      ALIAS_MODEL_MINS = [-16.0, -16.0, -16.0].freeze
      ALIAS_MODEL_MAXS = [16.0, 16.0, 16.0].freeze

      def model_bounds(name)
        if name.start_with?("*") && @level
          model = @level.models[name[1..].to_i]
          return [vec_of(model.mins), vec_of(model.maxs)] if model
        elsif name.end_with?(".bsp") && @level && name == "maps/#{@map_name}.bsp"
          model = @level.models[0]
          return [vec_of(model.mins), vec_of(model.maxs)] if model
        elsif name.end_with?(".mdl")
          return [ALIAS_MODEL_MINS, ALIAS_MODEL_MAXS]
        end
        @services.model_bounds(name)
      end

      def start_sound(edict, channel, sample, volume, attenuation)
        @services.start_sound(edict, channel, sample, volume, attenuation)
      end

      def ambient_sound(origin, sample, volume, attenuation)
        @services.ambient_sound(origin, sample, volume, attenuation)
      end

      def spawn_particle(origin, dir, color, count)
        @services.particle(origin, dir, color, count)
      end

      def lightstyle(index, value)
        # PF_lightstyle does not bounds check; we do, since an out of range
        # style would silently corrupt unrelated state.
        return if index.negative? || index >= MAX_LIGHTSTYLES

        @lightstyles[index] = value
        @services.lightstyle(index, value) if active?
      end

      def bprint(text) = @services.print(:broadcast, text, nil)
      def sprint(client_edict, text) = @services.print(:client, text, client_edict)
      def centerprint(client_edict, text) = @services.print(:center, text, client_edict)
      def dprint(text) = @services.print(:developer, text, nil)

      def stuffcmd(client_edict, text) = @services.stuffcmd(client_edict, text)
      def localcmd(text) = @services.localcmd(text)

      # PF_changelevel (pr_cmds.c:1853-1874): latched so a trigger that fires
      # twice in one frame cannot restart the level change.
      def changelevel(map_name)
        return if @changelevel_issued

        @changelevel_issued = true
        @services.changelevel(map_name)
      end

      def make_static(edict)
        @services.make_static(
          model: @vm.string(edict.model), frame: edict.frame, colormap: edict.colormap,
          skin: edict.skin, origin: edict.origin, angles: edict.angles
        )
        @world.unlink_edict(edict)
        @edicts.free(edict)
      end

      def set_spawn_parms(client_edict)
        client = client_for(client_edict)
        raise Progs::ExecutionError, "setspawnparms: Entity is not a client" unless client

        load_spawn_parms(client)
      end

      def write_message(dest, kind, value, msg_entity)
        @services.write_message(dest, kind, value, msg_entity)
      end

      def error(text)
        raise Progs::ExecutionError, "SERVER ERROR: #{text}"
      end

      def obj_error(edict, text)
        @edicts.free(edict) if edict
        raise Progs::ExecutionError, "SERVER ERROR: #{text}"
      end

      def entity_print(edict)
        lines = ["EDICT #{edict.num}:"]
        @program.fielddefs.each do |d|
          next if d.name.empty?

          value = edict.get(d.ofs)
          next if value.nil? || value == 0 || value == 0.0

          lines << format("%-15s %s", d.name, format_field(d, edict))
        end
        lines.join("\n")
      end

      # PF_checkclient (pr_cmds.c:774-875): a PVS test amortised to 10 Hz.
      def check_client
        if @time - @last_check_time >= 0.1
          @last_check = next_check_client(@last_check)
          @last_check_time = @time
        end

        ent = @edicts[@last_check]
        return @edicts.world if ent.nil? || ent.free? || ent.health <= 0
        return @edicts.world unless @check_leaf && @level

        self_ent = @vm.self_edict
        return @edicts.world unless self_ent

        view = add3(self_ent.origin, self_ent.view_ofs)
        leaf = leaf_at(view)
        return @edicts.world if leaf.zero?

        pvs = Bsp::Vis.decompress_pvs(@level.visibility, @level.leafs[@check_leaf].vis_offset,
                                      @level.leafs.length - 1)
        pvs.include?(leaf) ? ent : @edicts.world
      end

      # PF_aim (pr_cmds.c:1441-1526)
      def aim(edict, _speed)
        forward = @vm.gv(@program.global_offset("v_forward"))
        start = edict.origin.dup
        start[2] += 20.0
        best_dist = cvar("sv_aim")
        best = nil

        trace = @world.move(start, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0],
                            add3(start, scale3(forward, 2048.0)), :normal, edict)
        hit = trace.ent
        if hit && hit.takedamage == 2.0 &&
           (cvar("teamplay").zero? || edict.team <= 0 || edict.team != hit.team)
          return forward
        end

        @edicts.each_active do |check|
          next if check.num.zero? || check.equal?(edict)
          next unless check.takedamage == 2.0
          next if !cvar("teamplay").zero? && edict.team > 0 && edict.team == check.team

          point = bbox_center(check)
          dir = normalize3(sub3(point, start))
          dist = dot3(dir, forward)
          next if dist < best_dist

          probe = @world.move(start, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], point, :normal, edict)
          next unless probe.ent.equal?(check)

          best_dist = dist
          best = check
        end

        return forward unless best

        dir = sub3(best.origin, edict.origin)
        dist = dot3(dir, forward)
        result = scale3(forward, dist)
        result[2] = dir[2]
        normalize3(result)
      end

      def walk_move(edict, yaw, dist)
        @monster_move.walk_move(edict, yaw, dist)
      end

      def drop_to_floor(edict)
        @monster_move.drop_to_floor(edict)
      end

      def check_bottom(edict)
        @monster_move.check_bottom(edict)
      end

      def move_to_goal(edict, dist)
        @monster_move.move_to_goal(edict, dist)
      end

      def point_contents(point)
        @world.point_contents(point)
      end

      private

      def reset_precaches
        @model_precache = [""]
        @sound_precache = [""]
        @lightstyles = Array.new(MAX_LIGHTSTYLES, "")
        @last_check = 1
        @last_check_time = -0.1
        @check_leaf = nil
      end

      def precache_into(table, name, limit, kind)
        raise Progs::ExecutionError, "Precache can only be done in spawn functions" unless loading?
        raise Progs::ExecutionError, "Bad string" if name.nil? || name.empty? || name[0] <= " "

        index = table.index(name)
        return index if index

        raise Progs::ExecutionError, "#{kind} precache overflow" if table.length >= limit

        table << name
        @services.load_model(name) if kind == "model"
        table.length - 1
      end

      # sv_main.c:1346-1352
      def setup_world_edict
        world = @edicts.world
        world.wipe
        world.free = false
        world.model = @vm.intern("maps/#{@map_name}.bsp")
        world.modelindex = 1.0
        world.solid = SOLID_BSP.to_f
        world.movetype = MOVETYPE_PUSH.to_f
      end

      # sv_main.c:1354-1362
      def setup_spawn_globals
        if cvar("coop").positive?
          @vm.set_global("coop", cvar("coop"))
        else
          @vm.set_global("deathmatch", cvar("deathmatch"))
        end
        @vm.set_global("mapname", @vm.intern(@map_name))
        @vm.set_global("serverflags", @serverflags.to_f)
        @vm.set_global("time", @time)
      end

      # ED_LoadFromFile (pr_edict.c:964-1040)
      def load_entities(entity_string)
        tokens = EntityParser.tokenize(entity_string.to_s)
        index = 0
        first = true
        skill = @current_skill
        deathmatch = cvar("deathmatch").positive?

        while index < tokens.length
          token = tokens[index]
          raise Progs::Error, "ED_LoadFromFile: found #{token} when expecting {" unless token == "{"

          index += 1
          ent = first ? @edicts.world : @edicts.alloc(@max_clients + 1)
          ent.free = false
          first = false
          index = parse_edict(tokens, index, ent)

          next if inhibit_entity?(ent, skill, deathmatch)

          classname = @vm.string(ent.classname)
          if classname.empty?
            @services.print(:developer, "No classname for edict #{ent.num}\n", nil)
            free_entity(ent)
            next
          end

          spawn = @program.function_index(classname)
          unless spawn
            @services.print(:developer, "No spawn function for #{classname}\n", nil)
            free_entity(ent)
            next
          end

          @vm.set_global("time", @time)
          @vm.call(spawn, self_edict: ent)
        end
      end

      def inhibit_entity?(ent, skill, deathmatch)
        spawnflags = ent.spawnflags.to_i
        inhibit = if deathmatch
                    (spawnflags & SPAWNFLAG_NOT_DEATHMATCH) != 0
                  else
                    (skill.zero? && (spawnflags & SPAWNFLAG_NOT_EASY) != 0) ||
                      (skill == 1 && (spawnflags & SPAWNFLAG_NOT_MEDIUM) != 0) ||
                      (skill >= 2 && (spawnflags & SPAWNFLAG_NOT_HARD) != 0)
                  end
        return false unless inhibit

        free_entity(ent)
        @inhibited += 1
        true
      end

      def free_entity(ent)
        @world&.unlink_edict(ent)
        @edicts.free(ent)
      end

      # ED_ParseEdict (pr_edict.c:855-935)
      def parse_edict(tokens, index, ent)
        ent.wipe unless ent.num.zero?
        init = false

        while index < tokens.length
          token = tokens[index]
          index += 1
          break if token == "}"

          key = token == "light" ? "light_lev" : token
          key = "angles" if token == "angle"
          key = key.rstrip

          raise Progs::Error, "ED_ParseEntity: EOF without closing brace" if index >= tokens.length

          value = tokens[index]
          raise Progs::Error, "ED_ParseEntity: closing brace without data" if value == "}"

          index += 1
          init = true
          next if key.start_with?("_")

          value = "0 #{value} 0" if token == "angle"
          field = @program.field(key)
          unless field
            @services.print(:developer, "'#{key}' is not a field\n", nil)
            next
          end

          parse_epair(ent, field, EntityParser.decode_string(value))
        end

        ent.free = true unless init
        index
      end

      # ED_ParseEpair (pr_edict.c:768-828)
      def parse_epair(ent, field, value)
        case field.type
        when Progs::EV_STRING then ent.set(field.ofs, @vm.intern(value))
        when Progs::EV_FLOAT then ent.set(field.ofs, value.to_f)
        when Progs::EV_VECTOR
          # C walks one ' ' at a time (ED_ParseEpair), so a doubled space
          # yields an empty token -- atof("") == 0 -- rather than collapsing.
          parts = value.split(" ", -1)
          3.times { |i| ent.set(field.ofs + i, parts[i].to_f) }
        when Progs::EV_ENTITY then ent.set(field.ofs, value.to_i)
        when Progs::EV_FIELD
          # C stores G_INT(def->ofs) -- the value of the .field global, which
          # is the field's word offset -- not the fielddef's own offset.
          target = @program.global_def(value)
          ent.set(field.ofs, target ? @vm.gi(target.ofs) : 0)
        when Progs::EV_FUNCTION
          index = @program.function_index(value)
          ent.set(field.ofs, index || 0)
        end
      end

      def next_check_client(check)
        return 1 if @max_clients.zero?

        start = check.clamp(1, @max_clients)
        i = start
        loop do
          i += 1
          i = 1 if i > @max_clients
          ent = @edicts[i]
          if ent && !ent.free? && ent.health.to_f.positive? && (ent.flags.to_i & FL_NOTARGET).zero?
            @check_leaf = leaf_at(add3(ent.origin, ent.view_ofs))
            return i
          end
          break if i == start
        end
        @check_leaf = leaf_at(add3(@edicts[start].origin, @edicts[start].view_ofs))
        start
      end

      def leaf_at(point)
        return 0 unless @level

        Bsp::Vis.point_in_leaf(@level, Math::Vec3.new(x: point[0], y: point[1], z: point[2]))
      end

      def format_field(definition, edict)
        case definition.type
        when Progs::EV_STRING then @vm.string(edict.get(definition.ofs)).inspect
        when Progs::EV_VECTOR then edict.get_vector(definition.ofs).inspect
        when Progs::EV_FUNCTION
          index = edict.get(definition.ofs).to_i
          @program.functions[index]&.name.to_s
        else edict.get(definition.ofs).to_s
        end
      end

      def vec_of(v)
        v.respond_to?(:x) ? [v.x.to_f, v.y.to_f, v.z.to_f] : [v[0].to_f, v[1].to_f, v[2].to_f]
      end

      def add3(a, b) = [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
      def sub3(a, b) = [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
      def scale3(a, s) = [a[0] * s, a[1] * s, a[2] * s]
      def dot3(a, b) = (a[0] * b[0]) + (a[1] * b[1]) + (a[2] * b[2])

      def normalize3(v)
        len = ::Math.sqrt(dot3(v, v))
        return [0.0, 0.0, 0.0] if len.zero?

        [v[0] / len, v[1] / len, v[2] / len]
      end

      def bbox_center(ent)
        origin = ent.origin
        mins = ent.mins
        maxs = ent.maxs
        [origin[0] + ((mins[0] + maxs[0]) * 0.5),
         origin[1] + ((mins[1] + maxs[1]) * 0.5),
         origin[2] + ((mins[2] + maxs[2]) * 0.5)]
      end
    end
  end
end
