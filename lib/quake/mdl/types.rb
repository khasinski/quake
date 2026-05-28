# frozen_string_literal: true

module Quake
  module Mdl
    # Compressed vertex: 3 bytes position + 1 byte normal index
    Vertex = Data.define(:x, :y, :z, :normal_index)

    # Single animation frame
    Frame = Data.define(:name, :vertices, :bbox_min, :bbox_max)

    # Frame group (multiple sub-frames with timing)
    FrameGroup = Data.define(:frames, :intervals)

    # Triangle: 3 vertex indices + front-facing flag
    Triangle = Data.define(:faces_front, :vertex_indices)

    # Texture coordinate for a vertex
    STVert = Data.define(:on_seam, :s, :t)

    # Complete MDL model
    Model = Data.define(
      :scale, :scale_origin, :bounding_radius, :eye_position,
      :skin_width, :skin_height, :skins, :skin_intervals,
      :stverts, :triangles, :frames, :flags, :sync_type, :size, :mins, :maxs
    )

    ALIAS_ONSEAM = 0x0020
    DT_FACES_FRONT = 0x0010
  end
end
