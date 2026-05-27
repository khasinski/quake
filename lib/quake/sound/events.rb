# frozen_string_literal: true

module Quake
  module Sound
    # Maps game events to sound file paths and plays them.
    class Events
      # Item pickup sounds
      PICKUP_SOUNDS = {
        health: "items/health1.wav",
        armor: "items/armor1.wav",
        ammo: "weapons/lock4.wav",
        weapon: "weapons/pkup.wav",
        powerup: "items/protect.wav"
      }.freeze

      # Door/platform sounds
      DOOR_SOUNDS = {
        open: "doors/medtry.wav",
        close: "doors/medclose.wav"
      }.freeze

      PLAT_SOUNDS = {
        move: "plats/medplat1.wav",
        stop: "plats/medplat2.wav"
      }.freeze

      # Player sounds
      PLAYER_SOUNDS = {
        jump: "player/plyrjmp8.wav",
        land: "player/land.wav",
        water_enter: "player/inh2o.wav",
        water_exit: "player/inlava.wav"
      }.freeze

      def initialize(mixer)
        @mixer = mixer
      end

      def on_pickup(event)
        return unless @mixer&.loaded?
        sound = PICKUP_SOUNDS[event[:type]]
        @mixer.play(sound) if sound
      end

      def on_door(action)
        return unless @mixer&.loaded?
        sound = DOOR_SOUNDS[action]
        @mixer.play(sound) if sound
      end

      def on_player(action)
        return unless @mixer&.loaded?
        sound = PLAYER_SOUNDS[action]
        @mixer.play(sound) if sound
      end

      def on_weapon_fire(event)
        return unless @mixer&.loaded?
        @mixer.play(event.sound) if event&.sound
      end
    end
  end
end
