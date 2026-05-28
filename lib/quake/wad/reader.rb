# frozen_string_literal: true

module Quake
  module Wad
    # Reads WAD2 archives (Quake's texture/picture format).
    # Used primarily for gfx.wad which contains HUD graphics.
    class Reader
      MAGIC = "WAD2"

      Entry = Data.define(:name, :offset, :size, :type)

      # QPic: width(4) + height(4) + indexed pixels
      QPic = Data.define(:width, :height, :pixels)

      def initialize(data)
        @data = data
        @entries = {}
        parse_directory
      end

      def list
        @entries.keys
      end

      def read(name)
        entry = lump_info(name)
        @data[entry.offset, entry.size]
      end

      # Read a QPic (status bar graphic): 4-byte width, 4-byte height, pixels
      def read_qpic(name)
        entry = lump_info(name)

        raw = @data[entry.offset, entry.size]
        return nil unless raw && raw.bytesize >= 8

        width, height = raw[0, 8].unpack("VV")
        pixels = raw[8, width * height]
        QPic.new(width: width, height: height, pixels: pixels)
      end

      private

      def parse_directory
        magic = @data[0, 4]
        raise "Wad file doesn't have WAD2 id" unless magic == MAGIC

        return if @data.bytesize < 12

        numlumps, infotableofs = @data[4, 8].unpack("VV")

        numlumps.times do |i|
          offset = infotableofs + i * 32
          break if offset + 32 > @data.bytesize

          filepos, disksize, _size, type = @data[offset, 16].unpack("VVVC")
          _compression = @data[offset + 13].unpack1("C")
          name = cleanup_name(@data[offset + 16, 16].unpack1("Z16"))
          next if @entries.key?(name)

          @entries[name] = Entry.new(
            name: name, offset: filepos, size: disksize, type: type
          )
        end
      end

      def cleanup_name(name)
        name[0, 16].downcase
      end

      def lump_info(name)
        entry = @entries[cleanup_name(name)]
        raise "W_GetLumpinfo: #{name} not found" unless entry

        entry
      end
    end
  end
end
