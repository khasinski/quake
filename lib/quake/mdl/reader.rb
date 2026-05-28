# frozen_string_literal: true

module Quake
  module Mdl
    # Parses Quake MDL (alias model) files.
    # Binary format: 76-byte header, skins, texcoords, triangles, frames.
    # Vertices are stored as 3 compressed bytes decompressed via scale/origin.
    class Reader
      IDPOLYHEADER = 0x4F504449 # "IDPO" in little-endian
      MDL_VERSION = 6
      MAX_LBM_HEIGHT = 480
      MAXALIASVERTS = 2000
      ALIAS_BASE_SIZE_RATIO = 1.0 / 11.0

      def initialize(data)
        @data = data
        @pos = 0
      end

      def parse
        header = read_header
        validate_header!(header)
        skins, skin_intervals = read_skins(header)
        stverts = read_stverts(header[:numverts])
        triangles = read_triangles(header[:numtris])
        frames = read_frames(header[:numframes], header[:numverts])

        Model.new(
          scale: header[:scale],
          scale_origin: header[:scale_origin],
          bounding_radius: header[:boundingradius],
          eye_position: header[:eyeposition],
          skin_width: header[:skinwidth],
          skin_height: header[:skinheight],
          skins: skins,
          skin_intervals: skin_intervals,
          stverts: stverts,
          triangles: triangles,
          frames: frames,
          flags: header[:flags],
          sync_type: header[:synctype],
          size: header[:size] * ALIAS_BASE_SIZE_RATIO,
          mins: Math::Vec3.new(-16.0, -16.0, -16.0),
          maxs: Math::Vec3.new(16.0, 16.0, 16.0)
        )
      end

      private

      def read_header
        ident, version = read_fmt("VV")
        raise "Not an MDL file (ident=0x#{ident.to_s(16)})" unless ident == IDPOLYHEADER
        unless version == MDL_VERSION
          raise "Mod_LoadAliasModel: wrong version number (#{version} should be #{MDL_VERSION})"
        end

        sx, sy, sz = read_fmt("eee")
        ox, oy, oz = read_fmt("eee")
        boundingradius = read_fmt("e").first
        ex, ey, ez = read_fmt("eee")
        numskins, skinwidth, skinheight = read_fmt("VVV")
        numverts, numtris, numframes = read_fmt("VVV")
        synctype, flags = read_fmt("VV")
        size = read_fmt("e").first

        {
          scale: Math::Vec3.new(sx, sy, sz),
          scale_origin: Math::Vec3.new(ox, oy, oz),
          boundingradius: boundingradius,
          eyeposition: Math::Vec3.new(ex, ey, ez),
          numskins: numskins,
          skinwidth: skinwidth,
          skinheight: skinheight,
          numverts: numverts,
          numtris: numtris,
          numframes: numframes,
          synctype: synctype,
          flags: flags,
          size: size
        }
      end

      def validate_header!(header)
        if header[:skinheight] > MAX_LBM_HEIGHT
          raise "model has a skin taller than #{MAX_LBM_HEIGHT}"
        end

        raise "model has no vertices" if header[:numverts] <= 0

        if header[:numverts] > MAXALIASVERTS
          raise "model has too many vertices"
        end

        raise "model has no triangles" if header[:numtris] <= 0

        if (header[:skinwidth] & 0x03) != 0
          raise "Mod_LoadAliasModel: skinwidth not multiple of 4"
        end

        if header[:numskins] < 1
          raise "Mod_LoadAliasModel: Invalid # of skins: #{header[:numskins]}"
        end

        if header[:numframes] < 1
          raise "Mod_LoadAliasModel: Invalid # of frames: #{header[:numframes]}"
        end
      end

      def read_skins(header)
        skins = []
        skin_intervals = []
        skin_size = header[:skinwidth] * header[:skinheight]

        header[:numskins].times do
          skin_type = read_fmt("V").first

          if skin_type == 0 # ALIAS_SKIN_SINGLE
            pixels = @data[@pos, skin_size]
            @pos += skin_size
            skins << [flood_fill_skin(pixels, header[:skinwidth], header[:skinheight])]
            skin_intervals << nil
          else # ALIAS_SKIN_GROUP
            num_skins = read_fmt("V").first
            intervals = read_fmt("e" * num_skins)
            if intervals.any? { |interval| interval <= 0.0 }
              raise "Mod_LoadAliasSkinGroup: interval<=0"
            end
            group = []
            num_skins.times do
              pixels = @data[@pos, skin_size]
              @pos += skin_size
              group << flood_fill_skin(pixels, header[:skinwidth], header[:skinheight])
            end
            skins << group
            skin_intervals << intervals
          end
        end

        [skins, skin_intervals]
      end

      def flood_fill_skin(pixels, skinwidth, skinheight)
        fillcolor = pixels.getbyte(0)
        filledcolor = 0
        return pixels if fillcolor == filledcolor || fillcolor == 255

        skin = pixels.dup
        fifo = [[0, 0]]
        outpt = 0

        while outpt < fifo.size
          x, y = fifo[outpt]
          outpt += 1
          fdc = filledcolor
          offset = x + skinwidth * y

          [[-1, 0], [1, 0], [0, -1], [0, 1]].each do |dx, dy|
            nx = x + dx
            ny = y + dy
            next if nx.negative? || nx >= skinwidth || ny.negative? || ny >= skinheight

            neighbor = nx + skinwidth * ny
            color = skin.getbyte(neighbor)
            if color == fillcolor
              skin.setbyte(neighbor, 255)
              fifo << [nx, ny]
            elsif color != 255
              fdc = color
            end
          end

          skin.setbyte(offset, fdc)
        end

        skin
      end

      def read_stverts(count)
        count.times.map do
          on_seam, s, t = read_fmt("l<l<l<")
          STVert.new(on_seam: on_seam, s: s, t: t)
        end
      end

      def read_triangles(count)
        count.times.map do
          faces_front, v0, v1, v2 = read_fmt("l<l<l<l<")
          Triangle.new(faces_front: faces_front, vertex_indices: [v0, v1, v2])
        end
      end

      def read_frames(count, numverts)
        count.times.map do
          frame_type = read_fmt("V").first

          if frame_type == 0 # ALIAS_SINGLE
            read_single_frame(numverts)
          else # ALIAS_GROUP
            read_frame_group(numverts)
          end
        end
      end

      def read_single_frame(numverts)
        bbox_min = read_trivertx
        bbox_max = read_trivertx
        name = @data[@pos, 16].unpack1("Z16")
        @pos += 16

        vertices = numverts.times.map { read_trivertx }

        Frame.new(name: name, vertices: vertices,
                  bbox_min: bbox_min, bbox_max: bbox_max)
      end

      def read_frame_group(numverts)
        num_frames = read_fmt("V").first
        _bbox_min = read_trivertx
        _bbox_max = read_trivertx

        intervals = read_fmt("e" * num_frames)
        if intervals.any? { |interval| interval <= 0.0 }
          raise "Mod_LoadAliasGroup: interval<=0"
        end

        frames = num_frames.times.map do
          read_single_frame(numverts)
        end

        FrameGroup.new(frames: frames, intervals: intervals)
      end

      def read_trivertx
        x, y, z, n = @data[@pos, 4].unpack("CCCC")
        @pos += 4
        Vertex.new(x: x, y: y, z: z, normal_index: n)
      end

      def read_fmt(fmt)
        # Calculate size by counting format characters
        size = 0
        fmt.each_char do |c|
          case c
          when "e", "E", "V", "N" then size += 4
          when "v", "n", "S", "s" then size += 2
          when "C", "c" then size += 1
          when "l", "L" then size += 4
          when "<", ">" then next # endian modifiers
          end
        end
        values = @data[@pos, size].unpack(fmt)
        @pos += size
        values
      end
    end
  end
end
