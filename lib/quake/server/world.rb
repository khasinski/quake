# frozen_string_literal: true

require_relative "../math/vec3"
require_relative "../bsp/types"
require_relative "../physics/hull_trace"

module Quake
  module Server
    # movetype_t (NQ/server.h:119-130, WinQuake/server.h:116-127)
    MOVETYPE_NONE = 0 unless const_defined?(:MOVETYPE_NONE, false)
    MOVETYPE_ANGLENOCLIP = 1 unless const_defined?(:MOVETYPE_ANGLENOCLIP, false)
    MOVETYPE_ANGLECLIP = 2 unless const_defined?(:MOVETYPE_ANGLECLIP, false)
    MOVETYPE_WALK = 3 unless const_defined?(:MOVETYPE_WALK, false)
    MOVETYPE_STEP = 4 unless const_defined?(:MOVETYPE_STEP, false)
    MOVETYPE_FLY = 5 unless const_defined?(:MOVETYPE_FLY, false)
    MOVETYPE_TOSS = 6 unless const_defined?(:MOVETYPE_TOSS, false)
    MOVETYPE_PUSH = 7 unless const_defined?(:MOVETYPE_PUSH, false)
    MOVETYPE_NOCLIP = 8 unless const_defined?(:MOVETYPE_NOCLIP, false)
    MOVETYPE_FLYMISSILE = 9 unless const_defined?(:MOVETYPE_FLYMISSILE, false)
    MOVETYPE_BOUNCE = 10 unless const_defined?(:MOVETYPE_BOUNCE, false)
    MOVETYPE_BOUNCEMISSILE = 11 unless const_defined?(:MOVETYPE_BOUNCEMISSILE, false)

    # solid_t (NQ/server.h:132-136)
    SOLID_NOT = 0 unless const_defined?(:SOLID_NOT, false)             # no interaction with other objects
    SOLID_TRIGGER = 1 unless const_defined?(:SOLID_TRIGGER, false)     # touch on edge, but not blocking
    SOLID_BBOX = 2 unless const_defined?(:SOLID_BBOX, false)           # touch on edge, block
    SOLID_SLIDEBOX = 3 unless const_defined?(:SOLID_SLIDEBOX, false)   # touch on edge, but not an onground
    SOLID_BSP = 4 unless const_defined?(:SOLID_BSP, false)             # bsp clip, touch on edge, block

    # edict->v.flags (NQ/server.h:148-161)
    FL_FLY = 1 unless const_defined?(:FL_FLY, false)
    FL_SWIM = 2 unless const_defined?(:FL_SWIM, false)
    FL_CONVEYOR = 4 unless const_defined?(:FL_CONVEYOR, false)
    FL_CLIENT = 8 unless const_defined?(:FL_CLIENT, false)
    FL_INWATER = 16 unless const_defined?(:FL_INWATER, false)
    FL_MONSTER = 32 unless const_defined?(:FL_MONSTER, false)
    FL_GODMODE = 64 unless const_defined?(:FL_GODMODE, false)
    FL_NOTARGET = 128 unless const_defined?(:FL_NOTARGET, false)
    FL_ITEM = 256 unless const_defined?(:FL_ITEM, false)
    FL_ONGROUND = 512 unless const_defined?(:FL_ONGROUND, false)
    FL_PARTIALGROUND = 1024 unless const_defined?(:FL_PARTIALGROUND, false)
    FL_WATERJUMP = 2048 unless const_defined?(:FL_WATERJUMP, false)
    FL_JUMPRELEASED = 4096 unless const_defined?(:FL_JUMPRELEASED, false)

    # contents (include/bspfile.h:135-149)
    CONTENTS_EMPTY = -1 unless const_defined?(:CONTENTS_EMPTY, false)
    CONTENTS_SOLID = -2 unless const_defined?(:CONTENTS_SOLID, false)
    CONTENTS_WATER = -3 unless const_defined?(:CONTENTS_WATER, false)
    CONTENTS_SLIME = -4 unless const_defined?(:CONTENTS_SLIME, false)
    CONTENTS_LAVA = -5 unless const_defined?(:CONTENTS_LAVA, false)
    CONTENTS_SKY = -6 unless const_defined?(:CONTENTS_SKY, false)
    CONTENTS_ORIGIN = -7 unless const_defined?(:CONTENTS_ORIGIN, false)
    CONTENTS_CLIP = -8 unless const_defined?(:CONTENTS_CLIP, false)
    CONTENTS_CURRENT_0 = -9 unless const_defined?(:CONTENTS_CURRENT_0, false)
    CONTENTS_CURRENT_90 = -10 unless const_defined?(:CONTENTS_CURRENT_90, false)
    CONTENTS_CURRENT_180 = -11 unless const_defined?(:CONTENTS_CURRENT_180, false)
    CONTENTS_CURRENT_270 = -12 unless const_defined?(:CONTENTS_CURRENT_270, false)
    CONTENTS_CURRENT_UP = -13 unless const_defined?(:CONTENTS_CURRENT_UP, false)
    CONTENTS_CURRENT_DOWN = -14 unless const_defined?(:CONTENTS_CURRENT_DOWN, false)

    # movetype for SV_Move (include/world.h:29-31)
    MOVE_NORMAL = 0
    MOVE_NOMONSTERS = 1
    MOVE_MISSILE = 2

    MOVE_TYPES = { normal: MOVE_NORMAL,
                   nomonsters: MOVE_NOMONSTERS,
                   missile: MOVE_MISSILE }.freeze

    AREA_DEPTH = 4  # world.c:129
    AREA_NODES = 32 # world.c:130
    MAX_ENT_LEAFS = 16 # include/progs.h:37
    DIST_EPSILON = 0.03125 # world.c, 1/32 -- kept for the physics layer

    # PSIDE_* used by BOX_ON_PLANE_SIDE (include/mathlib.h)
    PSIDE_FRONT = 1
    PSIDE_BACK = 2

    # trace_t (include/world.h). Vectors are plain [x, y, z] Arrays here, per
    # the server-layer representation contract.
    Trace = Struct.new(:allsolid, :startsolid, :inopen, :inwater,
                       :fraction, :endpos, :plane_normal, :plane_dist,
                       :ent, keyword_init: true)

    # A clipping hull: enough of C's hull_t to drive Physics::HullTrace.
    Hull = Data.define(:clipnodes, :planes, :first_clipnode,
                       :clip_mins, :clip_maxs)

    # link_t (include/quakedef.h / common/link.c). Quake threads edicts onto
    # per-areanode circular doubly linked lists through an embedded link_t; we
    # keep the same structure so that removing an edict from inside an
    # iteration behaves exactly like the C original.
    class Link
      attr_accessor :prev, :next_link, :edict

      def initialize(edict = nil)
        @edict = edict
        @prev = nil
        @next_link = nil
      end

      # ClearLink
      def clear
        @prev = self
        @next_link = self
      end

      # RemoveLink
      def remove
        @next_link.prev = @prev
        @prev.next_link = @next_link
      end

      # InsertLinkBefore
      def insert_before(before)
        @next_link = before
        @prev = before.prev
        @prev.next_link = self
        @next_link.prev = self
      end

      def linked?
        !@prev.nil?
      end
    end

    # areanode_t (world.c:121-127)
    class AreaNode
      attr_accessor :axis, :dist, :children, :trigger_edicts, :solid_edicts

      def initialize
        @axis = -1
        @dist = 0.0
        @children = [nil, nil]
        @trigger_edicts = Link.new
        @solid_edicts = Link.new
        @trigger_edicts.clear
        @solid_edicts.clear
      end
    end

    # moveclip_t (world.c:52-60 / WinQuake/world.c:31-40)
    MoveClip = Struct.new(:boxmins, :boxmaxs, :mins, :maxs, :mins2, :maxs2,
                          :start, :end_pos, :type, :passedict, keyword_init: true)

    # world.c -- the server's world query layer: the areanode tree entities are
    # linked into, box/BSP hull selection, and the move (trace) entry points.
    class World
      attr_reader :edicts, :program, :area_nodes
      attr_accessor :vm, :time

      # `models` maps a server modelindex to a Bsp::Model, mirroring sv.models.
      # SV_SpawnServer precaches the world model at index 1 and submodel *i at
      # index 1+i (NQ/sv_main.c), so the default derives that from the level.
      def initialize(level:, edicts:, program: nil, vm: nil, models: nil)
        @level = level
        @edicts = edicts
        @program = program || edicts.program
        @vm = vm
        @models = models
        @fields = edicts.fields
        @time = nil
        @link_next = nil
        clear
      end

      def level
        @level
      end

      def level=(new_level)
        @level = new_level
        clear
      end

      # SV_ClearWorld (world.c:265-274)
      def clear
        @area_nodes = []
        mins, maxs = world_bounds
        create_area_node(0, mins, maxs)
        @edicts.each_active { |ed| ed.area = nil } if @edicts
        @area_nodes[0]
      end

      # SV_UnlinkEdict (world.c:279-292)
      def unlink_edict(ed)
        link = ed.area
        return if link.nil? || !link.linked?

        link.remove
        # C fixes up the caller's `next` pointer through sv_link_next so that a
        # touch function removing the edict we are standing on cannot leave the
        # SV_TouchLinks loop dangling (world.c:286-289).
        @link_next[0] = link.next_link if @link_next && @link_next[0].equal?(link)
        link.prev = nil
        link.next_link = nil
        nil
      end

      # SV_LinkEdict (world.c:394-478)
      def link_edict(ed, touch_triggers: false)
        unlink_edict(ed) if ed.area&.linked?
        return if ed.num.zero? # don't add the world
        return if ed.free?

        f = @fields
        origin = ed.get_vector(f.origin)
        mins = ed.get_vector(f.mins)
        maxs = ed.get_vector(f.maxs)
        absmin = [origin[0] + mins[0], origin[1] + mins[1], origin[2] + mins[2]]
        absmax = [origin[0] + maxs[0], origin[1] + maxs[1], origin[2] + maxs[2]]

        if (ed.get(f.flags).to_i & FL_ITEM) != 0
          # items are easier to pick up off shelves (world.c:419-425)
          absmin[0] -= 15
          absmin[1] -= 15
          absmax[0] += 15
          absmax[1] += 15
        else
          # movement is clipped an epsilon away from the real edge
          # (world.c:426-436)
          absmin[0] -= 1
          absmin[1] -= 1
          absmin[2] -= 1
          absmax[0] += 1
          absmax[1] += 1
          absmax[2] += 1
        end
        ed.set_vector(f.absmin, absmin)
        ed.set_vector(f.absmax, absmax)

        # link to PVS leafs (world.c:439-441)
        ed.num_leafs = 0
        if !ed.get(f.modelindex).to_i.zero? && @level
          find_touched_leafs(ed, @level.models[0].head_nodes[0], absmin, absmax)
        end

        solid = ed.get(f.solid).to_i
        return if solid == SOLID_NOT

        # find the first node that the ent's box crosses (world.c:446-456)
        node = @area_nodes[0]
        loop do
          break if node.axis == -1

          node = if absmin[node.axis] > node.dist
                   node.children[0]
                 elsif absmax[node.axis] < node.dist
                   node.children[1]
                 else
                   break
                 end
        end

        link = (ed.area ||= Link.new(ed))
        link.edict = ed
        if solid == SOLID_TRIGGER
          link.insert_before(node.trigger_edicts)
        else
          link.insert_before(node.solid_edicts)
        end

        touch_links(ed, @area_nodes[0]) if touch_triggers
        nil
      end

      # SV_PointContents (world.c:481-499). NQ folds the CONTENTS_CURRENT_*
      # water currents back onto CONTENTS_WATER.
      def point_contents(point)
        return CONTENTS_EMPTY unless @level

        clipnodes = Quake::Physics::HullTrace.hull0_clipnodes(@level)
        contents = Quake::Physics::HullTrace.point_contents(
          clipnodes, @level.planes, @level.models[0].head_nodes[0], vec3(point)
        )
        if contents <= CONTENTS_CURRENT_0 && contents >= CONTENTS_CURRENT_DOWN
          contents = CONTENTS_WATER
        end
        contents
      end

      # SV_TestEntityPosition (world.c:503-520)
      def test_entity_position(ed)
        f = @fields
        origin = ed.get_vector(f.origin)
        trace = move(origin, ed.get_vector(f.mins), ed.get_vector(f.maxs),
                     origin, MOVE_NORMAL, ed)
        trace.startsolid ? @edicts.world : nil
      end

      # SV_HullForEntity (world.c:63-111). Returns [hull, offset]; offset must
      # be subtracted from the trace endpoints to move them into hull space.
      def hull_for_entity(ed, mins, maxs)
        f = @fields
        origin = ed.get_vector(f.origin)
        solid = ed.get(f.solid).to_i

        # The world edict is always the world brush model; treating it as such
        # keeps traces sane even before SV_SpawnServer has stamped SOLID_BSP.
        if solid == SOLID_BSP || ed.num.zero?
          if solid == SOLID_BSP && ed.get(f.movetype).to_i != MOVETYPE_PUSH
            raise "SOLID_BSP without MOVETYPE_PUSH"
          end

          modelindex = ed.num.zero? ? 1 : ed.get(f.modelindex).to_i
          model = brush_model(modelindex)
          raise "MOVETYPE_PUSH with a non bsp model" unless model

          size_x = maxs[0] - mins[0]
          hull_num = if size_x < 3
                       0
                     elsif size_x <= 32
                       1
                     else
                       2
                     end
          hull = bsp_hull(model, hull_num)
          clip_mins = hull.clip_mins
          offset = [clip_mins[0] - mins[0] + origin[0],
                    clip_mins[1] - mins[1] + origin[1],
                    clip_mins[2] - mins[2] + origin[2]]
          [hull, offset]
        else
          # SV_HullForBox: a temp hull built from the bbox sizes
          emins = ed.get_vector(f.mins)
          emaxs = ed.get_vector(f.maxs)
          hull = Quake::Physics::HullTrace.hull_for_box(
            Quake::Math::Vec3.new(emins[0] - maxs[0], emins[1] - maxs[1], emins[2] - maxs[2]),
            Quake::Math::Vec3.new(emaxs[0] - mins[0], emaxs[1] - mins[1], emaxs[2] - mins[2])
          )
          [hull, origin]
        end
      end

      # SV_ClipMoveToEntity (WinQuake/world.c:716-801, world.c:530-566)
      def clip_move_to_entity(ent, start, mins, maxs, stop)
        trace = Trace.new(
          allsolid: true, startsolid: false, inopen: false, inwater: false,
          fraction: 1.0, endpos: [stop[0], stop[1], stop[2]],
          plane_normal: [0.0, 0.0, 0.0], plane_dist: 0.0, ent: nil
        )

        hull, offset = hull_for_entity(ent, mins, maxs)
        start_l = Quake::Math::Vec3.new(start[0] - offset[0], start[1] - offset[1],
                                        start[2] - offset[2])
        end_l = Quake::Math::Vec3.new(stop[0] - offset[0], stop[1] - offset[1],
                                      stop[2] - offset[2])

        result = Quake::Physics::HullTrace.trace(
          hull.clipnodes, hull.planes, hull.first_clipnode, start_l, end_l
        )

        trace.startsolid = result.start_solid ? true : false
        trace.inopen = result.in_open ? true : false
        trace.inwater = result.in_water ? true : false
        # SV_RecursiveHullCheck starts with allsolid true and clears it on the
        # first non-solid leaf; HullTrace tracks that as inopen/inwater.
        trace.allsolid = !(trace.inopen || trace.inwater)
        trace.fraction = result.fraction
        if result.plane_normal
          n = result.plane_normal
          trace.plane_normal = [n.x, n.y, n.z]
          trace.plane_dist = result.plane_dist
        end

        # fix trace up by the offset (WinQuake/world.c:795-797)
        if trace.fraction != 1.0
          e = result.end_pos
          trace.endpos = [e.x + offset[0], e.y + offset[1], e.z + offset[2]]
        end

        # did we clip the move? (WinQuake/world.c:799-800)
        trace.ent = ent if trace.fraction < 1.0 || trace.startsolid
        trace
      end

      # SV_MoveBounds (world.c:648-664)
      def move_bounds(start, mins, maxs, stop)
        boxmins = [0.0, 0.0, 0.0]
        boxmaxs = [0.0, 0.0, 0.0]
        3.times do |i|
          if stop[i] > start[i]
            boxmins[i] = start[i] + mins[i] - 1
            boxmaxs[i] = stop[i] + maxs[i] + 1
          else
            boxmins[i] = stop[i] + mins[i] - 1
            boxmaxs[i] = start[i] + maxs[i] + 1
          end
        end
        [boxmins, boxmaxs]
      end

      # SV_Move (WinQuake/world.c:920-960, world.c:674-733)
      def move(start, mins, maxs, stop, type = MOVE_NORMAL, pass_edict = nil)
        move_type = self.class.move_type_value(type)

        # clip to world
        trace = clip_move_to_entity(@edicts.world, start, mins, maxs, stop)

        if move_type == MOVE_MISSILE
          mins2 = [-15.0, -15.0, -15.0]
          maxs2 = [15.0, 15.0, 15.0]
        else
          mins2 = mins
          maxs2 = maxs
        end

        boxmins, boxmaxs = move_bounds(start, mins2, maxs2, stop)
        clip = MoveClip.new(
          boxmins: boxmins, boxmaxs: boxmaxs,
          mins: mins, maxs: maxs, mins2: mins2, maxs2: maxs2,
          start: start, end_pos: stop, type: move_type, passedict: pass_edict
        )

        clip_to_links(@area_nodes[0], clip, trace)
      end

      # Every linked edict whose absmin/absmax overlaps the box. Used by
      # findradius and by the physics layer's push/rider scans.
      def edicts_in_box(mins, maxs)
        out = []
        collect_in_box(@area_nodes[0], mins, maxs, out)
        out
      end

      def self.move_type_value(type)
        return type.to_i if type.is_a?(Numeric)

        MOVE_TYPES.fetch(type) { raise ArgumentError, "unknown move type #{type.inspect}" }
      end

      private

      # SV_CreateAreaNode (world.c:219-259)
      def create_area_node(depth, mins, maxs)
        raise "SV_CreateAreaNode: sv_numareanodes == AREA_NODES" if @area_nodes.size == AREA_NODES

        anode = AreaNode.new
        @area_nodes << anode

        if depth == AREA_DEPTH
          anode.axis = -1
          anode.children[0] = anode.children[1] = nil
          return anode
        end

        size = [maxs[0] - mins[0], maxs[1] - mins[1], maxs[2] - mins[2]]
        anode.axis = size[0] > size[1] ? 0 : 1
        anode.dist = 0.5 * (maxs[anode.axis] + mins[anode.axis])

        mins1 = mins.dup
        maxs1 = maxs.dup
        mins2 = mins.dup
        maxs2 = maxs.dup
        maxs1[anode.axis] = anode.dist
        mins2[anode.axis] = anode.dist

        anode.children[0] = create_area_node(depth + 1, mins2, maxs2)
        anode.children[1] = create_area_node(depth + 1, mins1, maxs1)
        anode
      end

      def world_bounds
        if @level
          mins = @level.models[0].mins
          maxs = @level.models[0].maxs
          [[mins.x, mins.y, mins.z], [maxs.x, maxs.y, maxs.z]]
        else
          [[-4096.0, -4096.0, -4096.0], [4096.0, 4096.0, 4096.0]]
        end
      end

      # SV_TouchLinks (world.c:297-360)
      def touch_links(ent, node)
        f = @fields
        triggers = node.trigger_edicts
        holder = [nil]
        saved_link_next = @link_next
        @link_next = holder

        link = triggers.next_link
        while link && !link.equal?(triggers)
          holder[0] = link.next_link
          touch = link.edict
          if touch && !touch.equal?(ent) && !touch.free? && !touch.touch_guard
            touch_fn = touch.get(f.touch).to_i
            if !touch_fn.zero? && touch.get(f.solid).to_i == SOLID_TRIGGER &&
               boxes_overlap?(ent, touch)
              dispatch_touch(touch, ent)
            end
          end
          link = holder[0]
        end

        @link_next = saved_link_next

        # recurse down both sides (world.c:349-359)
        return if node.axis == -1

        absmin = ent.get_vector(f.absmin)
        absmax = ent.get_vector(f.absmax)
        touch_links(ent, node.children[0]) if absmax[node.axis] > node.dist
        touch_links(ent, node.children[1]) if absmin[node.axis] < node.dist
        nil
      end

      # The self/other save/restore around PR_ExecuteProgram (world.c:333-345).
      # touch_guard is a Ruby-side re-entrancy guard: C happily recurses into a
      # trigger that re-links the toucher, which here would blow the stack.
      def dispatch_touch(touch, ent)
        return unless @vm

        old_self = @vm.self_edict
        old_other = @vm.other_edict
        touch.touch_guard = true
        begin
          @vm.set_global("time", @time) if @time
          @vm.call(touch.get(@fields.touch).to_i, self_edict: touch, other_edict: ent)
        ensure
          touch.touch_guard = false
          @vm.self_edict = old_self
          @vm.other_edict = old_other
        end
      end

      # SV_FindTouchedLeafs (world.c:368-389). Node children are indices here:
      # >= 0 is a node, < 0 is leaf -(child + 1).
      def find_touched_leafs(ed, node_index, absmin, absmax)
        if node_index < 0
          leaf_index = -node_index - 1
          leaf = @level.leafs[leaf_index]
          return if leaf.nil? || leaf.contents == CONTENTS_SOLID
          return if ed.num_leafs >= MAX_ENT_LEAFS

          # leafnum = leaf - worldmodel->leafs - 1
          ed.leafnums[ed.num_leafs] = leaf_index - 1
          ed.num_leafs += 1
          return
        end

        node = @level.nodes[node_index]
        return unless node

        plane = @level.planes[node.plane_index]
        sides = box_on_plane_side(absmin, absmax, plane)
        find_touched_leafs(ed, node.children[0], absmin, absmax) if (sides & PSIDE_FRONT) != 0
        find_touched_leafs(ed, node.children[1], absmin, absmax) if (sides & PSIDE_BACK) != 0
        nil
      end

      # BOX_ON_PLANE_SIDE (include/mathlib.h / Mod_BoxOnPlaneSide)
      def box_on_plane_side(mins, maxs, plane)
        type = plane.type
        if type < 3
          return PSIDE_FRONT if plane.dist <= mins[type]
          return PSIDE_BACK if plane.dist >= maxs[type]

          return PSIDE_FRONT | PSIDE_BACK
        end

        n = plane.normal
        dist1 = 0.0
        dist2 = 0.0
        [n.x, n.y, n.z].each_with_index do |ni, i|
          if ni >= 0
            dist1 += ni * maxs[i]
            dist2 += ni * mins[i]
          else
            dist1 += ni * mins[i]
            dist2 += ni * maxs[i]
          end
        end

        sides = 0
        sides |= PSIDE_FRONT if dist1 >= plane.dist
        sides |= PSIDE_BACK if dist2 < plane.dist
        sides
      end

      # SV_ClipToLinks (WinQuake/world.c:812-882, world.c:576-641)
      def clip_to_links(node, clip, trace)
        f = @fields
        mem = @edicts.memory
        amin = f.absmin
        amax = f.absmax
        head = node.solid_edicts
        link = head.next_link

        while link && !link.equal?(head)
          nxt = link.next_link
          touch = link.edict
          link = nxt
          next if touch.nil? || touch.free?

          solid = touch.get(f.solid).to_i
          next if solid == SOLID_NOT
          next if clip.passedict && touch.equal?(clip.passedict)
          raise "Trigger in clipping list" if solid == SOLID_TRIGGER
          next if clip.type == MOVE_NOMONSTERS && solid != SOLID_BSP

          b = touch.base
          next if clip.boxmins[0] > mem[b + amax] ||
                  clip.boxmins[1] > mem[b + amax + 1] ||
                  clip.boxmins[2] > mem[b + amax + 2] ||
                  clip.boxmaxs[0] < mem[b + amin] ||
                  clip.boxmaxs[1] < mem[b + amin + 1] ||
                  clip.boxmaxs[2] < mem[b + amin + 2]

          # points never interact (WinQuake/world.c:842-843)
          if clip.passedict &&
             !clip.passedict.get(f.size).to_f.zero? && touch.get(f.size).to_f.zero?
            next
          end

          # might intersect, so do an exact clip
          return trace if trace.allsolid

          if clip.passedict
            next if touch.get(f.owner).to_i == clip.passedict.num
            next if clip.passedict.get(f.owner).to_i == touch.num
          end

          hit = if (touch.get(f.flags).to_i & FL_MONSTER) != 0
                  clip_move_to_entity(touch, clip.start, clip.mins2, clip.maxs2, clip.end_pos)
                else
                  clip_move_to_entity(touch, clip.start, clip.mins, clip.maxs, clip.end_pos)
                end

          if hit.allsolid || hit.startsolid || hit.fraction < trace.fraction
            hit.ent = touch
            if trace.startsolid
              trace = hit
              trace.startsolid = true
            else
              trace = hit
            end
          elsif hit.startsolid
            trace.startsolid = true
          end
        end

        # recurse down both sides
        return trace if node.axis == -1

        trace = clip_to_links(node.children[0], clip, trace) if clip.boxmaxs[node.axis] > node.dist
        trace = clip_to_links(node.children[1], clip, trace) if clip.boxmins[node.axis] < node.dist
        trace
      end

      def collect_in_box(node, mins, maxs, out)
        [node.solid_edicts, node.trigger_edicts].each do |head|
          link = head.next_link
          while link && !link.equal?(head)
            nxt = link.next_link
            ed = link.edict
            out << ed if ed && !ed.free? && overlaps_box?(ed, mins, maxs)
            link = nxt
          end
        end

        return if node.axis == -1

        collect_in_box(node.children[0], mins, maxs, out) if maxs[node.axis] > node.dist
        collect_in_box(node.children[1], mins, maxs, out) if mins[node.axis] < node.dist
        nil
      end

      # The absmin/absmax overlap rejection shared by SV_TouchLinks (world.c:325-332)
      def boxes_overlap?(ent, touch)
        mem = @edicts.memory
        amin = @fields.absmin
        amax = @fields.absmax
        eb = ent.base
        tb = touch.base
        !(mem[eb + amin] > mem[tb + amax] ||
          mem[eb + amin + 1] > mem[tb + amax + 1] ||
          mem[eb + amin + 2] > mem[tb + amax + 2] ||
          mem[eb + amax] < mem[tb + amin] ||
          mem[eb + amax + 1] < mem[tb + amin + 1] ||
          mem[eb + amax + 2] < mem[tb + amin + 2])
      end

      def overlaps_box?(ed, mins, maxs)
        mem = @edicts.memory
        amin = @fields.absmin
        amax = @fields.absmax
        b = ed.base
        !(mem[b + amin] > maxs[0] || mem[b + amin + 1] > maxs[1] ||
          mem[b + amin + 2] > maxs[2] || mem[b + amax] < mins[0] ||
          mem[b + amax + 1] < mins[1] || mem[b + amax + 2] < mins[2])
      end

      def brush_model(modelindex)
        return @models[modelindex] if @models
        return nil unless @level
        return nil if modelindex < 1 || modelindex > @level.models.size

        @level.models[modelindex - 1]
      end

      # brushmodel->hulls[n]: hull 0 is the render node tree duplicated as
      # clipnodes (Mod_MakeHull0), hulls 1 and 2 are the real clipnode hulls.
      def bsp_hull(model, hull_num)
        head_node = model.head_nodes[hull_num]
        if hull_num.zero?
          Hull.new(clipnodes: Quake::Physics::HullTrace.hull0_clipnodes(@level),
                   planes: @level.planes, first_clipnode: head_node,
                   clip_mins: [0.0, 0.0, 0.0], clip_maxs: [0.0, 0.0, 0.0])
        else
          h = @level.hulls[hull_num]
          Hull.new(clipnodes: @level.clipnodes, planes: @level.planes,
                   first_clipnode: head_node,
                   clip_mins: [h.clip_mins.x, h.clip_mins.y, h.clip_mins.z],
                   clip_maxs: [h.clip_maxs.x, h.clip_maxs.y, h.clip_maxs.z])
        end
      end

      def vec3(point)
        return point if point.is_a?(Quake::Math::Vec3)

        Quake::Math::Vec3.new(point[0], point[1], point[2])
      end
    end
  end
end
