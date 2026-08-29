# frozen_string_literal: true

require "set"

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

      # Mark which faces are visible from the given leaf.
      # Returns a Set of face indices that should be rendered.
      def self.visible_faces(level, leaf_index)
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
                        else
                          decompress_pvs(level.visibility, leaf.vis_offset, num_leafs)
                        end

        face_set = Set.new
        visible_leafs.each do |li|
          vl = level.leafs[li]
          next if vl.nil?

          vl.num_marksurfaces.times do |i|
            face_idx = level.marksurfaces[vl.first_marksurface + i]
            face_set << face_idx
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
