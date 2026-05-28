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

      def bind(miptex_index)
        tex_id = @gl_textures[miptex_index]
        GL.BindTexture(GL::TEXTURE_2D, tex_id || 0)
      end

      private

      def upload_texture(miptex)
        rgba = @palette.indexed_to_rgba(miptex.pixels)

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
