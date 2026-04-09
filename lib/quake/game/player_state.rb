# frozen_string_literal: true

require "set"

module Quake
  module Game
    # Tracks player game state: health, armor, ammo, weapons.
    # Separate from physics (Physics::Player handles movement/collision).
    class PlayerState
      WEAPONS = %i[axe shotgun super_shotgun nailgun super_nailgun
                   grenade_launcher rocket_launcher lightning_gun].freeze

      WEAPON_MODELS = {
        axe:              "progs/v_axe.mdl",
        shotgun:          "progs/v_shot.mdl",
        super_shotgun:    "progs/v_shot2.mdl",
        nailgun:          "progs/v_nail.mdl",
        super_nailgun:    "progs/v_nail2.mdl",
        grenade_launcher: "progs/v_rock.mdl",
        rocket_launcher:  "progs/v_rock2.mdl",
        lightning_gun:    "progs/v_light.mdl"
      }.freeze

      # Ammo type per weapon
      WEAPON_AMMO = {
        axe:              nil,
        shotgun:          :shells,
        super_shotgun:    :shells,
        nailgun:          :nails,
        super_nailgun:    :nails,
        grenade_launcher: :rockets,
        rocket_launcher:  :rockets,
        lightning_gun:    :cells
      }.freeze

      attr_accessor :health, :armor, :armor_type, :current_weapon
      attr_reader :ammo, :weapons_owned

      def initialize
        @health = 100
        @armor = 0
        @armor_type = 0 # 0=none, 1=green(30%), 2=yellow(60%), 3=red(80%)
        @current_weapon = :shotgun
        @weapons_owned = Set.new([:axe, :shotgun])
        @ammo = { shells: 25, nails: 0, rockets: 0, cells: 0 }
      end

      def current_ammo_type
        WEAPON_AMMO[@current_weapon]
      end

      def current_ammo_count
        type = current_ammo_type
        type ? @ammo[type] : nil # nil = infinite (axe)
      end

      def current_weapon_model
        WEAPON_MODELS[@current_weapon]
      end

      # Cycle to next owned weapon (mousewheel or number keys)
      def next_weapon
        idx = WEAPONS.index(@current_weapon) || 0
        WEAPONS.size.times do
          idx = (idx + 1) % WEAPONS.size
          if @weapons_owned.include?(WEAPONS[idx])
            @current_weapon = WEAPONS[idx]
            return
          end
        end
      end

      def prev_weapon
        idx = WEAPONS.index(@current_weapon) || 0
        WEAPONS.size.times do
          idx = (idx - 1) % WEAPONS.size
          if @weapons_owned.include?(WEAPONS[idx])
            @current_weapon = WEAPONS[idx]
            return
          end
        end
      end

      # Select weapon by slot number (1-8)
      def select_weapon(slot)
        slot = slot.clamp(1, WEAPONS.size)
        weapon = WEAPONS[slot - 1]
        @current_weapon = weapon if @weapons_owned.include?(weapon)
      end

      def alive?
        @health > 0
      end
    end
  end
end
