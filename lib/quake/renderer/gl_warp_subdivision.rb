# frozen_string_literal: true

module Quake
  module Renderer
    module GLWarpSubdivision
      SUBDIVIDE_SIZE = 128.0

      private

      # Matches GLQuake's SubdividePolygon using default gl_subdivide_size.
      def subdivide_polygon(verts)
        result = []
        subdivide_polygon_recursive(verts, result)
        result
      end

      def subdivide_polygon_recursive(verts, result)
        3.times do |axis|
          mins, maxs = polygon_axis_bounds(verts, axis)
          mid = (mins + maxs) * 0.5
          mid = SUBDIVIDE_SIZE * (mid / SUBDIVIDE_SIZE + 0.5).floor
          next if maxs - mid < 8.0
          next if mid - mins < 8.0

          front, back = split_polygon_at_axis(verts, axis, mid)
          subdivide_polygon_recursive(front, result)
          subdivide_polygon_recursive(back, result)
          return
        end

        result << verts
      end

      def polygon_axis_bounds(verts, axis)
        mins = Float::INFINITY
        maxs = -Float::INFINITY
        verts.each do |v|
          val = v.to_a[axis]
          mins = val if val < mins
          maxs = val if val > maxs
        end
        [mins, maxs]
      end

      def split_polygon_at_axis(verts, axis, mid)
        front = []
        back = []
        distances = verts.map { |v| v.to_a[axis] - mid }

        verts.each_with_index do |v, i|
          v_next = verts[(i + 1) % verts.size]
          d1 = distances[i]
          d2 = distances[(i + 1) % verts.size]

          front << v if d1 >= 0.0
          back << v if d1 <= 0.0
          next if d1.zero? || d2.zero?
          next if d1.positive? == d2.positive?

          frac = d1 / (d1 - d2)
          mid_vertex = Quake::Math::Vec3.new(
            v.x + frac * (v_next.x - v.x),
            v.y + frac * (v_next.y - v.y),
            v.z + frac * (v_next.z - v.z)
          )
          front << mid_vertex
          back << mid_vertex
        end

        [front, back]
      end
    end
  end
end
