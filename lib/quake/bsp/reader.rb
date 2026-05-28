# frozen_string_literal: true

module Quake
  module Bsp
    class Reader
      BSP_VERSION = 29

      LUMP_ENTITIES     = 0
      LUMP_PLANES       = 1
      LUMP_TEXTURES     = 2
      LUMP_VERTICES     = 3
      LUMP_VISIBILITY   = 4
      LUMP_NODES        = 5
      LUMP_TEXINFO      = 6
      LUMP_FACES        = 7
      LUMP_LIGHTING     = 8
      LUMP_CLIPNODES    = 9
      LUMP_LEAFS        = 10
      LUMP_MARKSURFACES = 11
      LUMP_EDGES        = 12
      LUMP_SURFEDGES    = 13
      LUMP_MODELS       = 14

      NUM_LUMPS = 15

      def initialize(data)
        @data = data
        @lumps = []
      end

      def parse
        parse_header
        @textures = parse_textures
        vertices = parse_vertices
        edges = parse_edges
        faces = parse_faces
        surfedges = parse_surfedges
        planes = parse_planes
        nodes = parse_nodes
        leafs = parse_leafs
        clipnodes = parse_clipnodes
        texinfo = parse_texinfo
        faces = build_surface_data(vertices, edges, faces, surfedges, texinfo)
        models = parse_models
        marksurfaces = parse_marksurfaces
        entities = parse_entities
        visibility = parse_visibility
        lighting = parse_lighting

        Level.new(
          vertices:     vertices,
          edges:        edges,
          faces:        faces,
          surfedges:    surfedges,
          planes:       planes,
          nodes:        nodes,
          leafs:        leafs,
          clipnodes:    clipnodes,
          texinfo:      texinfo,
          models:       models,
          marksurfaces: marksurfaces,
          entities:     entities,
          visibility:   visibility,
          lighting:     lighting,
          textures:     @textures
        )
      end

      private

      def parse_header
        version = @data[0, 4].unpack1("l<")
        unless version == BSP_VERSION
          raise "Mod_LoadBrushModel: wrong version number (#{version} should be #{BSP_VERSION})"
        end

        NUM_LUMPS.times do |i|
          offset = 4 + i * 8
          fileofs, filelen = @data[offset, 8].unpack("l<2")
          @lumps << [fileofs, filelen]
        end
      end

      def lump_data(index, record_size: nil)
        offset, length = @lumps[index]
        if record_size && (length % record_size) != 0
          raise "MOD_LoadBmodel: funny lump size"
        end
        @data[offset, length]
      end

      def parse_vertices
        data = lump_data(LUMP_VERTICES, record_size: 12)
        count = data.bytesize / 12
        result = Array.new(count)
        count.times do |i|
          x, y, z = data[i * 12, 12].unpack("e3")
          result[i] = Math::Vec3.new(x, y, z)
        end
        result
      end

      def parse_edges
        data = lump_data(LUMP_EDGES, record_size: 4)
        count = data.bytesize / 4
        result = Array.new(count)
        count.times do |i|
          v0, v1 = data[i * 4, 4].unpack("v2")
          result[i] = Edge.new(v0:, v1:)
        end
        result
      end

      def parse_faces
        data = lump_data(LUMP_FACES, record_size: 20)
        count = data.bytesize / 20
        @face_count = count
        result = Array.new(count)
        count.times do |i|
          raw = data[i * 20, 20]
          plane_idx, side, first_edge, num_edges, texinfo_idx,
            s0, s1, s2, s3, light_ofs = raw.unpack("s<2l<s<2C4l<")
          result[i] = Face.new(
            plane_index: plane_idx, side: side,
            first_edge: first_edge, num_edges: num_edges,
            texinfo_index: texinfo_idx, styles: [s0, s1, s2, s3],
            light_offset: light_ofs, flags: 0, texture_mins: [0, 0],
            extents: [0, 0]
          )
        end
        result
      end

      def build_surface_data(vertices, edges, faces, surfedges, texinfo)
        faces.map do |face|
          info = texinfo[face.texinfo_index]
          next face unless info

          texture_mins, extents = surface_extents(
            vertices, edges, face, surfedges, info
          )
          if (info.flags & 1) == 0 && extents.any? { |extent| extent > 256 }
            raise "Bad surface extents"
          end

          flags = face.side.zero? ? 0 : Face::SURF_PLANEBACK
          texture = @textures[info.miptex_index] if @textures
          name = texture&.name.to_s
          if name.start_with?("sky")
            flags |= Face::SURF_DRAWSKY | Face::SURF_DRAWTILED
          elsif name.start_with?("*")
            flags |= Face::SURF_DRAWTURB | Face::SURF_DRAWTILED
            texture_mins = [-8192, -8192]
            extents = [16384, 16384]
          end

          face.with(flags: flags, texture_mins: texture_mins, extents: extents)
        end
      end

      def surface_extents(vertices, edges, face, surfedges, texinfo)
        mins = [999999.0, 999999.0]
        maxs = [-99999.0, -99999.0]

        face.num_edges.times do |i|
          surfedge = surfedges[face.first_edge + i]
          edge = edges[surfedge.abs]
          vertex_index = surfedge >= 0 ? edge.v0 : edge.v1
          vertex = vertices[vertex_index]

          values = [
            vertex.dot(texinfo.s_vec) + texinfo.s_offset,
            vertex.dot(texinfo.t_vec) + texinfo.t_offset
          ]
          2.times do |axis|
            mins[axis] = values[axis] if values[axis] < mins[axis]
            maxs[axis] = values[axis] if values[axis] > maxs[axis]
          end
        end

        texture_mins = Array.new(2)
        extents = Array.new(2)
        2.times do |axis|
          bmin = (mins[axis] / 16.0).floor
          bmax = (maxs[axis] / 16.0).ceil
          texture_mins[axis] = bmin * 16
          extents[axis] = (bmax - bmin) * 16
        end
        [texture_mins, extents]
      end

      def parse_surfedges
        data = lump_data(LUMP_SURFEDGES, record_size: 4)
        data.unpack("l<*")
      end

      def parse_planes
        data = lump_data(LUMP_PLANES, record_size: 20)
        count = data.bytesize / 20
        result = Array.new(count)
        count.times do |i|
          nx, ny, nz, dist, type = data[i * 20, 20].unpack("e4l<")
          result[i] = Plane.new(
            normal: Math::Vec3.new(nx, ny, nz), dist: dist, type: type
          )
        end
        result
      end

      def parse_nodes
        data = lump_data(LUMP_NODES, record_size: 24)
        count = data.bytesize / 24
        result = Array.new(count)
        count.times do |i|
          raw = data[i * 24, 24]
          plane_idx, c0, c1,
            minx, miny, minz, maxx, maxy, maxz,
            first_face, num_faces = raw.unpack("l<s<2s<6v2")
          result[i] = Node.new(
            plane_index: plane_idx,
            children: [c0, c1],
            mins: Math::Vec3.new(minx.to_f, miny.to_f, minz.to_f),
            maxs: Math::Vec3.new(maxx.to_f, maxy.to_f, maxz.to_f),
            first_face: first_face, num_faces: num_faces
          )
        end
        result
      end

      def parse_leafs
        data = lump_data(LUMP_LEAFS, record_size: 28)
        count = data.bytesize / 28
        result = Array.new(count)
        count.times do |i|
          raw = data[i * 28, 28]
          contents, visofs,
            minx, miny, minz, maxx, maxy, maxz,
            first_ms, num_ms,
            a0, a1, a2, a3 = raw.unpack("l<2s<6v2C4")
          result[i] = Leaf.new(
            contents: contents, vis_offset: visofs,
            mins: Math::Vec3.new(minx.to_f, miny.to_f, minz.to_f),
            maxs: Math::Vec3.new(maxx.to_f, maxy.to_f, maxz.to_f),
            first_marksurface: first_ms, num_marksurfaces: num_ms,
            ambient_levels: [a0, a1, a2, a3]
          )
        end
        result
      end

      def parse_clipnodes
        data = lump_data(LUMP_CLIPNODES, record_size: 8)
        count = data.bytesize / 8
        result = Array.new(count)
        count.times do |i|
          plane_idx, c0, c1 = data[i * 8, 8].unpack("l<s<2")
          result[i] = ClipNode.new(plane_index: plane_idx, children: [c0, c1])
        end
        result
      end

      def parse_texinfo
        data = lump_data(LUMP_TEXINFO, record_size: 40)
        count = data.bytesize / 40
        result = Array.new(count)
        count.times do |i|
          raw = data[i * 40, 40]
          floats = raw[0, 32].unpack("e8")
          miptex, flags = raw[32, 8].unpack("l<2")
          if @texture_count && miptex >= @texture_count
            raise "miptex >= loadmodel->numtextures"
          end
          if @texture_count.nil? || @textures[miptex].nil?
            flags = 0
          end
          result[i] = TexInfo.new(
            s_vec: Math::Vec3.new(floats[0], floats[1], floats[2]),
            s_offset: floats[3],
            t_vec: Math::Vec3.new(floats[4], floats[5], floats[6]),
            t_offset: floats[7],
            miptex_index: miptex, flags: flags
          )
        end
        result
      end

      def parse_models
        data = lump_data(LUMP_MODELS, record_size: 64)
        count = data.bytesize / 64
        result = Array.new(count)
        count.times do |i|
          raw = data[i * 64, 64]
          floats = raw[0, 36].unpack("e9")
          ints = raw[36, 28].unpack("l<7")
          result[i] = Model.new(
            mins: Math::Vec3.new(
              floats[0] - 1.0, floats[1] - 1.0, floats[2] - 1.0
            ),
            maxs: Math::Vec3.new(
              floats[3] + 1.0, floats[4] + 1.0, floats[5] + 1.0
            ),
            origin: Math::Vec3.new(floats[6], floats[7], floats[8]),
            head_nodes: ints[0..3],
            vis_leafs: ints[4],
            first_face: ints[5], num_faces: ints[6]
          )
        end
        result
      end

      def parse_marksurfaces
        data = lump_data(LUMP_MARKSURFACES, record_size: 2)
        data.unpack("v*").each do |face_index|
          if face_index >= @face_count
            raise "Mod_ParseMarksurfaces: bad surface number"
          end
        end
      end

      def parse_entities
        data = lump_data(LUMP_ENTITIES)
        data&.empty? ? nil : data&.force_encoding("ASCII")
      end

      def parse_visibility
        data = lump_data(LUMP_VISIBILITY)
        data&.empty? ? nil : data
      end

      def parse_lighting
        data = lump_data(LUMP_LIGHTING)
        data&.empty? ? nil : data
      end

      def parse_textures
        data = lump_data(LUMP_TEXTURES)
        if data.nil? || data.bytesize < 4
          @texture_count = nil
          return []
        end

        num_miptex = data[0, 4].unpack1("l<")
        @texture_count = num_miptex
        offsets = data[4, num_miptex * 4].unpack("l<#{num_miptex}")

        textures = offsets.map do |ofs|
          if ofs < 0
            nil
          else
            raw = data[ofs, 40]
            next nil if raw.nil? || raw.bytesize < 40
            name = raw[0, 16].unpack1("Z16")
            width, height = raw[16, 8].unpack("V2")
            if (width & 15) != 0 || (height & 15) != 0
              raise "Texture #{name} is not 16 aligned"
            end
            mip_offsets = raw[24, 16].unpack("V4")
            # Extract mip level 0 pixel data (8-bit indexed)
            pixel_offset = ofs + mip_offsets[0]
            pixel_count = width * height
            pixels = data[pixel_offset, pixel_count]
            MipTex.new(name: name, width: width, height: height,
                       offsets: mip_offsets, pixels: pixels,
                       anim_total: 0, anim_min: 0, anim_max: 0,
                       anim_next: nil, alternate_anims: nil)
          end
        end
        sequence_texture_animations(textures)
        textures
      end

      def sequence_texture_animations(textures)
        sequenced = {}
        textures.each_with_index do |texture, index|
          next unless texture&.name&.start_with?("+")

          suffix = texture.name[2..]
          next if sequenced[suffix]

          anims = Array.new(10)
          alt_anims = Array.new(10)
          max = add_texture_animation_frame(anims, alt_anims, texture, texture.name)
          altmax = texture_animation_alt_frame?(texture.name[1]) ? max : 0
          max = 0 if altmax.positive?

          textures[(index + 1)..]&.each do |other|
            next unless other&.name&.start_with?("+")
            next unless other.name[2..] == suffix

            frame = add_texture_animation_frame(anims, alt_anims, other, texture.name)
            if texture_animation_alt_frame?(other.name[1])
              altmax = frame if frame > altmax
            elsif frame > max
              max = frame
            end
          end

          max.times do |frame|
            raise "Missing frame #{frame} of #{texture.name}" unless anims[frame]
          end
          altmax.times do |frame|
            raise "Missing frame #{frame} of #{texture.name}" unless alt_anims[frame]
          end

          link_texture_animation_frames(textures, anims, max, alt_anims, altmax)
          sequenced[suffix] = true
        end
      end

      ANIM_CYCLE = 2

      def link_texture_animation_frames(textures, anims, max, alt_anims, altmax)
        anim_indices = anims.map { |texture| textures.index(texture) }
        alt_anim_indices = alt_anims.map { |texture| textures.index(texture) }

        max.times do |frame|
          texture = anims[frame]
          index = anim_indices[frame]
          textures[index] = texture.with(
            anim_total: max * ANIM_CYCLE,
            anim_min: frame * ANIM_CYCLE,
            anim_max: (frame + 1) * ANIM_CYCLE,
            anim_next: anim_indices[(frame + 1) % max],
            alternate_anims: altmax.positive? ? alt_anim_indices[0] : nil
          )
        end

        altmax.times do |frame|
          texture = alt_anims[frame]
          index = alt_anim_indices[frame]
          textures[index] = texture.with(
            anim_total: altmax * ANIM_CYCLE,
            anim_min: frame * ANIM_CYCLE,
            anim_max: (frame + 1) * ANIM_CYCLE,
            anim_next: alt_anim_indices[(frame + 1) % altmax],
            alternate_anims: max.positive? ? anim_indices[0] : nil
          )
        end
      end

      def add_texture_animation_frame(anims, alt_anims, texture, error_name)
        frame = texture_animation_frame(texture.name[1], error_name)
        if texture_animation_alt_frame?(texture.name[1])
          alt_anims[frame] = texture
        else
          anims[frame] = texture
        end
        frame + 1
      end

      def texture_animation_frame(char, name)
        normalized = char&.upcase
        if normalized&.between?("0", "9")
          normalized.ord - "0".ord
        elsif normalized&.between?("A", "J")
          normalized.ord - "A".ord
        else
          raise "Bad animating texture #{name}"
        end
      end

      def texture_animation_alt_frame?(char)
        char&.upcase&.between?("A", "J")
      end
    end
  end
end
