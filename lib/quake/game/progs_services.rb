# frozen_string_literal: true

require_relative "../server/services"
require_relative "../progs/edicts"

module Quake
  module Game
    # Wires the QuakeC server's engine requests to this engine's mixer,
    # particle system, model cache and console. This is the local stand-in for
    # the network buffers sv_main.c would write to.
    class ProgsServices < Server::Services
      # Message ids written by QuakeC through WriteByte (protocol.h). QuakeC
      # builds messages one field at a time, so variable-sized messages are
      # accumulated until enough fields have arrived.
      SVC_NOP = 1
      SVC_DISCONNECT = 2
      SVC_UPDATESTAT = 3
      SVC_VERSION = 4
      SVC_SETVIEW = 5
      SVC_SOUND = 6
      SVC_TIME = 7
      SVC_PRINT = 8
      SVC_STUFFTEXT = 9
      SVC_SETANGLE = 10
      SVC_SERVERINFO = 11
      SVC_LIGHTSTYLE = 12
      SVC_UPDATENAME = 13
      SVC_UPDATEFRAGS = 14
      SVC_CLIENTDATA = 15
      SVC_STOPSOUND = 16
      SVC_UPDATECOLORS = 17
      SVC_PARTICLE = 18
      SVC_DAMAGE = 19
      SVC_SPAWNSTATIC = 20
      SVC_SPAWNBASELINE = 22
      SVC_TEMP_ENTITY = 23
      SVC_SETPAUSE = 24
      SVC_SIGNONNUM = 25
      SVC_CENTERPRINT = 26
      SVC_KILLEDMONSTER = 27
      SVC_FOUNDSECRET = 28
      SVC_SPAWNSTATICSOUND = 29
      SVC_INTERMISSION = 30
      SVC_FINALE = 31
      SVC_CDTRACK = 32
      SVC_SELLSCREEN = 33
      SVC_CUTSCENE = 34

      SND_VOLUME = 1
      SND_ATTENUATION = 2
      DEFAULT_SOUND_PACKET_VOLUME = 255
      DEFAULT_SOUND_PACKET_ATTENUATION = 1.0
      PROTOCOL_VERSION = 15
      MAX_MODELS = 256
      MAX_SOUNDS = 256
      DEFAULT_VIEWHEIGHT = 22
      U_MOREBITS = 1 << 0
      U_ORIGIN1 = 1 << 1
      U_ORIGIN2 = 1 << 2
      U_ORIGIN3 = 1 << 3
      U_ANGLE2 = 1 << 4
      U_NOLERP = 1 << 5
      U_FRAME = 1 << 6
      U_SIGNAL = 1 << 7
      U_ANGLE1 = 1 << 8
      U_ANGLE3 = 1 << 9
      U_MODEL = 1 << 10
      U_COLORMAP = 1 << 11
      U_SKIN = 1 << 12
      U_EFFECTS = 1 << 13
      U_LONGENTITY = 1 << 14
      GAME_COOP = 0
      GAME_DEATHMATCH = 1
      SU_VIEWHEIGHT = 1 << 0
      SU_IDEALPITCH = 1 << 1
      SU_PUNCH1 = 1 << 2
      SU_VELOCITY1 = 1 << 5
      SU_ITEMS = 1 << 9
      SU_ONGROUND = 1 << 10
      SU_INWATER = 1 << 11
      SU_WEAPONFRAME = 1 << 12
      SU_ARMOR = 1 << 13
      SU_WEAPON = 1 << 14

      TE_SPIKE = 0
      TE_SUPERSPIKE = 1
      TE_GUNSHOT = 2
      TE_EXPLOSION = 3
      TE_TAREXPLOSION = 4
      TE_LIGHTNING1 = 5
      TE_LIGHTNING2 = 6
      TE_WIZSPIKE = 7
      TE_KNIGHTSPIKE = 8
      TE_LIGHTNING3 = 9
      TE_LAVASPLASH = 10
      TE_TELEPORT = 11
      TE_EXPLOSION2 = 12
      TE_BEAM = 13

      # How many coordinate words each temp entity carries after its type byte.
      TEMP_ENTITY_ARGS = {
        TE_SPIKE => 3, TE_SUPERSPIKE => 3, TE_GUNSHOT => 3, TE_EXPLOSION => 3,
        TE_TAREXPLOSION => 3, TE_WIZSPIKE => 3, TE_KNIGHTSPIKE => 3,
        TE_LAVASPLASH => 3, TE_TELEPORT => 3,
        TE_LIGHTNING1 => 7, TE_LIGHTNING2 => 7, TE_LIGHTNING3 => 7,
        TE_EXPLOSION2 => 5, TE_BEAM => 7
      }.freeze

      MESSAGE_ARGS = {
        SVC_UPDATESTAT => 2,
        SVC_VERSION => 1,
        SVC_SETVIEW => 1,
        SVC_PRINT => 1,
        SVC_TIME => 1,
        SVC_STUFFTEXT => 1,
        SVC_SETANGLE => 3,
        SVC_LIGHTSTYLE => 2,
        SVC_UPDATENAME => 2,
        SVC_UPDATEFRAGS => 2,
        SVC_UPDATECOLORS => 2,
        SVC_STOPSOUND => 1,
        SVC_PARTICLE => 8,
        SVC_DAMAGE => 5,
        SVC_SPAWNSTATIC => 10,
        SVC_SPAWNBASELINE => 11,
        SVC_SETPAUSE => 1,
        SVC_SIGNONNUM => 1,
        SVC_CENTERPRINT => 1,
        SVC_SPAWNSTATICSOUND => 6,
        SVC_FINALE => 1,
        SVC_CDTRACK => 2,
        SVC_CUTSCENE => 1
      }.freeze

      def initialize(engine)
        super()
        @engine = engine
        @pending = nil
      end

      def model_bounds(name)
        return nil unless name.end_with?(".bsp")

        model = @engine.bsp_model_bounds(name)
        model && [model[0], model[1]]
      end

      def load_model(name)
        @engine.preload_progs_model(name)
      end

      def start_sound(edict, channel, sample, volume, attenuation)
        @engine.progs_start_sound(edict&.num.to_i, channel, sample,
                                  origin: edict_sound_origin(edict),
                                  volume: volume.to_i.clamp(0, 255),
                                  attenuation: attenuation.to_f)
      end

      def ambient_sound(origin, sample, volume, attenuation)
        @engine.register_ambient_sound(sample, volume, origin: vec3(origin),
                                                       attenuation: attenuation)
      end

      def particle(origin, dir, color, count)
        @engine.particles&.run_particle_effect(vec3(origin), color: color.to_i,
                                                             count: count.to_i, dir: vec3(dir))
      end

      def print(kind, text, _client_edict)
        case kind
        when :center then @engine.progs_centerprint(text)
        when :developer then nil
        else @engine.sprint(text)
        end
      end

      def stuffcmd(_client_edict, text)
        @engine.progs_stuffcmd(text)
      end

      def localcmd(text)
        @engine.progs_stuffcmd(text)
      end

      def lightstyle(index, value)
        @engine.set_lightstyle(index, value)
      end

      def changelevel(map_name)
        @engine.progs_changelevel(map_name)
      end

      def make_static(snapshot)
        @engine.add_static_entity(snapshot)
      end

      def write_message(_dest, kind, value, _msg_entity)
        if cdtrack_missing_looptrack?(kind, value)
          finish_control_message
          return start_message(value.to_i)
        end

        if @pending.nil?
          return unless kind == :byte

          return start_entity_update(value.to_i) if (value.to_i & U_SIGNAL) != 0

          return start_message(value.to_i)
        end

        return collect_entity_update_morebits(value) if @pending[:svc] == :entity_update && @pending[:morebits].nil?
        return collect_entity_update_entity(value) if @pending[:svc] == :entity_update && @pending[:entity].nil?
        return collect_temp_entity_type(value) if @pending[:svc] == SVC_TEMP_ENTITY && @pending[:type].nil?
        return collect_sound_mask(value) if @pending[:svc] == SVC_SOUND && @pending[:mask].nil?
        return collect_clientdata_bits(value) if @pending[:svc] == SVC_CLIENTDATA && @pending[:bits].nil?
        return collect_serverinfo(value) if @pending[:svc] == SVC_SERVERINFO

        @pending[:args] << value
        finish_pending_message if @pending[:args].length >= @pending[:wanted]
      end

      private

      def start_entity_update(command)
        bits = command & ~U_SIGNAL
        @pending = { svc: :entity_update, bits: bits, morebits: ((bits & U_MOREBITS).zero? ? true : nil),
                     entity: nil, args: [] }
      end

      def collect_entity_update_morebits(value)
        @pending[:bits] |= value.to_i << 8
        @pending[:morebits] = true
      end

      def collect_entity_update_entity(value)
        @pending[:entity] = value.to_i
        @pending[:wanted] = entity_update_arg_count(@pending[:bits])
        finish_pending_message if @pending[:wanted].zero?
      end

      def start_message(service)
        case service
        when SVC_NOP
          nil
        when SVC_DISCONNECT
          @engine.progs_disconnect
        when SVC_SOUND
          @pending = { svc: service, mask: nil, args: [] }
        when SVC_SERVERINFO
          @pending = { svc: service, args: [], phase: :header }
        when SVC_CLIENTDATA
          @pending = { svc: service, bits: nil, args: [] }
        when SVC_TEMP_ENTITY
          @pending = { svc: service, type: nil, args: [] }
        when SVC_INTERMISSION
          @engine.progs_intermission
        when SVC_KILLEDMONSTER
          @engine.progs_increment_stat(:monsters)
        when SVC_FOUNDSECRET
          @engine.progs_increment_stat(:secrets)
        when SVC_SELLSCREEN
          @engine.progs_sell_screen
        when SVC_UPDATESTAT, SVC_VERSION, SVC_SETVIEW, SVC_TIME, SVC_PRINT, SVC_STUFFTEXT, SVC_SETANGLE,
             SVC_LIGHTSTYLE, SVC_UPDATENAME, SVC_UPDATEFRAGS, SVC_STOPSOUND,
             SVC_UPDATECOLORS, SVC_PARTICLE, SVC_DAMAGE, SVC_SPAWNSTATIC,
             SVC_SPAWNBASELINE, SVC_SETPAUSE, SVC_SIGNONNUM, SVC_CENTERPRINT,
             SVC_SPAWNSTATICSOUND, SVC_FINALE, SVC_CUTSCENE
          @pending = { svc: service, args: [], wanted: MESSAGE_ARGS.fetch(service) }
        when SVC_CDTRACK
          @pending = { svc: service, args: [], wanted: MESSAGE_ARGS.fetch(service) }
        end
      end

      def collect_temp_entity_type(value)
        @pending[:type] = value.to_i
        @pending[:wanted] = TEMP_ENTITY_ARGS.fetch(@pending[:type], 0)
        finish_pending_message if @pending[:wanted].zero?
      end

      def collect_sound_mask(value)
        @pending[:mask] = value.to_i
        @pending[:wanted] = 5
        @pending[:wanted] += 1 if (@pending[:mask] & SND_VOLUME) != 0
        @pending[:wanted] += 1 if (@pending[:mask] & SND_ATTENUATION) != 0
      end

      def collect_clientdata_bits(value)
        bits = value.to_i
        @pending[:bits] = bits
        @pending[:wanted] = 8
        @pending[:wanted] += 1 if (bits & SU_VIEWHEIGHT) != 0
        @pending[:wanted] += 1 if (bits & SU_IDEALPITCH) != 0
        3.times do |i|
          @pending[:wanted] += 1 if (bits & (SU_PUNCH1 << i)) != 0
          @pending[:wanted] += 1 if (bits & (SU_VELOCITY1 << i)) != 0
        end
        @pending[:wanted] += 1 if (bits & SU_WEAPONFRAME) != 0
        @pending[:wanted] += 1 if (bits & SU_ARMOR) != 0
        @pending[:wanted] += 1 if (bits & SU_WEAPON) != 0
      end

      def collect_serverinfo(value)
        case @pending[:phase]
        when :header
          @pending[:args] << value
          @pending[:phase] = :models if @pending[:args].length == 4
        when :models
          raise "Server sent too many model precaches" if !value.to_s.empty? && serverinfo_model_count >= MAX_MODELS

          @pending[:args] << value
          @pending[:phase] = :sounds if value.to_s.empty?
        when :sounds
          raise "Server sent too many sound precaches" if !value.to_s.empty? && serverinfo_sound_count >= MAX_SOUNDS

          @pending[:args] << value
          finish_pending_message if value.to_s.empty?
        end
      end

      def serverinfo_model_count
        @pending[:args][4..]&.take_while { |arg| !arg.to_s.empty? }&.length.to_i + 1
      end

      def serverinfo_sound_count
        args = @pending[:args]
        terminator = args[4..]&.index { |arg| arg.to_s.empty? }
        return 1 unless terminator

        args[(5 + terminator)..]&.take_while { |arg| !arg.to_s.empty? }&.length.to_i + 1
      end

      def finish_pending_message
        if @pending[:svc] == :entity_update
          finish_entity_update
        elsif @pending[:svc] == SVC_TEMP_ENTITY
          finish_temp_entity
        else
          finish_control_message
        end
      end

      def finish_control_message
        args = @pending[:args]
        case @pending[:svc]
        when SVC_SOUND
          finish_start_sound(args)
        when SVC_SERVERINFO
          finish_serverinfo(args)
        when SVC_CLIENTDATA
          finish_clientdata(args)
        when SVC_UPDATESTAT
          @engine.progs_update_stat(args[0], args[1])
        when SVC_VERSION
          @engine.progs_protocol_version(args.first.to_i, expected: PROTOCOL_VERSION)
        when SVC_SETVIEW
          @engine.progs_setview(args.first)
        when SVC_TIME
          @engine.progs_server_time(args.first)
        when SVC_PRINT
          @engine.sprint(args.first)
        when SVC_STUFFTEXT
          @engine.progs_stuffcmd(args.first)
        when SVC_SETANGLE
          @engine.progs_setangle(args)
        when SVC_LIGHTSTYLE
          @engine.progs_parse_lightstyle(args[0], args[1])
        when SVC_UPDATENAME
          @engine.progs_update_score_name(args[0], args[1])
        when SVC_UPDATEFRAGS
          @engine.progs_update_score_frags(args[0], args[1])
        when SVC_STOPSOUND
          packed = args.first.to_i
          @engine.progs_stop_sound(packed >> 3, packed & 7)
        when SVC_UPDATECOLORS
          @engine.progs_update_score_colors(args[0], args[1])
        when SVC_PARTICLE
          finish_particle_effect(args)
        when SVC_DAMAGE
          @engine.progs_damage(args[0], args[1], vec3(args[2..]))
        when SVC_SPAWNSTATIC
          @engine.progs_parse_static_entity(baseline_snapshot(args))
        when SVC_SPAWNBASELINE
          @engine.progs_spawn_baseline(args.first, baseline_snapshot(args[1..]))
        when SVC_SETPAUSE
          @engine.progs_setpause(args.first)
        when SVC_SIGNONNUM
          @engine.progs_signon(args.first)
        when SVC_CENTERPRINT
          @engine.progs_centerprint(args.first)
        when SVC_SPAWNSTATICSOUND
          finish_spawn_static_sound(args)
        when SVC_FINALE
          @engine.progs_finale(:finale, args.first)
        when SVC_CUTSCENE
          @engine.progs_finale(:cutscene, args.first)
        end
        @pending = nil
      end

      def finish_temp_entity
        type = @pending[:type]
        args = @pending[:args]
        @pending = nil
        @engine.progs_temp_entity(type, args)
      end

      def finish_entity_update
        entity = @pending[:entity]
        bits = @pending[:bits]
        args = @pending[:args]
        @pending = nil
        finish_signon_on_first_entity_update
        baseline = @engine.progs_baselines[entity] || {}
        update = entity_update_snapshot(entity, bits, args, baseline)
        @engine.progs_entity_update(entity, update)
      end

      def finish_signon_on_first_entity_update
        return unless @engine.respond_to?(:progs_signon)
        return if @engine.method(:progs_signon).arity == 1
        return unless @engine.progs_signon == 3

        @engine.progs_signon(4)
      end

      def entity_update_arg_count(bits)
        count = 0
        [U_MODEL, U_FRAME, U_COLORMAP, U_SKIN, U_EFFECTS,
         U_ORIGIN1, U_ANGLE1, U_ORIGIN2, U_ANGLE2, U_ORIGIN3, U_ANGLE3].each do |bit|
          count += 1 if (bits & bit) != 0
        end
        count
      end

      def entity_update_snapshot(entity, bits, args, baseline)
        offset = 0
        modelindex, offset = entity_update_value(bits, U_MODEL, args, offset, baseline[:modelindex].to_i)
        frame, offset = entity_update_value(bits, U_FRAME, args, offset, baseline[:frame].to_i)
        colormap, offset = entity_update_value(bits, U_COLORMAP, args, offset, baseline[:colormap].to_i)
        skin, offset = entity_update_value(bits, U_SKIN, args, offset, baseline[:skin].to_i)
        effects, offset = entity_update_value(bits, U_EFFECTS, args, offset, baseline[:effects].to_i)
        origin = Array(baseline[:origin] || [0.0, 0.0, 0.0]).map(&:to_f)
        angles = Array(baseline[:angles] || [0.0, 0.0, 0.0]).map(&:to_f)
        origin[0], offset = entity_update_value(bits, U_ORIGIN1, args, offset, origin[0])
        angles[0], offset = entity_update_value(bits, U_ANGLE1, args, offset, angles[0])
        origin[1], offset = entity_update_value(bits, U_ORIGIN2, args, offset, origin[1])
        angles[1], offset = entity_update_value(bits, U_ANGLE2, args, offset, angles[1])
        origin[2], offset = entity_update_value(bits, U_ORIGIN3, args, offset, origin[2])
        angles[2], = entity_update_value(bits, U_ANGLE3, args, offset, angles[2])

        {
          entity: entity.to_i,
          bits: bits,
          model: @engine.progs_model_precache&.[](modelindex.to_i),
          modelindex: modelindex.to_i,
          frame: frame.to_i,
          colormap: colormap.to_i,
          skin: skin.to_i,
          effects: effects.to_i,
          origin: origin,
          angles: angles,
          forcelink: (bits & U_NOLERP) != 0
        }
      end

      def entity_update_value(bits, bit, args, offset, fallback)
        return [fallback, offset] if (bits & bit).zero?

        [args[offset], offset + 1]
      end

      def finish_spawn_static_sound(args)
        sound_num = args[3].to_i
        sample = @engine.progs_sound_precache&.[](sound_num)
        return unless sample && !sample.empty?

        @engine.register_ambient_sound(sample, args[4].to_i,
                                       origin: vec3(args),
                                       attenuation: args[5].to_i)
      end

      def finish_start_sound(args)
        mask = @pending[:mask]
        offset = 0
        volume = DEFAULT_SOUND_PACKET_VOLUME
        if (mask & SND_VOLUME) != 0
          volume = args[offset].to_i
          offset += 1
        end
        attenuation = DEFAULT_SOUND_PACKET_ATTENUATION
        if (mask & SND_ATTENUATION) != 0
          attenuation = args[offset].to_i / 64.0
          offset += 1
        end
        packed = args[offset].to_i
        sound_num = args[offset + 1].to_i
        entity = packed >> 3
        raise "CL_ParseStartSoundPacket: ent = #{entity}" if entity > Progs::Edicts::MAX_EDICTS

        sample = @engine.progs_sound_precache&.[](sound_num)
        return unless sample && !sample.empty?

        @engine.progs_start_sound(entity, packed & 7, sample,
                                  origin: vec3(args[(offset + 2)..]),
                                  volume: volume,
                                  attenuation: attenuation)
      end

      def finish_particle_effect(args)
        msgcount = args[6].to_i
        count = msgcount == 255 ? 1024 : msgcount
        @engine.particles&.run_particle_effect(vec3(args),
                                               dir: vec3(args[3, 3].map { |value| value.to_f / 16.0 }),
                                               count: count,
                                               color: args[7].to_i)
      end

      def finish_clientdata(args)
        bits = @pending[:bits]
        offset = 0
        data = {
          viewheight: DEFAULT_VIEWHEIGHT,
          idealpitch: 0,
          punchangle: [0, 0, 0],
          velocity: [0, 0, 0]
        }
        if (bits & SU_VIEWHEIGHT) != 0
          data[:viewheight] = args[offset].to_i
          offset += 1
        end
        if (bits & SU_IDEALPITCH) != 0
          data[:idealpitch] = args[offset].to_i
          offset += 1
        end
        3.times do |i|
          if (bits & (SU_PUNCH1 << i)) != 0
            data[:punchangle][i] = args[offset].to_i
            offset += 1
          end
          next if (bits & (SU_VELOCITY1 << i)).zero?

          data[:velocity][i] = args[offset].to_i * 16
          offset += 1
        end
        data[:items] = args[offset].to_i
        offset += 1
        data[:onground] = (bits & SU_ONGROUND) != 0
        data[:inwater] = (bits & SU_INWATER) != 0
        data[:weaponframe] = 0
        if (bits & SU_WEAPONFRAME) != 0
          data[:weaponframe] = args[offset].to_i
          offset += 1
        end
        data[:armor] = 0
        if (bits & SU_ARMOR) != 0
          data[:armor] = args[offset].to_i
          offset += 1
        end
        data[:weapon_model_index] = 0
        if (bits & SU_WEAPON) != 0
          data[:weapon_model_index] = args[offset].to_i
          offset += 1
        end
        data[:health] = args[offset].to_i
        data[:currentammo] = args[offset + 1].to_i
        data[:ammo] = {
          shells: args[offset + 2].to_i,
          nails: args[offset + 3].to_i,
          rockets: args[offset + 4].to_i,
          cells: args[offset + 5].to_i
        }
        data[:activeweapon] = args[offset + 6].to_i
        @engine.progs_clientdata(data)
      end

      def finish_serverinfo(args)
        version = args[0].to_i
        @engine.progs_protocol_version(version, expected: PROTOCOL_VERSION)
        info = {
          protocol: version,
          max_clients: args[1].to_i,
          gametype: args[2].to_i,
          level_name: args[3].to_s,
          model_precache: [""],
          sound_precache: [""]
        }
        offset = 4
        while offset < args.length && !args[offset].to_s.empty?
          info[:model_precache] << args[offset].to_s
          offset += 1
        end
        offset += 1
        while offset < args.length && !args[offset].to_s.empty?
          info[:sound_precache] << args[offset].to_s
          offset += 1
        end
        @engine.progs_serverinfo(info)
      end

      def baseline_snapshot(args)
        {
          model: @engine.progs_model_precache&.[](args[0].to_i),
          modelindex: args[0].to_i,
          frame: args[1].to_i,
          colormap: args[2].to_i,
          skin: args[3].to_i,
          origin: [args[4].to_f, args[6].to_f, args[8].to_f],
          angles: [args[5].to_f, args[7].to_f, args[9].to_f]
        }
      end

      def cdtrack_missing_looptrack?(kind, value)
        @pending && @pending[:svc] == SVC_CDTRACK && @pending[:args].length == 1 &&
          value.to_i != @pending[:args].first.to_i &&
          kind == :byte &&
          [SVC_NOP, SVC_DISCONNECT, SVC_VERSION, SVC_SETVIEW, SVC_SOUND, SVC_TIME,
           SVC_SERVERINFO,
           SVC_LIGHTSTYLE, SVC_UPDATENAME, SVC_UPDATEFRAGS,
           SVC_CLIENTDATA, SVC_STOPSOUND, SVC_UPDATECOLORS, SVC_PARTICLE, SVC_DAMAGE,
           SVC_TEMP_ENTITY, SVC_SPAWNSTATIC, SVC_SPAWNBASELINE, SVC_SETPAUSE, SVC_SIGNONNUM,
           SVC_CENTERPRINT, SVC_KILLEDMONSTER, SVC_FOUNDSECRET, SVC_SPAWNSTATICSOUND,
           SVC_INTERMISSION, SVC_FINALE, SVC_CDTRACK, SVC_SELLSCREEN, SVC_CUTSCENE].include?(value.to_i)
      end

      def vec3(v)
        Math::Vec3.new(x: v[0].to_f, y: v[1].to_f, z: v[2].to_f)
      end

      def edict_sound_origin(edict)
        return Math::Vec3::ORIGIN unless edict

        origin = edict.origin
        mins = edict.mins
        maxs = edict.maxs
        Math::Vec3.new(x: origin[0].to_f + 0.5 * (mins[0].to_f + maxs[0].to_f),
                       y: origin[1].to_f + 0.5 * (mins[1].to_f + maxs[1].to_f),
                       z: origin[2].to_f + 0.5 * (mins[2].to_f + maxs[2].to_f))
      end
    end
  end
end
