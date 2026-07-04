# frozen_string_literal: true

require "opengl"
require_relative "gl_warp_subdivision"

module Quake
  module Renderer
    # Renders Quake sky using the two-layer scrolling technique.
    # Sky textures are 256x128, split into:
    #   - Right half (128x128): solid background layer
    #   - Left half (128x128): alpha foreground layer (index 0 = transparent)
    class GLSky
      include GLWarpSubdivision

      def initialize(level, palette, texture_manager)
        @level = level
        @palette = palette
        @texture_manager = texture_manager
        @sky_surfaces = []
        @solid_tex = nil
        @alpha_tex = nil
        @time = 0.0

        find_sky_texture
        precompute_sky_surfaces
      end

      def update(dt)
        @time += dt
      end

      def render(camera, visible_face_set: nil)
        return if @sky_surfaces.empty? || @solid_tex.nil?

        # Filter to PVS-visible sky surfaces only. Without this, distant
        # sky polys (e.g. the level's outdoor exit area) draw even when the
        # camera is enclosed in a cave - and underwater they alpha-blend
        # through translucent water as bright cloud shapes.
        visible_surfaces = if visible_face_set
                             @sky_surfaces.select { |s| visible_face_set.include?(s[:face_index]) }
                           else
                             @sky_surfaces
                           end
        return if visible_surfaces.empty?

        # Render solid background layer
        GL.BindTexture(GL::TEXTURE_2D, @solid_tex)
        speed_scale = @time * 8.0
        speed_scale -= speed_scale.floor & ~127

        visible_surfaces.each do |surf|
          GL.Begin(GL::TRIANGLE_FAN)
          surf[:vertices].each do |v|
            s, t = sky_texcoord(v, camera.position, speed_scale)
            GL.TexCoord2f(s, t)
            GL.Vertex3f(v.x, v.y, v.z)
          end
          GL.End
        end

        # Render alpha foreground layer with blending
        GL.Enable(GL::BLEND)
        GL.BlendFunc(GL::SRC_ALPHA, GL::ONE_MINUS_SRC_ALPHA)
        GL.BindTexture(GL::TEXTURE_2D, @alpha_tex)
        speed_scale2 = @time * 16.0
        speed_scale2 -= speed_scale2.floor & ~127

        visible_surfaces.each do |surf|
          GL.Begin(GL::TRIANGLE_FAN)
          surf[:vertices].each do |v|
            s, t = sky_texcoord(v, camera.position, speed_scale2)
            GL.TexCoord2f(s, t)
            GL.Vertex3f(v.x, v.y, v.z)
          end
          GL.End
        end

        GL.Disable(GL::BLEND)
      end

      private

      def sky_texcoord(vertex, origin, speed_scale)
        # Direction from camera to vertex
        dx = vertex.x - origin.x
        dy = vertex.y - origin.y
        dz = (vertex.z - origin.z) * 3.0 # flatten sphere

        len = ::Math.sqrt(dx * dx + dy * dy + dz * dz)
        len = 6.0 * 63.0 / len # 378 / len

        s = (speed_scale + dx * len) / 128.0
        t = (speed_scale + dy * len) / 128.0
        [s, t]
      end

      def find_sky_texture
        @level.textures.each_with_index do |tex, idx|
          next if tex.nil?
          next unless tex.name.start_with?("sky")

          # Split 256x128 texture into two 128x128 halves
          upload_sky_halves(tex)
          break
        end
      end

      def upload_sky_halves(miptex)
        w = miptex.width   # 256
        h = miptex.height  # 128
        half_w = w / 2     # 128

        # GLQuake uses the right half as the solid background layer.
        solid_pixels = String.new(capacity: half_w * h)
        h.times do |row|
          src_offset = row * w + half_w
          solid_pixels << miptex.pixels[src_offset, half_w]
        end

        # GLQuake uses the left half as the alpha foreground layer.
        alpha_pixels = String.new(capacity: half_w * h)
        h.times do |row|
          src_offset = row * w
          alpha_pixels << miptex.pixels[src_offset, half_w]
        end

        @solid_tex = upload_texture(solid_pixels, half_w, h, transparent: false)
        @alpha_tex = upload_texture(alpha_pixels, half_w, h, transparent: true)
      end

      # Ruby port of tyrquake's QPic32_AlphaFix (qpic.c). Gives each fully
      # transparent texel the average RGB of its non-transparent neighbours
      # (wrapping around at the texture edges) to avoid wrong-colored fringes
      # from GL_LINEAR blending. Alpha stays 0; texels with no non-transparent
      # neighbours keep RGB 0.
      def alpha_fix(rgba, width, height)
        height.times do |y|
          width.times do |x|
            current = y * width + x

            # Only modify completely transparent texels
            next unless rgba.getbyte(current * 4 + 3) == 0

            # Neighbour texel indexes are left to right:
            #   0 1 2
            #   3 * 4
            #   5 6 7
            neighbours = [
              current - width - 1, current - width, current - width + 1,
              current - 1, current + 1,
              current + width - 1, current + width, current + width + 1
            ]

            # Handle edge cases (wrap around)
            if x == 0
              neighbours[0] += width
              neighbours[3] += width
              neighbours[5] += width
            elsif x == width - 1
              neighbours[2] -= width
              neighbours[4] -= width
              neighbours[7] -= width
            end
            if y == 0
              neighbours[0] += width * height
              neighbours[1] += width * height
              neighbours[2] += width * height
            elsif y == height - 1
              neighbours[5] -= width * height
              neighbours[6] -= width * height
              neighbours[7] -= width * height
            end

            # Find the average colour of non-transparent neighbours
            r = g = b = count = 0
            neighbours.each do |n|
              next if rgba.getbyte(n * 4 + 3) == 0

              r += rgba.getbyte(n * 4)
              g += rgba.getbyte(n * 4 + 1)
              b += rgba.getbyte(n * 4 + 2)
              count += 1
            end

            # Skip if no non-transparent neighbours
            next if count == 0

            rgba.setbyte(current * 4, r / count)
            rgba.setbyte(current * 4 + 1, g / count)
            rgba.setbyte(current * 4 + 2, b / count)
          end
        end
      end

      def upload_texture(pixels, width, height, transparent:)
        rgba = String.new(capacity: width * height * 4)
        pixels.each_byte do |idx|
          if transparent && idx == 0
            rgba << 0 << 0 << 0 << 0
          else
            r, g, b = @palette.rgb(idx)
            rgba << r << g << b << 255
          end
        end
        alpha_fix(rgba, width, height) if transparent

        buf = "\0" * 4
        GL.GenTextures(1, buf)
        tex_id = buf.unpack1("V")

        GL.BindTexture(GL::TEXTURE_2D, tex_id)
        GL.TexImage2D(GL::TEXTURE_2D, 0, GL::RGBA, width, height, 0,
                      GL::RGBA, GL::UNSIGNED_BYTE, rgba)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MIN_FILTER, GL::LINEAR)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MAG_FILTER, GL::LINEAR)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_S, GL::REPEAT)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_T, GL::REPEAT)
        tex_id
      end

      def precompute_sky_surfaces
        @level.faces.each_with_index do |face, face_index|
          texinfo = @level.texinfo[face.texinfo_index]
          next if texinfo.nil?

          tex = @level.textures[texinfo.miptex_index]
          next if tex.nil?
          next unless tex.name.start_with?("sky")

          verts = Bsp::FaceVertices.extract(@level, face)
          subdivide_polygon(verts).each do |poly_verts|
            @sky_surfaces << { vertices: poly_verts, face_index: face_index }
          end
        end
        puts "Found #{@sky_surfaces.size} sky surfaces"
      end
    end
  end
end
