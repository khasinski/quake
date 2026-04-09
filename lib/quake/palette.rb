# frozen_string_literal: true

module Quake
  class Palette
    SIZE = 256

    def initialize(data)
      raise "Palette data must be 768 bytes, got #{data.bytesize}" unless data.bytesize == 768
      @rgb = Array.new(SIZE)
      SIZE.times do |i|
        r, g, b = data[i * 3, 3].unpack("C3")
        @rgb[i] = [r, g, b]
      end
    end

    def rgb(index)
      @rgb[index]
    end

    # Convert an array of 8-bit indexed pixels to RGBA bytes
    # Last palette entry (255) is typically transparent
    def indexed_to_rgba(pixels, transparent_index: 255)
      rgba = String.new(capacity: pixels.bytesize * 4)
      pixels.each_byte do |idx|
        r, g, b = @rgb[idx]
        a = (idx == transparent_index) ? 0 : 255
        rgba << r << g << b << a
      end
      rgba
    end
  end
end
