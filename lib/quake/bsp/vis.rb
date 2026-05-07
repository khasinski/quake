# frozen_string_literal: true

module Quake
  module Bsp
    # PVS (Potentially Visible Set) decompression and leaf lookup.
    # Each leaf stores a compressed bitvector indicating which other leaves
    # are visible from it. The compression is simple RLE: a zero byte is
    # followed by a count of zero bytes to insert.
    module Vis
      # Decompress the PVS for a leaf into an array of visible leaf indices.
      # visibility - raw visibility lump data (String)
      # vis_offset - byte offset into visibility data for this leaf
      # num_leafs  - total number of leafs in the level (excluding leaf 0)
      # Returns a Set of visible leaf indices (1-based, matching leafs array).
      def self.decompress_pvs(visibility, vis_offset, num_leafs)
        return all_visible(num_leafs) if vis_offset < 0 || visibility.nil? || visibility.empty?

        num_bytes = (num_leafs + 7) / 8
        pvs = String.new("\0" * num_bytes, encoding: Encoding::BINARY)

        src = vis_offset
        dst = 0

        while dst < num_bytes
          byte = visibility.getbyte(src)
          # Vis data ended before filling the bitvector. Remaining bytes
          # are already zero (no additional visible leaves), which is safe.
          break if byte.nil?
          src += 1

          if byte != 0
            pvs.setbyte(dst, byte)
            dst += 1
          else
            # RLE: next byte is count of zero bytes
            count = visibility.getbyte(src) || 0
            src += 1
            dst += count # pvs already zeroed
          end
        end

        # Convert bitvector to set of leaf indices
        visible = Set.new
        num_leafs.times do |i|
          byte_idx = i / 8
          bit_idx = i % 8
          if pvs.getbyte(byte_idx) & (1 << bit_idx) != 0
            visible << (i + 1) # leaf indices are 1-based (leaf 0 is the solid leaf)
          end
        end
        visible
      end

      # Find which leaf a point is in by walking the BSP node tree.
      def self.point_in_leaf(level, point)
        node_index = 0

        loop do
          node = level.nodes[node_index]
          plane = level.planes[node.plane_index]

          dist = point.dot(plane.normal) - plane.dist
          child = dist >= 0 ? node.children[0] : node.children[1]

          # Negative child index means leaf: ~child gives leaf index
          if child < 0
            return ~child
          else
            node_index = child
          end
        end
      end

      # Compute a "fat" PVS by unioning the PVS of every leaf within ~8 units
      # of the given point. Used near translucent water surfaces so the
      # underwater leaves (which standard PVS excludes from above-water
      # leaves) are included; without this the cave bed isn't drawn and
      # alpha-blended water shows the clear color through gaps.
      # Port of quakespasm SV_FatPVS / SV_AddToFatPVS.
      def self.fat_pvs(level, point)
        num_leafs = level.leafs.size - 1
        result = Set.new
        add_to_fat_pvs(level, point, 0, num_leafs, result)
        result
      end

      def self.add_to_fat_pvs(level, point, node_index, num_leafs, result)
        loop do
          if node_index < 0
            leaf_index = ~node_index
            return if leaf_index == 0 # skip the universal solid leaf
            leaf = level.leafs[leaf_index]
            return if leaf.nil?
            result.merge(decompress_pvs(level.visibility, leaf.vis_offset, num_leafs))
            return
          end

          node = level.nodes[node_index]
          plane = level.planes[node.plane_index]
          d = point.dot(plane.normal) - plane.dist

          if d > 8.0
            node_index = node.children[0]
          elsif d < -8.0
            node_index = node.children[1]
          else
            # Straddling the plane within the fat radius - descend both sides
            add_to_fat_pvs(level, point, node.children[0], num_leafs, result)
            node_index = node.children[1]
          end
        end
      end

      # True if any of the given leaf's marksurfaces is a turbulent (liquid)
      # surface. Quakespasm's "near water portal" check.
      def self.near_liquid_portal?(level, leaf)
        return false if leaf.nil?
        leaf.num_marksurfaces.times do |i|
          face_idx = level.marksurfaces[leaf.first_marksurface + i]
          face = level.faces[face_idx]
          next if face.nil?
          ti = level.texinfo[face.texinfo_index]
          next if ti.nil?
          tex = level.textures[ti.miptex_index]
          return true if tex && tex.name.start_with?("*")
        end
        false
      end

      # Precompute, for each liquid (turb) face, the two leaves it physically
      # separates (computed via BSP traversal of a point on either side of
      # the face's plane). The standard Quake VIS compiler treats water as
      # opaque, so above-water and underwater leaves never see each other in
      # the PVS. Marksurface lists are also unreliable here - many water
      # faces are marked in only one leaf - so we use geometry instead. We
      # use this index at runtime to "vis-through" water surfaces: when a
      # water face is in the visible set, also include the leaves on its
      # other side. Without this, translucent water alpha-blends against
      # the clear color where the cave bed should be.
      def self.liquid_face_to_leaves(level)
        @liquid_face_to_leaves_cache ||= {}
        cached = @liquid_face_to_leaves_cache[level.object_id]
        return cached if cached

        index = {}
        level.faces.each_with_index do |face, face_idx|
          next if face.nil?
          ti = level.texinfo[face.texinfo_index]
          next if ti.nil?
          tex = level.textures[ti.miptex_index]
          next unless tex && tex.name.start_with?("*")

          # Compute face center
          cx = cy = cz = 0.0
          n = face.num_edges
          n.times do |i|
            se = level.surfedges[face.first_edge + i]
            edge = level.edges[se.abs]
            v = se >= 0 ? level.vertices[edge.v0] : level.vertices[edge.v1]
            cx += v.x; cy += v.y; cz += v.z
          end
          cx /= n; cy /= n; cz /= n

          plane = level.planes[face.plane_index]
          # Step a small distance along + and - the plane normal, find the
          # leaf each point lands in.
          offsets = [1.0, -1.0]
          leaves = offsets.map do |o|
            pt = Math::Vec3.new(
              cx + plane.normal.x * o,
              cy + plane.normal.y * o,
              cz + plane.normal.z * o
            )
            point_in_leaf(level, pt)
          end.uniq.reject { |l| l == 0 } # skip solid leaf

          index[face_idx] = leaves
        end

        @liquid_face_to_leaves_cache[level.object_id] = index
        index
      end

      # Mark which faces are visible from the given leaf.
      # Returns a Set of face indices that should be rendered.
      def self.visible_faces(level, leaf_index, point: nil)
        leaf = level.leafs[leaf_index]
        return Set.new if leaf.nil?

        num_leafs = level.leafs.size - 1 # exclude leaf 0
        # Leaf 0 is the universal SOLID leaf and has no real PVS; its
        # vis_offset is unused but Quake BSPs sometimes store 0 here, which
        # would otherwise decompress garbage. Match TyrQuake Mod_LeafPVS:
        # treat the solid leaf as all-visible so a camera that ends up in
        # solid space (noclip, edge cases) still sees the world.
        visible_leafs = if leaf_index == 0
                          all_visible(num_leafs)
                        elsif point && near_liquid_portal?(level, leaf)
                          # Camera leaf touches a liquid surface. Use FatPVS
                          # so the underwater leaves are included and
                          # translucent water doesn't reveal void where the
                          # bed should be.
                          fat_pvs(level, point)
                        else
                          decompress_pvs(level.visibility, leaf.vis_offset, num_leafs)
                        end

        face_set = Set.new
        leafs_to_walk = visible_leafs.dup
        leafs_to_walk << leaf_index # also include current leaf

        # Vis-through water: any visible water face brings the leaves on its
        # other side into view too. Standard Quake PVS treats water as
        # opaque, so without this expansion translucent water from above
        # blends against void instead of the underwater cave bed.
        liquid_index = liquid_face_to_leaves(level)
        seen_leafs = Set.new
        worklist = leafs_to_walk.to_a

        while (li = worklist.shift)
          next unless seen_leafs.add?(li)
          vl = level.leafs[li]
          next if vl.nil?

          vl.num_marksurfaces.times do |i|
            face_idx = level.marksurfaces[vl.first_marksurface + i]
            face_set << face_idx

            # If this is a water face, queue the leaves on its other side.
            other_leaves = liquid_index[face_idx]
            next unless other_leaves
            other_leaves.each do |other_leaf|
              worklist << other_leaf unless seen_leafs.include?(other_leaf)
            end
          end
        end

        face_set
      end

      def self.all_visible(num_leafs)
        Set.new(1..num_leafs)
      end
    end
  end
end
