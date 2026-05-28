# frozen_string_literal: true

module Quake
  module Bsp
    Edge      = Data.define(:v0, :v1)
    Face      = Data.define(:plane_index, :side, :first_edge, :num_edges,
                            :texinfo_index, :styles, :light_offset)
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
    TexInfo   = Data.define(:s_vec, :s_offset, :t_vec, :t_offset,
                            :miptex_index, :flags)
    Model     = Data.define(:mins, :maxs, :origin, :head_nodes,
                            :vis_leafs, :first_face, :num_faces)
    MipTex    = Data.define(:name, :width, :height, :offsets, :pixels)

    # Pre-computed surface data for rendering
    Surface = Data.define(:vertices, :texcoords, :texinfo_index)

    Level = Data.define(
      :vertices, :edges, :faces, :surfedges,
      :planes, :nodes, :leafs, :clipnodes,
      :texinfo, :models, :marksurfaces,
      :entities, :visibility, :lighting, :textures
    )
  end
end
