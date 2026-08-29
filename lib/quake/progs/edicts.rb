# frozen_string_literal: true

require_relative "types"

module Quake
  module Progs
    # Edict storage. Quake keeps every entity's QuakeC fields in one flat block
    # of 4-byte words so OP_ADDRESS can hand QuakeC a plain byte offset into
    # sv.edicts. We keep the same visible layout for QuakeC fields: one Ruby
    # Array of Floats/Integers, with edict N owning the slice starting at
    # N * entityfields. Pointers passed around by STOREP are byte offsets, as in
    # the original VM.
    class Edicts
      MAX_EDICTS = 600 # svs.maxclients aside, this is Quake's MAX_EDICTS

      # Field names we do not turn into accessors because Object already owns
      # them; use ed[:name] for those.
      RESERVED_NAMES = %i[class inspect to_s hash dup clone freeze method send
                          display format frozen? tap then itself object_id].freeze

      attr_reader :program, :fields, :memory, :entityfields, :max_edicts
      attr_accessor :num_edicts

      def initialize(program, max_edicts: MAX_EDICTS)
        @program = program
        @entityfields = program.entityfields
        @max_edicts = max_edicts
        @memory = Array.new(max_edicts * @entityfields, 0.0)
        @fields = FieldOffsets.new(program)
        @edict_class = Edict.build_class(program, @fields)
        @edicts = Array.new(max_edicts) { |i| @edict_class.new(self, i) }
        @num_edicts = 0
        @time = 0.0
      end

      def [](num)
        @edicts[num]
      end
      alias edict [] # NUM_FOR_EDICT / EDICT_NUM

      def world
        @edicts[0]
      end

      def time=(value)
        @time = value
      end

      # ED_Alloc: reuse an edict that has been free for over half a second,
      # scanning past the client slots, otherwise grow the list.
      def alloc(reserved = 2)
        reserved.upto(@num_edicts - 1) do |i|
          ed = @edicts[i]
          next unless ed.free?
          next unless ed.free_time < 2.0 || @time - ed.free_time > 0.5

          ed.clear
          return ed
        end

        raise Error, "ED_Alloc: no free edicts" if @num_edicts == @max_edicts

        ed = @edicts[@num_edicts]
        @num_edicts += 1
        ed.clear
        ed
      end

      # ED_Free. Unlinking from the world is the server layer's job; the rest
      # matches pr_edict.c, which deliberately leaves most fields alone (they
      # are wiped on realloc) and parks nextthink at -1 so the think loop skips
      # the slot. References held by other entities are NOT cleared, same as
      # the original.
      def free(ed)
        f = @fields
        ed.set(f.model, 0)
        ed.set(f.takedamage, 0.0)
        ed.set(f.modelindex, 0.0)
        ed.set(f.colormap, 0.0) if f.colormap
        ed.set(f.skin, 0.0)
        ed.set(f.frame, 0.0)
        ed.set_vector(f.origin, 0.0, 0.0, 0.0)
        ed.set_vector(f.angles, 0.0, 0.0, 0.0)
        ed.set(f.nextthink, -1.0)
        ed.set(f.solid, 0.0)
        ed.free = true
        ed.free_time = @time
      end

      # Iterates allocated, non-free edicts (world included).
      def each_active
        return enum_for(:each_active) unless block_given?

        i = 0
        while i < @num_edicts
          ed = @edicts[i]
          yield ed unless ed.free?
          i += 1
        end
        self
      end

      def active
        each_active.to_a
      end

      def clear_all
        @memory.fill(0.0)
        @edicts.each { |ed| ed.reset_slot }
        @num_edicts = 0
      end

      # Pointer helpers. Quake pointers are byte offsets into sv.edicts:
      # OP_ADDRESS computes EDICT_TO_PROG(edict) + field_ofs * 4, and STOREP
      # casts that byte offset back to eval_t*.
      def pointer(ed, field_ofs)
        ((ed.num * @entityfields) + field_ofs) * 4
      end

      def read_pointer(ptr)
        @memory[pointer_index(ptr)]
      end

      def write_pointer(ptr, value)
        @memory[pointer_index(ptr)] = value
      end

      def valid_pointer?(ptr)
        ptr.is_a?(Integer) && ptr >= 0 && (ptr % 4).zero? && (ptr / 4) < @memory.length
      end

      def pointer_index(ptr)
        raise Error, "bad edict pointer #{ptr.inspect}" unless valid_pointer?(ptr)

        ptr / 4
      end
    end

    # Resolves the field offsets a program actually defines. Missing fields
    # return nil so optional mod fields degrade instead of raising.
    class FieldOffsets
      COMMON = %w[
        modelindex absmin absmax ltime movetype solid origin oldorigin velocity
        angles avelocity punchangle classname model frame skin effects mins maxs
        size touch use think blocked nextthink groundentity health frags weapon
        weaponmodel weaponframe currentammo ammo_shells ammo_nails ammo_rockets
        ammo_cells items takedamage chain deadflag view_ofs button0 button1
        button2 impulse fixangle v_angle idealpitch netname enemy flags colormap
        team max_health teleport_time armortype armorvalue waterlevel watertype
        ideal_yaw yaw_speed aiment goalentity spawnflags target targetname
        dmg_take dmg_save dmg_inflictor owner movedir message sounds noise
        noise1 noise2 noise3
      ].freeze

      def initialize(program)
        @offsets = {}
        program.fielddefs.each do |d|
          next if d.name.empty?

          @offsets[d.name] = d.ofs
        end
        COMMON.each do |name|
          ofs = @offsets[name]
          instance_variable_set(:"@#{name}", ofs)
          define_singleton_method(name) { ofs }
        end
      end

      def [](name)
        @offsets[name.to_s]
      end

      def key?(name)
        @offsets.key?(name.to_s)
      end

      def names
        @offsets.keys
      end
    end

    # One entity. Field reads/writes go straight into the shared memory array;
    # everything outside `v` (free list bookkeeping, area links, baselines) is
    # engine-private state that QuakeC cannot see.
    class Edict
      attr_reader :num, :base, :owner_list
      attr_accessor :free, :free_time, :area, :leafnums, :num_leafs, :baseline,
                    :send_flags, :touch_guard

      def self.build_class(program, fields)
        klass = Class.new(self)
        program.fielddefs.each do |d|
          name = d.name
          next if name.empty?

          sym = name.to_sym
          next if Edicts::RESERVED_NAMES.include?(sym)
          next if klass.method_defined?(sym)

          ofs = d.ofs
          if d.type == EV_VECTOR
            klass.define_method(sym) { @mem[@base + ofs, 3] }
            klass.define_method(:"#{name}=") do |v|
              b = @base + ofs
              @mem[b] = v[0].to_f
              @mem[b + 1] = v[1].to_f
              @mem[b + 2] = v[2].to_f
              v
            end
          else
            klass.define_method(sym) { @mem[@base + ofs] }
            klass.define_method(:"#{name}=") { |v| @mem[@base + ofs] = v }
          end
        end
        klass
      end

      def initialize(edicts, num)
        @edicts = edicts
        @num = num
        @mem = edicts.memory
        @width = edicts.entityfields
        @base = num * @width
        reset_slot
      end

      def reset_slot
        @free = true
        @free_time = 0.0
        @area = nil
        @leafnums = []
        @num_leafs = 0
        @baseline = nil
        @touch_guard = false
      end

      # ED_ClearEdict
      def clear
        wipe
        @free = false
        @free_time = 0.0
        @area = nil
        @num_leafs = 0
        @touch_guard = false
      end

      def wipe
        @mem.fill(0.0, @base, @width)
      end

      def free?
        @free
      end

      def get(ofs)
        @mem[@base + ofs]
      end

      def set(ofs, value)
        @mem[@base + ofs] = value
      end

      def get_vector(ofs)
        @mem[@base + ofs, 3]
      end

      def set_vector(ofs, x, y = nil, z = nil)
        b = @base + ofs
        if y.nil?
          @mem[b] = x[0].to_f
          @mem[b + 1] = x[1].to_f
          @mem[b + 2] = x[2].to_f
        else
          @mem[b] = x.to_f
          @mem[b + 1] = y.to_f
          @mem[b + 2] = z.to_f
        end
      end

      def [](name)
        ofs = @edicts.fields[name]
        return nil unless ofs

        @mem[@base + ofs]
      end

      def []=(name, value)
        ofs = @edicts.fields[name]
        raise Error, "no such entity field: #{name}" unless ofs

        @mem[@base + ofs] = value
      end

      def classname_string
        @edicts.program.string(self["classname"] || 0)
      end

      def inspect
        "#<Quake::Progs::Edict #{@num}#{@free ? " free" : " #{classname_string}"}>"
      end
    end
  end
end
