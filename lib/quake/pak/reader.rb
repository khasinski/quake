# frozen_string_literal: true

module Quake
  module Pak
    Entry = Data.define(:name, :offset, :size)

    class Reader
      MAGIC = "PACK"
      HEADER_SIZE = 12
      DIR_ENTRY_SIZE = 64
      MAX_FILES_IN_PACK = 2048

      attr_reader :entries

      def initialize(path)
        @path = path
        @io = File.open(path, "rb")
        @entries = {}
        parse_header
      end

      def list
        @entries.keys
      end

      def read(name)
        entry = @entries[name]
        raise "File not found in PAK: #{name}" unless entry

        @io.seek(entry.offset)
        @io.read(entry.size)
      end

      def close
        @io.close
      end

      private

      def parse_header
        header = @io.read(HEADER_SIZE)
        magic, dirofs, dirlen = header.unpack("a4V2")
        raise "Not a PAK file: #{magic.inspect}" unless magic == MAGIC

        num_entries = dirlen / DIR_ENTRY_SIZE
        if num_entries > MAX_FILES_IN_PACK
          raise "#{@path} has #{num_entries} files"
        end
        @io.seek(dirofs)
        dir_data = @io.read(dirlen)

        num_entries.times do |i|
          offset = i * DIR_ENTRY_SIZE
          raw = dir_data[offset, DIR_ENTRY_SIZE]
          name, filepos, filelen = raw.unpack("Z56V2")
          next if @entries.key?(name)

          @entries[name] = Entry.new(name: name, offset: filepos, size: filelen)
        end
      end
    end
  end
end
