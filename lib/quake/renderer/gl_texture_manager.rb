# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    class GLTextureManager
      TEX_SPECIAL = 1

      attr_reader :gl_textures

      def initialize(level, palette)
        @level = level
        @palette = palette
        @gl_textures = {} # miptex_index -> GL texture id
      end

      def upload_all
        @level.textures.each_with_index do |miptex, index|
          next if miptex.nil? || miptex.pixels.nil?
          @gl_textures[index] = upload_texture(miptex)
        end
        puts "Uploaded #{@gl_textures.size} textures to GL"
      end

      def bind(miptex_index, time: 0.0, alternate: false)
        tex_id = @gl_textures[animated_miptex_index(miptex_index, time: time, alternate: alternate)]
        GL.BindTexture(GL::TEXTURE_2D, tex_id || 0)
      end

      # Fence/grate textures ('{' prefix) have palette index 255 cut out
      # and are drawn with alpha test (Quakespasm SURF_DRAWFENCE).
      def fence?(miptex_index)
        @level&.textures&.[](miptex_index)&.name&.start_with?("{") || false
      end

      private

      def animated_miptex_index(miptex_index, time:, alternate:)
        base_index = miptex_index
        base = @level&.textures&.[](base_index)
        return base_index unless base

        if alternate && base.alternate_anims
          base_index = base.alternate_anims
          base = @level.textures[base_index]
          return miptex_index unless base
        end

        return base_index if base.anim_total.to_i.zero?

        relative = (time.to_f * 10).to_i % base.anim_total
        count = 0
        while base.anim_min > relative || base.anim_max <= relative
          base_index = base.anim_next
          raise "R_TextureAnimation: broken cycle" if base_index.nil?

          base = @level.textures[base_index]
          raise "R_TextureAnimation: broken cycle" unless base
          raise "R_TextureAnimation: infinite cycle" if (count += 1) > 100
        end

        base_index
      end

      def upload_texture(miptex)
        transparent = miptex.name.start_with?("{") ? 255 : nil
        rgba = @palette.indexed_to_rgba(miptex.pixels, transparent_index: transparent)

        buf = "\0" * 4
        GL.GenTextures(1, buf)
        tex_id = buf.unpack1("V")

        GL.BindTexture(GL::TEXTURE_2D, tex_id)
        GL.TexImage2D(GL::TEXTURE_2D, 0, GL::RGBA,
                      miptex.width, miptex.height, 0,
                      GL::RGBA, GL::UNSIGNED_BYTE, rgba)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_S, GL::REPEAT)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_WRAP_T, GL::REPEAT)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MIN_FILTER, GL::LINEAR_MIPMAP_NEAREST)
        GL.TexParameteri(GL::TEXTURE_2D, GL::TEXTURE_MAG_FILTER, GL::LINEAR)
        GL.GenerateMipmap(GL::TEXTURE_2D)

        tex_id
      end
    end
  end
end
