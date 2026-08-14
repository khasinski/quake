# frozen_string_literal: true

module Quake
  module Physics
    # Trace result from hull tracing.
    TraceResult = Data.define(
      :all_solid,    # started inside solid
      :start_solid,  # started inside solid but found empty space
      :in_open,      # trace passed through open space
      :in_water,     # trace passed through water
      :fraction,     # 0.0-1.0, how far along the trace before hitting
      :end_pos,      # final position (Vec3)
      :plane_normal, # normal of hit plane (Vec3 or nil)
      :plane_dist    # distance of hit plane (Float or nil)
    )

    CONTENTS_EMPTY = -1
    CONTENTS_SOLID = -2
    CONTENTS_WATER = -3
    CONTENTS_SLIME = -4
    CONTENTS_LAVA  = -5
    CONTENTS_SKY   = -6

    DIST_EPSILON = 0.03125 # 1/32, same as Quake
    BoxHull = Data.define(:clipnodes, :planes, :first_clipnode, :last_clipnode)

    module HullTrace
      def self.hull_for_box(mins, maxs)
        clipnodes = 6.times.map do |i|
          side = i & 1
          children = Array.new(2)
          children[side] = CONTENTS_EMPTY
          children[side ^ 1] = i == 5 ? CONTENTS_SOLID : i + 1

          Quake::Bsp::ClipNode.new(plane_index: i, children: children)
        end

        planes = [
          box_plane(type: 0, dist: maxs.x),
          box_plane(type: 0, dist: mins.x),
          box_plane(type: 1, dist: maxs.y),
          box_plane(type: 1, dist: mins.y),
          box_plane(type: 2, dist: maxs.z),
          box_plane(type: 2, dist: mins.z)
        ]

        BoxHull.new(
          clipnodes: clipnodes, planes: planes,
          first_clipnode: 0, last_clipnode: 5
        )
      end

      # Check what content type a point is in, using the clipnode tree.
      # hull_clipnodes: array of ClipNode
      # planes: array of Plane
      # node_index: starting clipnode index
      # point: Vec3
      def self.point_contents(clipnodes, planes, node_index, point)
        while node_index >= 0
          if node_index >= clipnodes.size
            raise "SV_HullPointContents: bad node number"
          end

          node = clipnodes[node_index]
          plane = planes[node.plane_index]

          dist = plane_distance(plane, point)
          node_index = dist >= 0 ? node.children[0] : node.children[1]
        end
        node_index # negative value = content type
      end

      # Trace a line from p1 to p2 through the hull.
      # Returns a TraceResult.
      def self.trace(clipnodes, planes, node_index, p1, p2)
        result = {
          all_solid: false, start_solid: false,
          in_open: false, in_water: false,
          fraction: 1.0, end_pos: p2,
          plane_normal: nil, plane_dist: nil
        }

        recursive_trace(clipnodes, planes, node_index, node_index, 0.0, 1.0, p1, p2, result)

        if result[:fraction] == 1.0
          result[:end_pos] = p2
        else
          result[:end_pos] = Math::Vec3.new(
            p1.x + result[:fraction] * (p2.x - p1.x),
            p1.y + result[:fraction] * (p2.y - p1.y),
            p1.z + result[:fraction] * (p2.z - p1.z)
          )
        end

        TraceResult.new(**result)
      end

      # Quake's Mod_MakeHull0: duplicate the render node tree as clipnodes so
      # point traces (hull 0) can reuse the same recursive hull check.  A node
      # child < 0 encodes leaf -(child + 1); hull 0 replaces it with the leaf
      # contents, exactly like the C loader.
      def self.hull0_clipnodes(level)
        return @hull0_clipnodes if @hull0_level&.equal?(level)

        @hull0_level = level
        @hull0_clipnodes = level.nodes.map do |node|
          children = node.children.map do |child|
            child >= 0 ? child : level.leafs[-child - 1].contents
          end
          Quake::Bsp::ClipNode.new(plane_index: node.plane_index, children: children)
        end
      end

      # Trace against the world AND all solid brush entities, returning the
      # nearest hit.  Brush entity traces are done in entity-local space
      # (subtract origin, trace sub-model hull, transform back).
      # hull_num 0 is a point trace through the render-node hull, matching
      # Quake's SV_TraceLine with MOVE_NOMONSTERS (world + SOLID_BSP only).
      def self.trace_world_and_entities(level, p1, p2, brush_entities, hull_num: 1)
        clipnodes = hull_num.zero? ? hull0_clipnodes(level) : level.clipnodes
        planes = level.planes

        # World trace
        world_hull = level.models[0].head_nodes[hull_num]
        world_hull = level.models[0].head_nodes[0] if world_hull < 0 || world_hull >= clipnodes.size
        best = trace(clipnodes, planes, world_hull, p1, p2)

        # Trace against each brush entity's sub-model
        brush_entities&.each do |ent|
          next unless ent.brush_entity?
          next if ent.removed?
          # Triggers are SOLID_TRIGGER in Quake: they detect overlap but
          # don't block movement. They're handled by check_triggers.
          next if ent.classname.start_with?("trigger_")
          next if ent.classname == "func_illusionary"
          model = level.models[ent.model_index]
          next unless model

          sub_hull = model.head_nodes[hull_num]
          # Many sub-models only have hull 0; fall back gracefully
          sub_hull = model.head_nodes[0] if sub_hull < 0 || sub_hull >= clipnodes.size
          next if sub_hull < 0 || sub_hull >= clipnodes.size

          # Transform trace into entity-local space
          offset = ent.position
          local_p1 = Math::Vec3.new(p1.x - offset.x, p1.y - offset.y, p1.z - offset.z)
          local_p2 = Math::Vec3.new(p2.x - offset.x, p2.y - offset.y, p2.z - offset.z)

          sub_result = trace(clipnodes, planes, sub_hull, local_p1, local_p2)

          # Keep nearest hit
          if sub_result.fraction < best.fraction
            # Transform end_pos back to world space
            ep = sub_result.end_pos
            best = TraceResult.new(
              all_solid: sub_result.all_solid,
              start_solid: sub_result.start_solid,
              in_open: sub_result.in_open,
              in_water: sub_result.in_water,
              fraction: sub_result.fraction,
              end_pos: Math::Vec3.new(ep.x + offset.x, ep.y + offset.y, ep.z + offset.z),
              plane_normal: sub_result.plane_normal,
              plane_dist: sub_result.plane_dist
            )
          end
        end

        best
      end

      private_class_method def self.recursive_trace(clipnodes, planes, root, node_index, p1f, p2f, p1, p2, result)
        if node_index < 0
          # Leaf content
          if node_index == CONTENTS_SOLID
            result[:all_solid] = true unless result[:in_open]
            result[:start_solid] = true
          else
            result[:all_solid] = false
            result[:in_open] = true if node_index == CONTENTS_EMPTY
            result[:in_water] = true if node_index <= CONTENTS_WATER
          end
          return
        end

        if node_index >= clipnodes.size
          raise "SV_RecursiveHullCheck: bad node number"
        end

        node = clipnodes[node_index]
        plane = planes[node.plane_index]

        d1 = plane_distance(plane, p1)
        d2 = plane_distance(plane, p2)

        # Both on same side?
        if d1 >= 0 && d2 >= 0
          recursive_trace(clipnodes, planes, root, node.children[0], p1f, p2f, p1, p2, result)
          return
        end
        if d1 < 0 && d2 < 0
          recursive_trace(clipnodes, planes, root, node.children[1], p1f, p2f, p1, p2, result)
          return
        end

        # Split - find the crossing point
        if d1 < 0
          frac = (d1 + DIST_EPSILON) / (d1 - d2)
          side = 1
        else
          frac = (d1 - DIST_EPSILON) / (d1 - d2)
          side = 0
        end

        frac = frac.clamp(0.0, 1.0)

        midf = p1f + (p2f - p1f) * frac
        mid = Math::Vec3.new(
          p1.x + frac * (p2.x - p1.x),
          p1.y + frac * (p2.y - p1.y),
          p1.z + frac * (p2.z - p1.z)
        )

        # Traverse near side first
        recursive_trace(clipnodes, planes, root, node.children[side], p1f, midf, p1, mid, result)

        # Check if near side hit anything
        contents = point_contents(clipnodes, planes, node.children[1 - side], mid)
        if contents != CONTENTS_SOLID
          # Continue to far side
          recursive_trace(clipnodes, planes, root, node.children[1 - side], midf, p2f, mid, p2, result)
          return
        end

        # Never got out of the solid area
        return if result[:all_solid]

        # Far side is solid - this is the impact point
        if result[:fraction] > midf
          if side == 0
            normal = plane.normal
            dist = plane.dist
          else
            normal = -plane.normal
            dist = -plane.dist
          end

          # SV_RecursiveHullCheck (world.c): back the impact point up by
          # 0.1 fractions while it still sits in solid ("shouldn't really
          # happen, but does occasionally" - float precision in the hulls).
          while point_contents(clipnodes, planes, root, mid) == CONTENTS_SOLID
            frac -= 0.1
            break if frac.negative?

            midf = p1f + (p2f - p1f) * frac
            mid = Math::Vec3.new(
              p1.x + frac * (p2.x - p1.x),
              p1.y + frac * (p2.y - p1.y),
              p1.z + frac * (p2.z - p1.z)
            )
          end

          result[:fraction] = midf
          result[:plane_normal] = normal
          result[:plane_dist] = dist
        end
      end

      private_class_method def self.plane_distance(plane, point)
        case plane.type
        when 0 then point.x - plane.dist
        when 1 then point.y - plane.dist
        when 2 then point.z - plane.dist
        else point.dot(plane.normal) - plane.dist
        end
      end

      private_class_method def self.box_plane(type:, dist:)
        normal = case type
                 when 0 then Math::Vec3.new(1.0, 0.0, 0.0)
                 when 1 then Math::Vec3.new(0.0, 1.0, 0.0)
                 else Math::Vec3.new(0.0, 0.0, 1.0)
                 end
        Quake::Bsp::Plane.new(normal: normal, dist: dist, type: type)
      end
    end
  end
end
