# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    # Renders turbulent water/lava/slime surfaces with sine-wave warping.
    # Quake liquid textures have names starting with '*'.
    class GLWater
      TURBSCALE = 256.0 / (2.0 * ::Math::PI) # ~40.74

      SUBDIVIDE_SIZE = 128.0

      def initialize(level, texture_manager)
        @level = level
        @texture_manager = texture_manager
        @water_surfaces = []
        @time = 0.0

        # Precompute 256-entry sine table matching Quake's turbsin
        @turbsin = Array.new(256) do |i|
          (::Math.sin(i * 2.0 * ::Math::PI / 256.0) * 8.0)
        end

        precompute_water_surfaces
      end

      def update(dt)
        @time += dt
      end

      # Render water surfaces with turbulent sine-wave warp.
      # alpha: 1.0 = fully opaque (GLQuake default r_wateralpha).
      #        Values < 1.0 enable semi-transparent water.
      def render(alpha: 1.0)
        return if @water_surfaces.empty?

        GL.Enable(GL::TEXTURE_2D)

        if alpha < 1.0
          GL.Enable(GL::BLEND)
          GL.BlendFunc(GL::SRC_ALPHA, GL::ONE_MINUS_SRC_ALPHA)
          GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::MODULATE)
          GL.Color4f(1.0, 1.0, 1.0, alpha)
        else
          GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::REPLACE)
        end

        @water_surfaces.each do |ws|
          @texture_manager.bind(ws[:miptex_index])

          ws[:faces].each do |face_data|
            GL.Begin(GL::TRIANGLE_FAN)
            face_data[:verts].each_with_index do |v, i|
              os, ot = face_data[:texcoords][i]

              # Cross-modulated sine warp
              s = os + @turbsin[((ot * 0.125 + @time) * TURBSCALE).to_i & 255]
              s /= 64.0

              t = ot + @turbsin[((os * 0.125 + @time) * TURBSCALE).to_i & 255]
              t /= 64.0

              GL.TexCoord2f(s, t)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end
        end

        if alpha < 1.0
          GL.Disable(GL::BLEND)
          GL.Color4f(1.0, 1.0, 1.0, 1.0)
        end
        GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::MODULATE)
      end

      private

      def precompute_water_surfaces
        grouped = Hash.new { |h, k| h[k] = [] }

        @level.faces.each do |face|
          texinfo = @level.texinfo[face.texinfo_index]
          next if texinfo.nil?

          tex = @level.textures[texinfo.miptex_index]
          next if tex.nil?
          next unless tex.name.start_with?("*")

          # Extract vertices
          face_verts = []
          face.num_edges.times do |i|
            surfedge = @level.surfedges[face.first_edge + i]
            if surfedge >= 0
              edge = @level.edges[surfedge]
              face_verts << @level.vertices[edge.v0]
            else
              edge = @level.edges[-surfedge]
              face_verts << @level.vertices[edge.v1]
            end
          end

          # Subdivide into smaller polygons for smoother warp effect
          subdivided = subdivide_polygon(face_verts)

          subdivided.each do |poly_verts|
            texcoords = poly_verts.map do |v|
              # Raw dot product only, no offset (matches Quake SubdividePolygon)
              s = v.dot(texinfo.s_vec)
              t = v.dot(texinfo.t_vec)
              [s, t]
            end
            grouped[texinfo.miptex_index] << { verts: poly_verts, texcoords: texcoords }
          end
        end

        grouped.each do |miptex_index, faces|
          @water_surfaces << { miptex_index: miptex_index, faces: faces }
        end

        puts "Found #{@water_surfaces.sum { |ws| ws[:faces].size }} water surfaces"
      end

      # Subdivide polygon along axial gl_subdivide_size boundaries for smoother warp.
      # Matches Quake's SubdividePolygon.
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
