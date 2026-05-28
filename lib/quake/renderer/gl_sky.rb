# frozen_string_literal: true

require "opengl"
require_relative "gl_warp_subdivision"

module Quake
  module Renderer
    # Renders Quake sky using the two-layer scrolling technique.
    # Sky textures are 256x128, split into:
    #   - Left half (128x128): solid background layer
    #   - Right half (128x128): alpha foreground layer (index 0 = transparent)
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

        transparent_rgb = average_rgb(solid_pixels)
        @solid_tex = upload_texture(solid_pixels, half_w, h, transparent: false)
        @alpha_tex = upload_texture(alpha_pixels, half_w, h, transparent: true, transparent_rgb: transparent_rgb)
      end

      def average_rgb(pixels)
        r = g = b = 0
        pixels.each_byte do |idx|
          pr, pg, pb = @palette.rgb(idx)
          r += pr
          g += pg
          b += pb
        end

        count = pixels.bytesize
        [r / count, g / count, b / count]
      end

      def upload_texture(pixels, width, height, transparent:, transparent_rgb: nil)
        rgba = String.new(capacity: width * height * 4)
        pixels.each_byte do |idx|
          is_transparent = transparent && idx == 0
          r, g, b = is_transparent ? transparent_rgb : @palette.rgb(idx)
          a = is_transparent ? 0 : 255
          rgba << r << g << b << a
        end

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
