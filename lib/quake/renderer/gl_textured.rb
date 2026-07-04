# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    class GLTextured
      TEX_SPECIAL = 1

      def initialize(level, texture_manager, lightmap: nil, sky: nil, water: nil)
        @level = level
        @texture_manager = texture_manager
        @lightmap = lightmap
        @sky = sky
        @water = water
        @last_leaf = -1
        @visible_surface_cache = nil
        @time = 0.0

        # Precompute ALL surfaces grouped by texture (for non-VIS fallback
        # and as source data for VIS filtering)
        @all_surfaces_by_texture = precompute_surfaces
        @face_to_surface = build_face_index

        puts "Precomputed #{@all_surfaces_by_texture.values.sum(&:size)} surfaces across #{@all_surfaces_by_texture.size} textures"
      end

      def render(camera, aspect, time: @time || 0.0)
        @time = time.to_f

        GL.Clear(GL::COLOR_BUFFER_BIT | GL::DEPTH_BUFFER_BIT)

        camera.apply_projection_gl(aspect)
        camera.apply_gl

        # 3D scene culls front faces (Quake winding); 2D passes disable this
        GL.Enable(GL::CULL_FACE)

        # Determine visible surfaces via PVS
        surfaces_by_texture = visible_surfaces(camera)

        # Render opaque world geometry
        GL.Enable(GL::TEXTURE_2D)

        if @lightmap
          render_with_lightmaps(surfaces_by_texture)
        else
          render_without_lightmaps(surfaces_by_texture)
        end

        # PVS-cull keeps distant outdoor sky polys out, and TEXTURE_2D must
        # stay enabled or sky polys render as untextured white shapes.
        @sky&.render(camera, visible_face_set: @last_visible_face_set)

        GL.Disable(GL::TEXTURE_2D)
      end

      # Water is drawn after entities/viewmodel like R_DrawWaterSurfaces so
      # translucent water blends over everything behind it.
      # GLQuake's default r_wateralpha is 1.0.
      def render_water(alpha: 1.0)
        return unless @water

        GL.Enable(GL::TEXTURE_2D)
        @water.render(alpha: alpha)
        GL.Disable(GL::TEXTURE_2D)
      end

      def update(dt)
        @sky&.update(dt)
        @water&.update(dt)
      end

      private

      def visible_surfaces(camera)
        leaf_index = Bsp::Vis.point_in_leaf(@level, camera.position)
        if leaf_index != @last_leaf
          @last_leaf = leaf_index
          @visible_surface_cache = compute_visible_surfaces(leaf_index)
        end
        @visible_surface_cache || @all_surfaces_by_texture
      end

      def compute_visible_surfaces(leaf_index)
        visible_face_set = Bsp::Vis.visible_faces(@level, leaf_index)
        # Stash so the sky pass can cull against the same set.
        @last_visible_face_set = visible_face_set

        filtered = Hash.new { |h, k| h[k] = [] }

        visible_face_set.each do |face_idx|
          entry = @face_to_surface[face_idx]
          next unless entry

          miptex_index, surf_data = entry
          filtered[miptex_index] << surf_data
        end

        filtered
      end

      def render_without_lightmaps(surfaces_by_texture)
        GL.Color3f(1.0, 1.0, 1.0)

        surfaces_by_texture.each do |miptex_index, surfaces|
          @texture_manager.bind(miptex_index, time: (@time || 0.0).to_f)
          fence = @texture_manager.fence?(miptex_index)
          enable_fence_alpha_test if fence

          surfaces.each do |surf|
            GL.Begin(GL::TRIANGLE_FAN)
            surf[:vertices].each_with_index do |v, i|
              u, t = surf[:texcoords][i]
              GL.TexCoord2f(u, t)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end

          GL.Disable(GL::ALPHA_TEST) if fence
        end
      end

      def render_with_lightmaps(surfaces_by_texture)
        # Two-pass approach: diffuse modulated by lightmap
        # Pass 1: render diffuse texture
        GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::REPLACE)
        GL.Color3f(1.0, 1.0, 1.0)

        surfaces_by_texture.each do |miptex_index, surfaces|
          @texture_manager.bind(miptex_index, time: (@time || 0.0).to_f)
          fence = @texture_manager.fence?(miptex_index)
          enable_fence_alpha_test if fence

          surfaces.each do |surf|
            GL.Begin(GL::TRIANGLE_FAN)
            surf[:vertices].each_with_index do |v, i|
              u, t = surf[:texcoords][i]
              GL.TexCoord2f(u, t)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end

          GL.Disable(GL::ALPHA_TEST) if fence
        end

        # Pass 2: multiply lightmap on top
        GL.Enable(GL::BLEND)
        GL.BlendFunc(GL::SRC_ALPHA, GL::ONE_MINUS_SRC_ALPHA)
        GL.DepthMask(GL::FALSE)
        GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::REPLACE)

        last_lm_tex = -1
        surfaces_by_texture.each do |miptex_index, surfaces|
          # Fence holes carry no diffuse/depth from pass 1; the lightmap quad
          # would darken whatever shows through, so fences skip the light pass.
          next if @texture_manager.fence?(miptex_index)

          surfaces.each do |surf|
            face_idx = surf[:face_index]
            next unless face_idx && @lightmap.face_lightmaps[face_idx]

            lm_info = @lightmap.face_lightmaps[face_idx]
            if lm_info.gl_texture != last_lm_tex
              GL.BindTexture(GL::TEXTURE_2D, lm_info.gl_texture)
              last_lm_tex = lm_info.gl_texture
            end

            lm_coords = surf[:lm_texcoords] ||= begin
              texinfo = @level.texinfo[surf[:texinfo_index]]
              surf[:vertices].map { |v| @lightmap.lightmap_texcoords(face_idx, v, texinfo) }
            end
            GL.Begin(GL::TRIANGLE_FAN)
            surf[:vertices].each_with_index do |v, i|
              ls, lt = lm_coords[i]
              GL.TexCoord2f(ls, lt)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end
        end

        GL.DepthMask(GL::TRUE)
        GL.Disable(GL::BLEND)
        GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::MODULATE)
      end

      def precompute_surfaces
        grouped = Hash.new { |h, k| h[k] = [] }

        # Only render faces belonging to model 0 (the worldmodel).
        # Sub-model faces (doors, buttons, lifts) are rendered separately
        # by GLBrushModel with entity transforms applied.
        world = @level.models[0]
        world_first = world.first_face
        world_last = world_first + world.num_faces - 1

        @level.faces.each_with_index do |face, face_index|
          next if face_index < world_first || face_index > world_last

          texinfo = @level.texinfo[face.texinfo_index]
          next if texinfo.nil?
          next if texinfo.flags & TEX_SPECIAL != 0

          miptex_index = texinfo.miptex_index
          tex = @level.textures[miptex_index]
          next if tex.nil?
          # Skip sky and water (handled by dedicated renderers)
          next if tex.name.start_with?("sky")
          next if tex.name.start_with?("*")
          # Trigger volumes are invisible collision brushes
          next if tex.name == "trigger"
          next if tex.name == "clip"

          surf = Bsp::FaceVertices.extract_surface(@level, face)
          surf_data = {
            vertices: surf.vertices,
            texcoords: surf.texcoords,
            texinfo_index: surf.texinfo_index,
            face_index: face_index
          }
          grouped[miptex_index] << surf_data
        end

        grouped
      end

      def enable_fence_alpha_test
        GL.AlphaFunc(GL::GREATER, 0.666)
        GL.Enable(GL::ALPHA_TEST)
      end

      def build_face_index
        index = {}
        @all_surfaces_by_texture.each do |miptex_index, surfaces|
          surfaces.each do |surf_data|
            index[surf_data[:face_index]] = [miptex_index, surf_data]
          end
        end
        index
      end
    end
  end
end
