# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/quake/math/vec3"
require_relative "../lib/quake/pak/reader"
require_relative "../lib/quake/bsp/types"
require_relative "../lib/quake/bsp/reader"
require_relative "../lib/quake/bsp/face_vertices"
require_relative "../lib/quake/bsp/vis"
require_relative "../lib/quake/palette"
require_relative "../lib/quake/physics/hull_trace"
require_relative "../lib/quake/entity"
require_relative "../lib/quake/game/player_state"
require_relative "../lib/quake/game/item_pickups"
