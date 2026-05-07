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

        # Precompute ALL surfaces grouped by texture (for non-VIS fallback
        # and as source data for VIS filtering)
        @all_surfaces_by_texture = precompute_surfaces
        @face_to_surface = build_face_index

        puts "Precomputed #{@all_surfaces_by_texture.values.sum(&:size)} surfaces across #{@all_surfaces_by_texture.size} textures"
      end

      def render(camera, aspect)
        GL.Clear(GL::COLOR_BUFFER_BIT | GL::DEPTH_BUFFER_BIT)

        camera.apply_projection_gl(aspect)
        camera.apply_gl

        # Determine visible surfaces via PVS
        surfaces_by_texture = visible_surfaces(camera)

        # Render opaque world geometry
        GL.Enable(GL::TEXTURE_2D)

        if @lightmap
          render_with_lightmaps(surfaces_by_texture)
        else
          render_without_lightmaps(surfaces_by_texture)
        end

        # Sky drawn before translucent water so translucent water can
        # alpha-blend over sky-tinted background. PVS-cull keeps distant
        # outdoor sky polys out, and TEXTURE_2D must stay enabled or sky
        # polys render as untextured white shapes.
        @sky&.render(camera, visible_face_set: @last_visible_face_set)

        # Translucent water last so it alpha-blends over everything else.
        @water&.render(alpha: 0.5)

        GL.Disable(GL::TEXTURE_2D)
      end

      def update(dt)
        @sky&.update(dt)
        @water&.update(dt)
      end

      private

      def visible_surfaces(camera)
        leaf_index = Bsp::Vis.point_in_leaf(@level, camera.position)
        leaf = @level.leafs[leaf_index]
        # FatPVS depends on point position, so recompute every frame when
        # the camera leaf touches a liquid surface. Otherwise the cheap
        # leaf-keyed cache is fine.
        near_liquid = Bsp::Vis.near_liquid_portal?(@level, leaf)

        if near_liquid
          compute_visible_surfaces(leaf_index, point: camera.position)
        else
          if leaf_index != @last_leaf
            @last_leaf = leaf_index
            @visible_surface_cache = compute_visible_surfaces(leaf_index)
          end
          @visible_surface_cache || @all_surfaces_by_texture
        end
      end

      def compute_visible_surfaces(leaf_index, point: nil)
        visible_face_set = Bsp::Vis.visible_faces(@level, leaf_index, point: point)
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
          @texture_manager.bind(miptex_index)

          surfaces.each do |surf|
            GL.Begin(GL::TRIANGLE_FAN)
            surf[:vertices].each_with_index do |v, i|
              u, t = surf[:texcoords][i]
              GL.TexCoord2f(u, t)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end
        end
      end

      def render_with_lightmaps(surfaces_by_texture)
        # Two-pass approach: diffuse modulated by lightmap
        # Pass 1: render diffuse texture
        GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::REPLACE)
        GL.Color3f(1.0, 1.0, 1.0)

        surfaces_by_texture.each do |miptex_index, surfaces|
          @texture_manager.bind(miptex_index)

          surfaces.each do |surf|
            GL.Begin(GL::TRIANGLE_FAN)
            surf[:vertices].each_with_index do |v, i|
              u, t = surf[:texcoords][i]
              GL.TexCoord2f(u, t)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end
        end

        # Pass 2: multiply lightmap on top
        GL.Enable(GL::BLEND)
        GL.BlendFunc(GL::ZERO, GL::SRC_COLOR) # dst = dst * src (multiply)
        GL.DepthFunc(GL::EQUAL) # only write where geometry already drawn
        GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::REPLACE)

        last_lm_tex = -1
        surfaces_by_texture.each do |_miptex_index, surfaces|
          surfaces.each do |surf|
            face_idx = surf[:face_index]
            next unless face_idx && @lightmap.face_lightmaps[face_idx]

            lm_info = @lightmap.face_lightmaps[face_idx]
            if lm_info.gl_texture != last_lm_tex
              GL.BindTexture(GL::TEXTURE_2D, lm_info.gl_texture)
              last_lm_tex = lm_info.gl_texture
            end

            texinfo = @level.texinfo[surf[:texinfo_index]]
            GL.Begin(GL::TRIANGLE_FAN)
            surf[:vertices].each_with_index do |v, i|
              ls, lt = @lightmap.lightmap_texcoords(face_idx, v, texinfo)
              GL.TexCoord2f(ls, lt)
              GL.Vertex3f(v.x, v.y, v.z)
            end
            GL.End
          end
        end

        GL.DepthFunc(GL::LESS)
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
