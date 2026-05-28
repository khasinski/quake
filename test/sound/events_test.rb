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
    events.on_player(:swim1)
    events.on_player(:swim2)
    events.on_player(:land)
    events.on_player(:land_hurt)
    events.on_player(:water_land)
    events.on_player(:axe_wall_hit)
    events.on_player(:water_enter)
    events.on_player(:water_exit)
    events.on_player(:lava_enter)
    events.on_player(:slime_enter)
    events.on_player(:burn1)
    events.on_player(:burn2)
    events.on_player(:pain1)
    events.on_player(:pain2)
    events.on_player(:pain3)
    events.on_player(:pain4)
    events.on_player(:pain5)
    events.on_player(:pain6)
    events.on_player(:death1)
    events.on_player(:death2)
    events.on_player(:death3)
    events.on_player(:death4)
    events.on_player(:death5)
    events.on_player(:water_death)
    events.on_player(:gib)
    events.on_player(:udeath)
    events.on_player(:gasp)
    events.on_player(:gasp_deep)
    events.on_player(:drown1)
    events.on_player(:drown2)
    events.on_player(:quad_attack)
    events.on_player(:ring_expiring)
    events.on_player(:pentagram_expiring)
    events.on_player(:biosuit_expiring)
    events.on_player(:quad_expiring)
    events.on_player(:pentagram_protect)
    events.on_player(:ring_idle)
  end

  def test_player_water_transition_sounds_match_quake
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_player(:jump)
    events.on_player(:swim1)
    events.on_player(:swim2)
    events.on_player(:land)
    events.on_player(:land_hurt)
    events.on_player(:water_land)
    events.on_player(:axe_wall_hit)
    events.on_player(:water_enter)
    events.on_player(:water_exit)
    events.on_player(:lava_enter)
    events.on_player(:slime_enter)
    events.on_player(:burn1)
    events.on_player(:burn2)
    events.on_player(:pain1)
    events.on_player(:pain2)
    events.on_player(:pain3)
    events.on_player(:pain4)
    events.on_player(:pain5)
    events.on_player(:pain6)
    events.on_player(:death1)
    events.on_player(:death2)
    events.on_player(:death3)
    events.on_player(:death4)
    events.on_player(:death5)
    events.on_player(:water_death)
    events.on_player(:gib)
    events.on_player(:udeath)
    events.on_player(:gasp)
    events.on_player(:gasp_deep)
    events.on_player(:drown1)
    events.on_player(:drown2)
    events.on_player(:quad_attack)
    events.on_player(:ring_expiring)
    events.on_player(:pentagram_expiring)
    events.on_player(:biosuit_expiring)
    events.on_player(:quad_expiring)
    events.on_player(:pentagram_protect)
    events.on_player(:ring_idle)

    assert_equal [
      "player/plyrjmp8.wav",
      "misc/water1.wav",
      "misc/water2.wav",
      "player/land.wav",
      "player/land2.wav",
      "player/h2ojump.wav",
      "player/axhit2.wav",
      "player/inh2o.wav",
      "misc/outwater.wav",
      "player/inlava.wav",
      "player/slimbrn2.wav",
      "player/lburn1.wav",
      "player/lburn2.wav",
      "player/pain1.wav",
      "player/pain2.wav",
      "player/pain3.wav",
      "player/pain4.wav",
      "player/pain5.wav",
      "player/pain6.wav",
      "player/death1.wav",
      "player/death2.wav",
      "player/death3.wav",
      "player/death4.wav",
      "player/death5.wav",
      "player/h2odeath.wav",
      "player/gib.wav",
      "player/udeath.wav",
      "player/gasp1.wav",
      "player/gasp2.wav",
      "player/drown1.wav",
      "player/drown2.wav",
      "items/damage3.wav",
      "items/inv2.wav",
      "items/protect2.wav",
      "items/suit2.wav",
      "items/damage2.wav",
      "items/protect3.wav",
      { path: "items/inv3.wav", volume: 64, loop_count: 0 }
    ], mixer.played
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

  def test_trigger_plays_quake_selected_noise
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    entity = Struct.new(:classname).new("trigger_multiple")
    entity.instance_variable_set(:@noise, "misc/trigger1.wav")

    events.on_trigger(entity)

    assert_equal ["misc/trigger1.wav"], mixer.played
  end

  def test_trigger_secret_uses_generic_quake_trigger_noise
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    entity = Struct.new(:classname).new("trigger_secret")
    entity.instance_variable_set(:@noise, "misc/secret.wav")

    events.on_trigger_secret(entity)

    assert_equal ["misc/secret.wav"], mixer.played
  end

  def test_ambient_entity_uses_quake_sound_volume_and_looping
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    entity = Struct.new(:classname).new("ambient_suck_wind")

    events.on_ambient_entity(entity)

    assert_equal [
      { path: "ambience/suck1.wav", volume: 128, loop_count: -1 }
    ], mixer.played
  end

  def test_ambient_entity_maps_quake_half_volume_sounds
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    entity = Struct.new(:classname).new("ambient_drone")

    events.on_ambient_entity(entity)

    assert_equal [
      { path: "ambience/drone6.wav", volume: 64, loop_count: -1 }
    ], mixer.played
  end

  def test_ambient_entity_maps_all_quake_misc_ambient_sounds
    expected = {
      "ambient_flouro_buzz" => ["ambience/buzz1.wav", 128],
      "ambient_drip" => ["ambience/drip1.wav", 64],
      "ambient_comp_hum" => ["ambience/comp1.wav", 128],
      "ambient_thunder" => ["ambience/thunder1.wav", 64],
      "ambient_light_buzz" => ["ambience/fl_hum1.wav", 64],
      "ambient_swamp1" => ["ambience/swamp1.wav", 64],
      "ambient_swamp2" => ["ambience/swamp2.wav", 64]
    }

    expected.each do |classname, (path, volume)|
      mixer = FakeMixer.new
      events = Quake::Sound::Events.new(mixer)

      events.on_ambient_entity(Struct.new(:classname).new(classname))

      assert_equal [{ path: path, volume: volume, loop_count: -1 }], mixer.played
    end
  end

  def test_light_fluoro_uses_quake_ambient_hum
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    entity = Struct.new(:classname).new("light_fluoro")

    events.on_ambient_entity(entity)

    assert_equal [
      { path: "ambience/fl_hum1.wav", volume: 64, loop_count: -1 }
    ], mixer.played
  end

  def test_flame_lights_use_quake_fire_ambient
    %w[
      light_torch_small_walltorch
      light_flame_large_yellow
      light_flame_small_yellow
      light_flame_small_white
    ].each do |classname|
      mixer = FakeMixer.new
      events = Quake::Sound::Events.new(mixer)

      events.on_ambient_entity(Struct.new(:classname).new(classname))

      assert_equal [
        { path: "ambience/fire1.wav", volume: 64, loop_count: -1 }
      ], mixer.played
    end
  end

  def test_trigger_teleport_uses_quake_ambient_hum_unless_silent
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    events.on_ambient_entity(Quake::Entity.new("classname" => "trigger_teleport"))
    events.on_ambient_entity(Quake::Entity.new("classname" => "trigger_teleport", "spawnflags" => "2"))

    assert_equal [
      { path: "ambience/hum1.wav", volume: 64, loop_count: -1 }
    ], mixer.played
  end

  def test_unknown_ambient_entity_does_not_play
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)
    entity = Struct.new(:classname).new("info_player_start")

    events.on_ambient_entity(entity)

    assert_empty mixer.played
  end

  def test_misc_noisemaker_plays_quake_sound_burst
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_misc_noisemaker(Struct.new(:classname).new("misc_noisemaker"))

    assert_equal [
      "enforcer/enfire.wav",
      "enforcer/enfstop.wav",
      "enforcer/sight1.wav",
      "enforcer/sight2.wav",
      "enforcer/sight3.wav",
      "enforcer/sight4.wav",
      "enforcer/pain1.wav"
    ], mixer.played
  end

  def test_trigger_push_player_plays_quake_windfly_sound
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_trigger_push_player

    assert_equal ["ambience/windfly.wav"], mixer.played
  end

  def test_teleport_fog_plays_quake_random_teleport_sound
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_teleport_fog("misc/r_tele4.wav")

    assert_equal ["misc/r_tele4.wav"], mixer.played
  end

  def test_grenade_bounce_plays_quake_bounce_sound
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_grenade_bounce

    assert_equal ["weapons/bounce.wav"], mixer.played
  end

  def test_pickup_sounds_defined
    assert Quake::Sound::Events::PICKUP_SOUNDS[:health]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:weapon]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:ammo]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:armor]
    assert Quake::Sound::Events::PICKUP_SOUNDS[:powerup]
  end

  def test_pickup_event_uses_quake_event_sound_when_present
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_pickup({ type: :powerup, sound: "items/damage.wav" })

    assert_equal ["items/damage.wav"], mixer.played
  end

  def test_pickup_event_plays_quake_extra_sounds_after_primary_sound
    mixer = FakeMixer.new
    events = Quake::Sound::Events.new(mixer)

    events.on_pickup({ type: :backpack, sound: "weapons/lock4.wav", extra_sounds: ["boss1/sight1.wav"] })

    assert_equal ["weapons/lock4.wav", "boss1/sight1.wav"], mixer.played
  end

  class FakeMixer
    attr_reader :played

    def initialize
      @played = []
    end

    def loaded? = true

    def play(path, volume: 128, loop_count: 0)
      if volume == 128 && loop_count.zero?
        @played << path
      else
        @played << { path: path, volume: volume, loop_count: loop_count }
      end
    end
  end
end
