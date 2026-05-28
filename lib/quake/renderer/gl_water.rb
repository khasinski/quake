# frozen_string_literal: true

require "opengl"
require_relative "gl_warp_subdivision"

module Quake
  module Renderer
    # Renders turbulent water/lava/slime surfaces with sine-wave warping.
    # Quake liquid textures have names starting with '*'.
    class GLWater
      include GLWarpSubdivision

      TURBSCALE = 256.0 / (2.0 * ::Math::PI) # ~40.74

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

    end
  end
end
