# frozen_string_literal: true

require "sdl2"
require_relative "../test_helper"
require_relative "../../lib/quake/wad/reader"
require_relative "../../lib/quake/camera"
require_relative "../../lib/quake/physics/player"
require_relative "../../lib/quake/game/player_state"
require_relative "../../lib/quake/game/item_pickups"
require_relative "../../lib/quake/game/brush_entities"
require_relative "../../lib/quake/sound/events"
require_relative "../../lib/quake/game/engine"

class EngineTest < Minitest::Test
  def test_trigger_changelevel_loads_target_map_and_preserves_player_state
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    engine.player_state.give_weapon(:rocket_launcher, ammo_type: :rockets, ammo_amount: 5)
    trigger = Quake::Entity.new(
      "classname" => "trigger_changelevel",
      "map" => "e1m2"
    )

    engine.send(:handle_trigger, trigger)
    engine.tick(0.0)

    assert_equal "maps/e1m2.bsp", engine.dump_state[:map]
    assert_includes engine.player_state.weapons_owned, :rocket_launcher
    assert_equal 5, engine.player_state.ammo[:rockets]
    assert trigger.instance_variable_get(:@touch_disabled)
  ensure
    engine&.shutdown
  end

  def test_trigger_changelevel_requires_map_key
    engine = build_engine
    skip "pak0.pak not found" unless engine

    engine.load_map("maps/e1m1.bsp")
    trigger = Quake::Entity.new("classname" => "trigger_changelevel")

    assert_raises(RuntimeError) { engine.send(:handle_trigger, trigger) }
  ensure
    engine&.shutdown
  end

  private

  def build_engine
    pak_path = File.join(__dir__, "../../data/id1/pak0.pak")
    return nil unless File.exist?(pak_path)

    Quake::Game::Engine.new(
      pak_path: pak_path,
      window: FakeWindow.new,
      enable_sound: false,
      enable_render: false
    )
  end

  class FakeWindow
    attr_reader :width, :height

    def initialize
      @width = 320
      @height = 200
    end

    def aspect_ratio = @width.to_f / @height
  end
end
