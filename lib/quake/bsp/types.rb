# frozen_string_literal: true

module Quake
  module Bsp
    Edge      = Data.define(:v0, :v1)
    Face      = Data.define(:plane_index, :side, :first_edge, :num_edges,
                            :texinfo_index, :styles, :light_offset,
                            :flags, :texture_mins, :extents)
    Face.const_set(:SURF_PLANEBACK, 2)
    Face.const_set(:SURF_DRAWSKY, 4)
    Face.const_set(:SURF_DRAWTURB, 0x10)
    Face.const_set(:SURF_DRAWTILED, 0x20)
    Plane     = Data.define(:normal, :dist, :type) do
      def signbits
        bits = 0
        bits |= 1 if normal.x.negative?
        bits |= 2 if normal.y.negative?
        bits |= 4 if normal.z.negative?
        bits
      end
    end
    Node      = Data.define(:plane_index, :children, :mins, :maxs,
                            :first_face, :num_faces)
    Leaf      = Data.define(:contents, :vis_offset, :mins, :maxs,
                            :first_marksurface, :num_marksurfaces, :ambient_levels)
    ClipNode  = Data.define(:plane_index, :children)
    Hull      = Data.define(:first_clipnode, :last_clipnode,
                            :clip_mins, :clip_maxs)
    TexInfo   = Data.define(:s_vec, :s_offset, :t_vec, :t_offset,
                            :miptex_index, :flags) do
      def mipadjust
        scale = (s_vec.length + t_vec.length) / 2.0
        return 4 if scale < 0.32
        return 3 if scale < 0.49
        return 2 if scale < 0.99

        1
      end
    end
    Model     = Data.define(:mins, :maxs, :origin, :head_nodes,
                            :vis_leafs, :first_face, :num_faces)
    MipTex    = Data.define(:name, :width, :height, :offsets, :pixels,
                            :anim_total, :anim_min, :anim_max, :anim_next,
                            :alternate_anims)

    # Pre-computed surface data for rendering
    Surface = Data.define(:vertices, :texcoords, :texinfo_index)

    Level = Data.define(
      :vertices, :edges, :faces, :surfedges,
      :planes, :nodes, :leafs, :clipnodes,
      :texinfo, :models, :marksurfaces,
      :entities, :visibility, :lighting, :textures
    ) do
      def hulls
        [
          nil,
          Hull.new(
            first_clipnode: 0,
            last_clipnode: clipnodes.size - 1,
            clip_mins: Math::Vec3.new(-16.0, -16.0, -24.0),
            clip_maxs: Math::Vec3.new(16.0, 16.0, 32.0)
          ),
          Hull.new(
            first_clipnode: 0,
            last_clipnode: clipnodes.size - 1,
            clip_mins: Math::Vec3.new(-32.0, -32.0, -24.0),
            clip_maxs: Math::Vec3.new(32.0, 32.0, 64.0)
          )
        ]
      end
    end
  end
end
