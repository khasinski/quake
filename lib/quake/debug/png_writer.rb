# frozen_string_literal: true

require "zlib"

module Quake
  module Debug
    # Minimal PNG encoder using zlib (no external dependencies).
    # Writes 8-bit RGB PNGs.
    module PngWriter
      SIGNATURE = "\x89PNG\r\n\x1a\n".b

      # Write an RGB PNG. rgb_data is W*H*3 bytes, top-to-bottom rows.
      def self.write(filename, width, height, rgb_data)
        File.binwrite(filename, encode(width, height, rgb_data))
      end

      def self.encode(width, height, rgb_data)
        bytes_per_row = width * 3

        # PNG requires a filter byte at the start of each row
        filtered = String.new(capacity: (bytes_per_row + 1) * height)
        height.times do |y|
          filtered << "\x00".b # filter type 0 = None
          filtered << rgb_data[y * bytes_per_row, bytes_per_row]
        end

        compressed = Zlib::Deflate.deflate(filtered)

        out = String.new(capacity: 64 + compressed.bytesize)
        out << SIGNATURE
        # IHDR: width, height, bit_depth, color_type, compression, filter, interlace
        ihdr = [width, height].pack("NN") + [8, 2, 0, 0, 0].pack("CCCCC")
        out << chunk("IHDR", ihdr)
        out << chunk("IDAT", compressed)
        out << chunk("IEND", "".b)
        out
      end

      # Build a PNG chunk: length, type, data, CRC
      def self.chunk(type, data)
        type_data = type.b + data.b
        crc = Zlib.crc32(type_data)
        [data.bytesize].pack("N") + type_data + [crc].pack("N")
      end

      # Flip RGB data vertically (glReadPixels returns bottom-up rows,
      # PNG expects top-down).
      def self.flip_rows(rgb_data, width, height)
        bytes_per_row = width * 3
        out = String.new(capacity: rgb_data.bytesize)
        (height - 1).downto(0) do |y|
          out << rgb_data[y * bytes_per_row, bytes_per_row]
        end
        out
      end
    end
  end
end
