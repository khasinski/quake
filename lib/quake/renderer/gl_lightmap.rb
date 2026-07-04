# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    # Computes and uploads lightmaps for BSP faces.
    # Each face's lightmap is a small texture (typically 4x4 to 18x18)
    # derived from the lighting lump. Lightmap UVs are computed from
    # the face's texture-space extents, quantized to a 16-unit grid.
    class GLLightmap
      LIGHTMAP_BLOCK_WIDTH  = 128
      LIGHTMAP_BLOCK_HEIGHT = 128
      MAX_LIGHTSTYLES = 64
      DEFAULT_LIGHTSTYLES = {
        0 => "m",
        1 => "mmnmmommommnonmmonqnmmo",
        2 => "abcdefghijklmnopqrstuvwxyzyxwvutsrqponmlkjihgfedcba",
        3 => "mmmmmaaaaammmmmaaaaaabcdefgabcdefg",
        4 => "mamamamamama",
        5 => "jklmnopqrstuvwxyzyxwvutsrqponmlkj",
        6 => "nmonqnmomnmomomno",
        7 => "mmmaaaabcdefgmmmmaaaammmaamm",
        8 => "mmmaaammmaaammmabcdefaaaammmmabcdefmmmaaaa",
        9 => "aaaaaaaazzzzzzzz",
        10 => "mmamammmmammamamaaamammma",
        11 => "abcdefghijklmnopqrrqponmlkjihgfedcba",
        63 => "a"
      }.freeze

      LightmapInfo = Data.define(:gl_texture, :block_index, :s_offset, :t_offset, :width, :height)

      attr_reader :face_lightmaps, :lightstyle_values # face_index -> LightmapInfo

      def initialize(level, palette, lightstyles: nil)
        @level = level
        @palette = palette
        @face_lightmaps = {}
        @block_textures = []    # GL texture ids for each block
        @block_allocated = []   # row allocation per block column
        @block_pixels = []      # RGBA pixel data per block
        @face_lightmap_faces = {}
        @uploaded = false
        @lightstyles = self.class.default_lightstyles
        Array(lightstyles).each_with_index { |map, style| @lightstyles[style] = map if map }
        animate_lightstyles(0.0)
      end

      def self.default_lightstyles
        Array.new(MAX_LIGHTSTYLES) { |style| DEFAULT_LIGHTSTYLES[style] }
      end

      def self.lightstyle_values_for(time, lightstyles)
        frame = (time.to_f * 10.0).to_i
        values = Array.new(MAX_LIGHTSTYLES, 256)
        MAX_LIGHTSTYLES.times do |style|
          map = lightstyles[style]
          next if map.nil? || map.empty?

          values[style] = (map.getbyte(frame % map.length) - "a".ord) * 22
        end
        values
      end

      def lightstyles=(lightstyles)
        Array(lightstyles).each_with_index { |map, style| @lightstyles[style] = map if style < MAX_LIGHTSTYLES }
      end

      def set_lightstyle(style, map)
        return if style.negative? || style >= MAX_LIGHTSTYLES

        @lightstyles[style] = map
      end

      def animate_lightstyles(time)
        @lightstyle_values = self.class.lightstyle_values_for(time, @lightstyles)
        @lightstyle_values
      end

      def update(time, lightstyles: nil, dynamic_lights: nil)
        self.lightstyles = lightstyles if lightstyles
        old_values = @lightstyle_values || Array.new(MAX_LIGHTSTYLES, 256)
        new_values = animate_lightstyles(time)
        changed_styles = (0...MAX_LIGHTSTYLES).select { |style| old_values[style] != new_values[style] }

        # R_MarkLights: faces touched by dynamic lights this frame, plus faces
        # lit last frame (which must be re-baked back to their static light).
        dlit_faces = mark_dynamic_faces(Array(dynamic_lights))
        previously_dlit = @dlit_faces || {}
        @dlit_faces = dlit_faces
        return false if changed_styles.empty? && dlit_faces.empty? && previously_dlit.empty?

        changed_blocks = {}
        @face_lightmap_faces.each do |face_index, face|
          lights = dlit_faces[face_index]
          needs_rebake = lights ||
                         previously_dlit.key?(face_index) ||
                         (!changed_styles.empty? && face_uses_styles?(face, changed_styles))
          next unless needs_rebake

          info = @face_lightmaps[face_index]
          next unless info

          write_face_lightmap(face, info, face_index: face_index, dlights: lights)
          changed_blocks[info.block_index] = true
        end
        upload_changed_blocks(changed_blocks.keys) if @uploaded
        !changed_blocks.empty?
      end

      def build_all
        animate_lightstyles(0.0) unless @lightstyle_values
        allocate_block

        @level.faces.each_with_index do |face, face_index|
          texinfo = @level.texinfo[face.texinfo_index]
          next if texinfo.nil?
          next if texinfo.flags & 1 != 0 # TEX_SPECIAL (sky/turb)
          # Faces with no samples (light_offset < 0) still get a lightmap: all
          # zeros renders them black, matching R_BuildLightMap. Only a missing
          # lighting lump means fullbright.
          next if @level.lighting.nil? || @level.lighting.empty?

          build_face_lightmap(face, face_index)
        end

        upload_blocks
        count = @face_lightmaps.size
        puts "Built #{count} lightmaps in #{@block_textures.size} blocks"
      end

      def bind(face_index)
        info = @face_lightmaps[face_index]
        return unless info
        GL.BindTexture(GL::TEXTURE_2D, info.gl_texture)
      end

      # Compute lightmap UVs for a vertex given the face's lightmap info.
      def lightmap_texcoords(face_index, vertex, texinfo)
        info = @face_lightmaps[face_index]
        return [0.0, 0.0] unless info

        # Compute texture-space coordinate
        s = vertex.dot(texinfo.s_vec) + texinfo.s_offset
        t = vertex.dot(texinfo.t_vec) + texinfo.t_offset

        # Convert to lightmap UV: subtract texture mins, scale by 1/16.
        # The half-luxel centering is applied once, as the +0.5 texel below
        # (C adds +8 texture units before the /16 -- same thing).
        extents = face_extents(face_index)
        return [0.0, 0.0] unless extents

        tex_mins_s, tex_mins_t, _, _ = extents

        ls = (s - tex_mins_s) / (info.width * 16.0)
        lt = (t - tex_mins_t) / (info.height * 16.0)

        # Map into atlas block coordinates
        atlas_s = (info.s_offset + ls * info.width + 0.5) / LIGHTMAP_BLOCK_WIDTH
        atlas_t = (info.t_offset + lt * info.height + 0.5) / LIGHTMAP_BLOCK_HEIGHT

        [atlas_s, atlas_t]
      end

      private

      def allocate_block
        @block_allocated << Array.new(LIGHTMAP_BLOCK_WIDTH, 0)
        @block_pixels << ("\0" * (LIGHTMAP_BLOCK_WIDTH * LIGHTMAP_BLOCK_HEIGHT * 4))
      end

      def find_space(width, height)
        @block_allocated.each_with_index do |allocated, block_idx|
          best_y = LIGHTMAP_BLOCK_HEIGHT

          # Simple first-fit allocation: scan columns
          x = 0
          while x <= LIGHTMAP_BLOCK_WIDTH - width
            max_y = 0
            fits = true
            width.times do |dx|
              if allocated[x + dx] + height > LIGHTMAP_BLOCK_HEIGHT
                # Skip ahead
                x = x + dx + 1
                fits = false
                break
              end
              max_y = allocated[x + dx] if allocated[x + dx] > max_y
            end
            next unless fits

            if max_y < best_y
              best_y = max_y
              best_x = x
            end
            x += 1
          end

          if best_y + height <= LIGHTMAP_BLOCK_HEIGHT
            # Mark columns as used
            width.times { |dx| allocated[best_x + dx] = best_y + height }
            return [block_idx, best_x, best_y]
          end
        end

        # No space in existing blocks, allocate a new one
        allocate_block
        block_idx = @block_allocated.size - 1
        allocated = @block_allocated[block_idx]
        width.times { |dx| allocated[dx] = height }
        [block_idx, 0, 0]
      end

      def calc_extents(face)
        texinfo = @level.texinfo[face.texinfo_index]
        return nil unless texinfo

        min_s = Float::INFINITY
        max_s = -Float::INFINITY
        min_t = Float::INFINITY
        max_t = -Float::INFINITY

        face.num_edges.times do |i|
          surfedge = @level.surfedges[face.first_edge + i]
          if surfedge >= 0
            edge = @level.edges[surfedge]
            v = @level.vertices[edge.v0]
          else
            edge = @level.edges[-surfedge]
            v = @level.vertices[edge.v1]
          end

          s = v.dot(texinfo.s_vec) + texinfo.s_offset
          t = v.dot(texinfo.t_vec) + texinfo.t_offset

          min_s = s if s < min_s
          max_s = s if s > max_s
          min_t = t if t < min_t
          max_t = t if t > max_t
        end

        tex_min_s = (min_s / 16.0).floor * 16
        tex_min_t = (min_t / 16.0).floor * 16
        extent_s = ((max_s / 16.0).ceil - (min_s / 16.0).floor) * 16
        extent_t = ((max_t / 16.0).ceil - (min_t / 16.0).floor) * 16

        [tex_min_s, tex_min_t, extent_s.to_i, extent_t.to_i]
      end

      def face_extents(face_index)
        @extents_cache ||= {}
        @extents_cache[face_index]
      end

      def build_face_lightmap(face, face_index)
        extents = calc_extents(face)
        return unless extents

        _tex_min_s, _tex_min_t, extent_s, extent_t = extents
        lm_width = (extent_s / 16) + 1
        lm_height = (extent_t / 16) + 1

        return if lm_width <= 0 || lm_height <= 0
        return if lm_width > 18 || lm_height > 18

        @extents_cache ||= {}
        @extents_cache[face_index] = extents

        block_idx, s_off, t_off = find_space(lm_width, lm_height)
        info = LightmapInfo.new(
          gl_texture: nil,
          block_index: block_idx,
          s_offset: s_off, t_offset: t_off,
          width: lm_width, height: lm_height
        )

        @face_lightmaps[face_index] = info
        @face_lightmap_faces[face_index] = face
        write_face_lightmap(face, info, face_index: face_index)
      end

      def write_face_lightmap(face, info, face_index: nil, dlights: nil)
        lm_size = info.width * info.height
        lighting = @level.lighting
        offset = face.light_offset
        blocklights = Array.new(lm_size, 0)

        if offset >= 0
          4.times do |style_idx|
            style = face.styles[style_idx]
            break if style == 255 # end of styles

            scale = @lightstyle_values.fetch(style, 256)
            lm_size.times do |j|
              byte = lighting.getbyte(offset + j)
              blocklights[j] += byte * scale if byte
            end
            offset += lm_size
          end
        end

        add_dynamic_lights(face, face_index, info, blocklights, dlights) if dlights && face_index

        pixels = @block_pixels[info.block_index]
        info.height.times do |row|
          info.width.times do |col|
            src_idx = row * info.width + col
            val = 255 - (blocklights[src_idx] >> 7).clamp(0, 255)

            dst_x = info.s_offset + col
            dst_y = info.t_offset + row
            dst_idx = (dst_y * LIGHTMAP_BLOCK_WIDTH + dst_x) * 4
            pixels.setbyte(dst_idx + 3, val)
          end
        end
      end

      # R_MarkLights: walk the BSP tree per light, collecting faces on nodes
      # the light sphere straddles. Returns face_index -> [lights].
      def mark_dynamic_faces(dlights)
        return {} if dlights.empty? || @level.nodes.empty? || @level.planes.empty?

        marked = {}
        dlights.each { |light| mark_light(light, 0, marked) }
        marked
      end

      def mark_light(light, node_index, marked)
        return if node_index.negative? # leaf

        node = @level.nodes[node_index]
        return unless node

        plane = @level.planes[node.plane_index]
        return unless plane

        radius = light.radius.to_f
        dist = light.origin.dot(plane.normal) - plane.dist
        return mark_light(light, node.children[0], marked) if dist > radius
        return mark_light(light, node.children[1], marked) if dist < -radius

        node.num_faces.times do |i|
          face_index = node.first_face + i
          (marked[face_index] ||= []) << light
        end

        mark_light(light, node.children[0], marked)
        mark_light(light, node.children[1], marked)
      end

      # R_AddDynamicLights: project each light onto the face plane and add
      # (rad - dist) * 256 per luxel inside the light's falloff.
      def add_dynamic_lights(face, face_index, info, blocklights, dlights)
        extents = @extents_cache&.[](face_index)
        return unless extents

        tex_mins_s, tex_mins_t, = extents
        texinfo = @level.texinfo[face.texinfo_index]
        plane = @level.planes[face.plane_index]
        return unless texinfo && plane

        smax = info.width
        tmax = info.height

        dlights.each do |light|
          rad = light.radius.to_f
          dist = light.origin.dot(plane.normal) - plane.dist
          rad -= dist.abs
          minlight = light.minlight.to_f
          next if rad < minlight

          minlight = rad - minlight
          impact = light.origin - plane.normal * dist
          local_s = impact.dot(texinfo.s_vec) + texinfo.s_offset - tex_mins_s
          local_t = impact.dot(texinfo.t_vec) + texinfo.t_offset - tex_mins_t

          tmax.times do |t|
            td = (local_t - t * 16).abs
            smax.times do |s|
              sd = (local_s - s * 16).abs
              d = sd > td ? sd + td / 2 : td + sd / 2
              blocklights[t * smax + s] += ((rad - d) * 256).to_i if d < minlight
            end
          end
        end
      end

      def face_uses_styles?(face, changed_styles)
        face.styles.any? { |style| style != 255 && changed_styles.include?(style) }
      end

      def upload_changed_blocks(block_indices)
        block_indices.each do |block_index|
          info = @face_lightmaps.values.find { |face_info| face_info.block_index == block_index }
          next unless info&.gl_texture

          GL.BindTexture(GL::TEXTURE_2D, info.gl_texture)
          GL.TexSubImage2D(
            GL::TEXTURE_2D, 0, 0, 0,
            LIGHTMAP_BLOCK_WIDTH, LIGHTMAP_BLOCK_HEIGHT,
            GL::RGBA, GL::UNSIGNED_BYTE, @block_pixels[block_index]
          )
        end
      end

      def upload_blocks
        gl_ids = []
        @block_pixels.each_with_index do |pixels, idx|
          buf = "\0" * 4
          GL.GenTextures(1, buf)
          tex_id = buf.unpack1("V")
          gl_ids << tex_id

          GL.BindTexture(GL::TEXTURE_2D, tex_id)
          GL.TexImage2D(GL::TEXTURE_2D, 0, GL::RGBA,
                        LIGHTMAP_BLOCK_WIDTH, LIGHTMAP_BLOCK_HEIGHT, 0,
                        GL::RGBA, GL::UNSIGNED_BYTE, pixels)
          GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MIN_FILTER, GL::LINEAR)
          GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MAG_FILTER, GL::LINEAR)
          GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_S, GL::CLAMP_TO_EDGE)
          GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_T, GL::CLAMP_TO_EDGE)
        end

        # Update face lightmap infos with actual GL texture ids
        @face_lightmaps.each do |face_index, info|
          @face_lightmaps[face_index] = LightmapInfo.new(
            gl_texture: gl_ids[info.block_index],
            block_index: info.block_index,
            s_offset: info.s_offset, t_offset: info.t_offset,
            width: info.width, height: info.height
          )
        end
        @uploaded = true
      end
    end
  end
end
