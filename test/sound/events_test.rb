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

  def test_weapon_fire_sound_mapping
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    fire_event = Quake::Game::PlayerState::FireResult.new(
      weapon: :shotgun,
      sound: "weapons/guncock.wav",
      pellets: 6,
      range: 2048.0,
      spread_x: 0.04,
      spread_y: 0.04,
      damage: 4,
      damage_variance: nil,
      radius_damage: nil,
      kick: :small,
      animation_frames: 1..6,
      kind: :bullets
    )

    events.on_weapon_fire(fire_event)

    assert_equal ["weapons/guncock.wav"], mixer.played
  end

  def test_pickup_sounds_defined
    assert Quake::Sound::Events::PICKUP_SOUNDS[:health]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:weapon]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:ammo]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:armor]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:powerup]
  end

  class FakeMixer
    attr_reader :played

    def initialize
      @played = []
    end

    def loaded? = true

    def play(path)
      @played << path
    end
  end
end
