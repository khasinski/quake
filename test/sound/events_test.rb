# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/sound/events"

class SoundEventsTest < Minitest::Test
  def test_pickup_sound_mapping
    events = Quake::Sound::Events.new(nil) # nil mixer = no-op

    # Should not crash with nil mixer
    events.on_pickup({ type: :health })
    events.on_pickup({ type: :weapon })
    events.on_pickup({ type: :ammo })
    events.on_pickup({ type: :armor })
    events.on_pickup({ type: :powerup })
  end

  def test_player_sound_mapping
    events = Quake::Sound::Events.new(nil)
    events.on_player(:jump)
    events.on_player(:land)
  end

  def test_door_sound_mapping
    events = Quake::Sound::Events.new(nil)
    events.on_door(:open)
    events.on_door(:close)
  end

  def test_pickup_sounds_defined
    assert Quake::Sound::Events::PICKUP_SOUNDS[:health]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:weapon]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:ammo]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:armor]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:powerup]
  end
end
