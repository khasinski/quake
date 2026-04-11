# frozen_string_literal: true

require "opengl"
require_relative "png_writer"

module Quake
  module Debug
    # Captures the current GL framebuffer to a PNG file via glReadPixels.
    module Screenshot
      # Read the current framebuffer as RGB bytes (bottom-up).
      def self.capture(width, height)
        buf = ("\x00".b * (width * height * 3))
        GL.PixelStorei(GL::PACK_ALIGNMENT, 1)
        GL.ReadPixels(0, 0, width, height, GL::RGB, GL::UNSIGNED_BYTE, buf)
        buf
      end

      # Save the current framebuffer as a PNG file.
      def self.save(filename, width, height)
        raw = capture(width, height)
        flipped = PngWriter.flip_rows(raw, width, height)
        PngWriter.write(filename, width, height, flipped)
      end
    end
  end
end
