# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of zombie.qc (monster_zombie), including the crucified idle,
      # the flesh-throwing attack and the gib-only death rule.
      class Zombie < Definition
        classname "monster_zombie"

        # $frame lists from zombie.qc (frame 0 = stand1).
        frame_seq :stand, 15   # 0..14
        frame_seq :walk, 19    # 15..33
        frame_seq :run, 18     # 34..51
        frame_seq :atta, 13    # 52..64
        frame_seq :attb, 14    # 65..78
        frame_seq :attc, 12    # 79..90
        frame_seq :paina, 12   # 91..102
        frame_seq :painb, 28   # 103..130
        frame_seq :painc, 18   # 131..148
        frame_seq :paind, 13   # 149..161
        frame_seq :paine, 30   # 162..191
        frame_seq :cruc_, 6    # 192..197

        sequence(:zombie_stand, :stand, 15) { |m, w| Ai.ai_stand(m, w) }

        # Crucified idle: randomized think cadence.
        sequence(:zombie_cruc, :cruc_, 6) do |m, w|
          m.nextthink = w.game_time + 0.1 + w.random * 0.1
        end
        state(:zombie_cruc1, :cruc_1, :zombie_cruc2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "zombie/idle_w2.wav", 1.0, :static) if w.random < 0.1
        end

        sequence(:zombie_walk, :walk, 19,
                 args: [0, 2, 3, 2, 1, 0, 0, 0, 0, 0, 2, 2, 1,
                        0, 0, 0, 0, 0, 0]) do |m, w, d|
          Ai.ai_walk(m, d, w)
        end
        state(:zombie_walk19, :walk19, :zombie_walk1) do |m, w|
          Ai.ai_walk(m, 0, w)
          w.play_sound(m, CHAN_VOICE, "zombie/z_idle.wav", 1.0, :idle) if w.random < 0.2
        end

        sequence(:zombie_run, :run, 18,
                 args: [1, 1, 0, 1, 2, 3, 4, 4, 2, 0, 0, 0, 2,
                        4, 6, 7, 3, 8]) do |m, w, d|
          Ai.ai_run(m, d, w)
        end
        state(:zombie_run1, :run1, :zombie_run2) do |m, w|
          Ai.ai_run(m, 1, w)
          m.inpain = 0
        end
        state(:zombie_run18, :run18, :zombie_run1) do |m, w|
          Ai.ai_run(m, 8, w)
          if w.random < 0.2
            w.play_sound(m, CHAN_VOICE, "zombie/z_idle.wav", 1.0, :idle)
          elsif w.random > 0.8
            w.play_sound(m, CHAN_VOICE, "zombie/z_idle1.wav", 1.0, :idle)
          end
        end

        sequence(:zombie_atta, :atta, 13, then_state: :zombie_run1) do |m, w|
          Fight.ai_face(m, w)
        end
        state(:zombie_atta13, :atta13, :zombie_run1) do |m, w|
          Fight.ai_face(m, w)
          Zombie.fire_grenade(m, Math::Vec3.new(-10.0, -22.0, 30.0), w)
        end

        sequence(:zombie_attb, :attb, 14, then_state: :zombie_run1) do |m, w|
          Fight.ai_face(m, w)
        end
        # zombie.qc quirk: zombie_attb14 reuses $attb13.
        state(:zombie_attb14, :attb13, :zombie_run1) do |m, w|
          Fight.ai_face(m, w)
          Zombie.fire_grenade(m, Math::Vec3.new(-10.0, -24.0, 29.0), w)
        end

        sequence(:zombie_attc, :attc, 12, then_state: :zombie_run1) do |m, w|
          Fight.ai_face(m, w)
        end
        state(:zombie_attc12, :attc12, :zombie_run1) do |m, w|
          Fight.ai_face(m, w)
          Zombie.fire_grenade(m, Math::Vec3.new(-12.0, -19.0, 29.0), w)
        end

        sequence(:zombie_paina, :paina, 12, then_state: :zombie_run1)
        state(:zombie_paina1, :paina1, :zombie_paina2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "zombie/z_pain.wav")
        end
        state(:zombie_paina2, :paina2, :zombie_paina3) { |m, w| Ai.ai_painforward(m, 3, w) }
        state(:zombie_paina3, :paina3, :zombie_paina4) { |m, w| Ai.ai_painforward(m, 1, w) }
        state(:zombie_paina4, :paina4, :zombie_paina5) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:zombie_paina5, :paina5, :zombie_paina6) { |m, w| Ai.ai_pain(m, 3, w) }
        state(:zombie_paina6, :paina6, :zombie_paina7) { |m, w| Ai.ai_pain(m, 1, w) }

        sequence(:zombie_painb, :painb, 28, then_state: :zombie_run1)
        state(:zombie_painb1, :painb1, :zombie_painb2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "zombie/z_pain1.wav")
        end
        state(:zombie_painb2, :painb2, :zombie_painb3) { |m, w| Ai.ai_pain(m, 2, w) }
        state(:zombie_painb3, :painb3, :zombie_painb4) { |m, w| Ai.ai_pain(m, 8, w) }
        state(:zombie_painb4, :painb4, :zombie_painb5) { |m, w| Ai.ai_pain(m, 6, w) }
        state(:zombie_painb5, :painb5, :zombie_painb6) { |m, w| Ai.ai_pain(m, 2, w) }
        state(:zombie_painb9, :painb9, :zombie_painb10) do |m, w|
          w.play_sound(m, CHAN_BODY, "zombie/z_fall.wav")
        end
        state(:zombie_painb25, :painb25, :zombie_painb26) { |m, w| Ai.ai_painforward(m, 1, w) }

        sequence(:zombie_painc, :painc, 18, then_state: :zombie_run1)
        state(:zombie_painc1, :painc1, :zombie_painc2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "zombie/z_pain1.wav")
        end
        state(:zombie_painc3, :painc3, :zombie_painc4) { |m, w| Ai.ai_pain(m, 3, w) }
        state(:zombie_painc4, :painc4, :zombie_painc5) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:zombie_painc11, :painc11, :zombie_painc12) { |m, w| Ai.ai_painforward(m, 1, w) }
        state(:zombie_painc12, :painc12, :zombie_painc13) { |m, w| Ai.ai_painforward(m, 1, w) }

        sequence(:zombie_paind, :paind, 13, then_state: :zombie_run1)
        state(:zombie_paind1, :paind1, :zombie_paind2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "zombie/z_pain.wav")
        end
        state(:zombie_paind9, :paind9, :zombie_paind10) { |m, w| Ai.ai_pain(m, 1, w) }

        # paine: knocked-down sequence; the zombie lies on the ground
        # non-solid for at least 5 seconds and only stands back up when
        # there's room (zombie.qc zombie_paine11/12).
        sequence(:zombie_paine, :paine, 30, then_state: :zombie_run1)
        state(:zombie_paine1, :paine1, :zombie_paine2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "zombie/z_pain.wav")
          m.health = 60.0
        end
        state(:zombie_paine2, :paine2, :zombie_paine3) { |m, w| Ai.ai_pain(m, 8, w) }
        state(:zombie_paine3, :paine3, :zombie_paine4) { |m, w| Ai.ai_pain(m, 5, w) }
        state(:zombie_paine4, :paine4, :zombie_paine5) { |m, w| Ai.ai_pain(m, 3, w) }
        state(:zombie_paine5, :paine5, :zombie_paine6) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:zombie_paine6, :paine6, :zombie_paine7) { |m, w| Ai.ai_pain(m, 2, w) }
        state(:zombie_paine7, :paine7, :zombie_paine8) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:zombie_paine8, :paine8, :zombie_paine9) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:zombie_paine9, :paine9, :zombie_paine10) { |m, w| Ai.ai_pain(m, 2, w) }
        state(:zombie_paine10, :paine10, :zombie_paine11) do |m, w|
          w.play_sound(m, CHAN_BODY, "zombie/z_fall.wav")
          m.solid = SOLID_NOT
        end
        state(:zombie_paine11, :paine11, :zombie_paine12) do |m, w|
          m.nextthink += 5.0
          m.health = 60.0
        end
        state(:zombie_paine12, :paine12, :zombie_paine13) do |m, w|
          # See if ok to stand up.
          m.health = 60.0
          w.play_sound(m, CHAN_VOICE, "zombie/z_idle.wav", 1.0, :idle)
          m.solid = SOLID_SLIDEBOX
          unless Physics::MonsterMove.walk_move(m, 0.0, 0.0, w)
            m.think = :zombie_paine11
            m.solid = SOLID_NOT
          end
        end
        state(:zombie_paine25, :paine25, :zombie_paine26) { |m, w| Ai.ai_painforward(m, 5, w) }
        state(:zombie_paine26, :paine26, :zombie_paine27) { |m, w| Ai.ai_painforward(m, 3, w) }
        state(:zombie_paine27, :paine27, :zombie_paine28) { |m, w| Ai.ai_painforward(m, 1, w) }
        state(:zombie_paine28, :paine28, :zombie_paine29) { |m, w| Ai.ai_pain(m, 1, w) }

        th :stand, :zombie_stand1
        th :walk, :zombie_walk1
        th :run, :zombie_run1
        # zombie.qc zombie_missile: random flesh-throw variant.
        th :missile, proc { |m, w|
          r = w.random
          if r < 0.3
            Monsters.run_state(m, :zombie_atta1, w)
          elsif r < 0.6
            Monsters.run_state(m, :zombie_attb1, w)
          else
            Monsters.run_state(m, :zombie_attc1, w)
          end
        }

        class << self
          # zombie.qc ZombieFireGrenade: the bouncing flesh missile does 10
          # damage on a direct hit (ZombieGrenadeTouch).
          def fire_grenade(m, st, w)
            return unless m.enemy

            w.play_sound(m, CHAN_WEAPON, "zombie/z_shot1.wav")

            fwd, right, up = Util.makevectors(m.angles_y)
            org = m.origin + fwd * st.x + right * st.y + up * (st.z - 24.0)

            vel = (m.enemy.origin - org).normalize * 600.0
            vel = Math::Vec3.new(vel.x, vel.y, 200.0)

            w.spawn_projectile(
              kind: :zombie_gib, owner: m, origin: org, velocity: vel,
              avelocity: Math::Vec3.new(3000.0, 1000.0, 2000.0),
              model: "progs/zom_gib.mdl", movetype: :bounce,
              damage: 10.0, lifetime: 2.5,
              hit_sound: "zombie/z_hit.wav", miss_sound: "zombie/z_miss.wav"
            )
          end

          # zombie.qc zombie_pain: zombies can only be killed (gibbed) by 60
          # points in a single frame; 25+ always puts them down; 9-24 goes
          # down on the second hit within three seconds; under 9 is ignored.
          # Health always resets to 60.
          def th_pain(m, _attacker, damage, w)
            m.health = 60.0 # always reset health

            return if damage < 9.0 # totally ignore
            return if m.inpain == 2 # down on ground, so don't reset any counters

            # Go down immediately if a big enough hit.
            if damage >= 25.0
              m.inpain = 2
              Monsters.run_state(m, :zombie_paine1, w)
              return
            end

            if m.inpain != 0
              # If hit again in next three seconds while not in pain frames,
              # definitely drop.
              m.pain_finished = w.game_time + 3.0
              return # currently going through an animation, don't change
            end

            if m.pain_finished > w.game_time
              # Hit again, so drop down.
              m.inpain = 2
              Monsters.run_state(m, :zombie_paine1, w)
              return
            end

            # Go into one of the fast pain animations.
            m.inpain = 1
            r = w.random
            if r < 0.25
              Monsters.run_state(m, :zombie_paina1, w)
            elsif r < 0.5
              Monsters.run_state(m, :zombie_painb1, w)
            elsif r < 0.75
              Monsters.run_state(m, :zombie_painc1, w)
            else
              Monsters.run_state(m, :zombie_paind1, w)
            end
          end

          # zombie.qc zombie_die: zombies only die by gibbing.
          def th_die(m, w)
            w.play_sound(m, CHAN_VOICE, "zombie/z_gib.wav")
            Combat.throw_head(m, "progs/h_zombie.mdl", m.health, w)
            Combat.throw_gib(m, "progs/gib1.mdl", m.health, w)
            Combat.throw_gib(m, "progs/gib2.mdl", m.health, w)
            Combat.throw_gib(m, "progs/gib3.mdl", m.health, w)
          end

          # zombie.qc monster_zombie spawn function.
          def spawn(m, w)
            m.solid = SOLID_SLIDEBOX
            m.movetype = MOVETYPE_STEP
            m.mins = Math::Vec3.new(-16.0, -16.0, -24.0)
            m.maxs = Math::Vec3.new(16.0, 16.0, 40.0)
            m.health = 60.0

            if (m.spawnflags & SPAWN_CRUCIFIED) != 0
              # Crucified zombies never run walkmonster_start: no takedamage,
              # no monster count -- exactly like the original.
              m.movetype = MOVETYPE_NONE
              Monsters.run_state(m, :zombie_cruc1, w)
            else
              Ai.walkmonster_start(m, w)
            end
          end
        end
      end

      Monsters.register(Zombie)
    end
  end
end
