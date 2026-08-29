# frozen_string_literal: true

require_relative "types"

module Quake
  module Progs
    # Parsed progs.dat image: statements, defs, functions, the string blob and
    # the initial global block. Immutable once loaded -- the VM copies the
    # globals so a program can be re-instantiated for a new level.
    class Program
      HEADER_FIELDS = 15
      HEADER_SIZE = HEADER_FIELDS * 4

      attr_reader :version, :crc, :statements, :statement_words,
                  :globaldefs, :fielddefs, :functions, :entityfields,
                  :initial_globals, :global_types, :strings

      def initialize(data)
        @data = data.b
        parse_header
        parse_strings
        parse_statements
        @globaldefs = parse_defs(@ofs_globaldefs, @num_globaldefs, :global)
        @fielddefs = parse_defs(@ofs_fielddefs, @num_fielddefs, :field)
        parse_functions
        build_indexes
        parse_globals
        @string_cache = {}
      end

      # Strings are NUL-terminated slices of the string blob addressed by byte
      # offset. Negative offsets are runtime strings owned by the VM.
      def string(offset)
        return "" if offset.nil? || offset <= 0

        @string_cache[offset] ||= @strings.unpack1("@#{offset}Z*") || ""
      end

      def function(name)
        index = @function_index[name]
        index && @functions[index]
      end

      def function_index(name)
        @function_index[name]
      end

      def function_named?(name)
        @function_index.key?(name)
      end

      def global_def(name)
        @globaldef_index[name]
      end

      def global_offset(name)
        def_entry = @globaldef_index[name]
        def_entry&.ofs
      end

      def field(name)
        @fielddef_index[name]
      end

      def field_offset(name)
        def_entry = @fielddef_index[name]
        def_entry&.ofs
      end

      def field_names
        @fielddef_index.keys
      end

      private

      def parse_header
        header = @data.unpack("l<#{HEADER_FIELDS}")
        @version, @crc,
          @ofs_statements, @num_statements,
          @ofs_globaldefs, @num_globaldefs,
          @ofs_fielddefs, @num_fielddefs,
          @ofs_functions, @num_functions,
          @ofs_strings, @num_strings,
          @ofs_globals, @num_globals,
          @entityfields = header

        raise Error, "progs.dat version #{@version}, expected #{PROG_VERSION}" if @version != PROG_VERSION
        raise Error, "progs.dat crc #{@crc}, expected #{PROGHEADER_CRC}" if @crc != PROGHEADER_CRC
      end

      def parse_strings
        @strings = @data[@ofs_strings, @num_strings]
      end

      def parse_statements
        raw = @data.unpack("@#{@ofs_statements}S<#{@num_statements * 4}")
        # op is unsigned, a/b/c are signed shorts (goto/if use relative jumps).
        @statement_words = raw
        1.step(raw.length - 1) do |i|
          next if (i % 4).zero?

          raw[i] -= 0x10000 if raw[i] >= 0x8000
        end
        @statements = Array.new(@num_statements) do |i|
          base = i * 4
          Statement.new(op: raw[base], a: raw[base + 1], b: raw[base + 2], c: raw[base + 3])
        end
      end

      def parse_defs(offset, count, kind)
        Array.new(count) do |i|
          type, ofs, name_ofs = @data.unpack("@#{offset + (i * DEF_SIZE)}S<S<l<")
          if kind == :field && (type & DEF_SAVEGLOBAL) != 0
            raise Error, "PR_LoadProgs: pr_fielddefs[i].type & DEF_SAVEGLOBAL"
          end
          Def.new(type: type & TYPE_MASK, ofs: ofs, name: string_at(name_ofs),
                  save_global: (type & DEF_SAVEGLOBAL) != 0)
        end
      end

      def parse_functions
        @functions = Array.new(@num_functions) do |i|
          base = @ofs_functions + (i * FUNCTION_SIZE)
          first, parm_start, locals, profile, name_ofs, file_ofs, numparms =
            @data.unpack("@#{base}l<7")
          parm_size = @data.unpack("@#{base + 28}C8")
          Function.new(first_statement: first, parm_start: parm_start, locals: locals,
                       profile: profile, name: string_at(name_ofs), file: string_at(file_ofs),
                       numparms: numparms, parm_size: parm_size)
        end
      end

      def build_indexes
        @function_index = {}
        @functions.each_with_index { |fn, i| @function_index[fn.name] ||= i }
        @globaldef_index = {}
        @globaldefs.each { |d| @globaldef_index[d.name] ||= d unless d.name.empty? }
        @fielddef_index = {}
        @fielddefs.each { |d| @fielddef_index[d.name] ||= d unless d.name.empty? }
      end

      # QuakeC globals are a C union of float/int per 4-byte word. Ruby has no
      # reinterpreting array, so each word is decoded once using the type the
      # compiler recorded for it; untyped words are locals and temporaries that
      # are always written before they are read.
      def parse_globals
        floats = @data.unpack("@#{@ofs_globals}e#{@num_globals}")
        ints = @data.unpack("@#{@ofs_globals}l<#{@num_globals}")
        @global_types = Array.new(@num_globals)
        @globaldefs.each do |d|
          span = d.type == EV_VECTOR ? 3 : 1
          span.times do |k|
            ofs = d.ofs + k
            next if ofs >= @num_globals

            @global_types[ofs] ||= d.type == EV_VECTOR ? EV_FLOAT : d.type
          end
        end
        @initial_globals = Array.new(@num_globals) do |i|
          integral?(@global_types[i]) ? ints[i] : floats[i]
        end
        @initial_globals.freeze
      end

      def integral?(type)
        case type
        when EV_STRING, EV_ENTITY, EV_FIELD, EV_FUNCTION, EV_POINTER then true
        else false
        end
      end

      def string_at(offset)
        return "" if offset.nil? || offset.negative?

        @strings.unpack1("@#{offset}Z*") || ""
      end
    end
  end
end
