# frozen_string_literal: true

module Quake
end

require_relative "quake/version"
require_relative "quake/math/vec3"
require_relative "quake/pak/reader"
require_relative "quake/bsp/types"
require_relative "quake/bsp/reader"
require_relative "quake/bsp/face_vertices"
require_relative "quake/bsp/vis"
require_relative "quake/palette"
require_relative "quake/entity"
require_relative "quake/mdl/types"
require_relative "quake/mdl/reader"
require_relative "quake/physics/hull_trace"
require_relative "quake/physics/player"
require_relative "quake/game/brush_entities"
