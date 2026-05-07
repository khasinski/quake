# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    # Renders turbulent water/lava/slime surfaces with sine-wave warping.
    # Quake liquid textures have names starting with '*'.
    class GLWater
      TURBSCALE = 256.0 / (2.0 * ::Math::PI) # ~40.74

      SUBDIVIDE_SIZE = 64.0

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
        # Quake BSP stores liquid surfaces as front/back face pairs on the
        # same plane so the surface is visible from above and below. Without
        # culling both copies rasterize at the same depth, z-fight, and (with
        # alpha < 1) double-blend, producing flicker. Match TyrQuake:
        # glCullFace(GL_FRONT) with default CCW front face.
        GL.Enable(GL::CULL_FACE)
        GL.CullFace(GL::FRONT)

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

        GL.Disable(GL::CULL_FACE)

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
              # Raw dot product only, no offset (matches TyrQuake SubdividePolygon)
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

      # Subdivide polygon along axial 64-unit boundaries for smoother warp.
      # Matches TyrQuake's SubdividePolygon.
      def subdivide_polygon(verts)
        polys = [verts]

        3.times do |axis|
          next_polys = []
          polys.each do |poly|
            split_polygon_axis(poly, axis, next_polys)
          end
          polys = next_polys
        end

        polys
      end

      def split_polygon_axis(verts, axis, result)
        # Find bounds on this axis
        mins = Float::INFINITY
        maxs = -Float::INFINITY
        verts.each do |v|
          val = v.to_a[axis]
          mins = val if val < mins
          maxs = val if val > maxs
        end

        # If small enough, no split needed
        if maxs - mins <= SUBDIVIDE_SIZE
          result << verts
          return
        end

        # Find split plane (first 64-unit boundary)
        dist = ((mins + SUBDIVIDE_SIZE) / SUBDIVIDE_SIZE).floor * SUBDIVIDE_SIZE
        # Ensure we're actually splitting
        dist = mins + SUBDIVIDE_SIZE if dist <= mins

        front = []
        back = []

        verts.each_with_index do |v, i|
          v_next = verts[(i + 1) % verts.size]
          d1 = v.to_a[axis] - dist
          d2 = v_next.to_a[axis] - dist

          front << v if d1 >= 0
          back << v if d1 < 0

          # Edge crosses the split plane
          if (d1 >= 0) != (d2 >= 0)
            frac = d1 / (d1 - d2)
            mid = Quake::Math::Vec3.new(
              v.x + frac * (v_next.x - v.x),
              v.y + frac * (v_next.y - v.y),
              v.z + frac * (v_next.z - v.z)
            )
            front << mid
            back << mid
          end
        end

        split_polygon_axis(front, axis, result) if front.size >= 3
        split_polygon_axis(back, axis, result) if back.size >= 3
      end
    end
  end
end
