# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of soldier.qc (monster_army).
      class Soldier < Definition
        classname "monster_army"

        # $frame lists from soldier.qc, in model order (frame 0 = stand1).
        frame_seq :stand, 8    # 0..7
        frame_seq :death, 10   # 8..17
        frame_seq :deathc, 11  # 18..28
        frame_seq :load, 11    # 29..39
        frame_seq :pain, 6     # 40..45
        frame_seq :painb, 14   # 46..59
        frame_seq :painc, 13   # 60..72
        frame_seq :run, 8      # 73..80
        frame_seq :shoot, 9    # 81..89
        frame_seq :prowl_, 24  # 90..113

        sequence(:army_stand, :stand, 8) { |m, w| Ai.ai_stand(m, w) }

        sequence(:army_walk, :prowl_, 24,
                 args: [1, 1, 1, 1, 2, 3, 4, 4, 2, 2, 2, 1,
                        0, 1, 1, 1, 3, 3, 3, 3, 2, 1, 1, 1]) do |m, w, d|
          Ai.ai_walk(m, d, w)
        end
        state(:army_walk1, :prowl_1, :army_walk2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "soldier/idle.wav", 1.0, :idle) if w.random < 0.2
          Ai.ai_walk(m, 1, w)
        end

        sequence(:army_run, :run, 8,
                 args: [11, 15, 10, 10, 8, 15, 10, 8]) do |m, w, d|
          Ai.ai_run(m, d, w)
        end
        state(:army_run1, :run1, :army_run2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "soldier/idle.wav", 1.0, :idle) if w.random < 0.2
          Ai.ai_run(m, 11, w)
        end

        sequence(:army_atk, :shoot, 9, then_state: :army_run1) do |m, w|
          Fight.ai_face(m, w)
        end
        state(:army_atk5, :shoot5, :army_atk6) do |m, w|
          Fight.ai_face(m, w)
          Soldier.army_fire(m, w)
          m.effects |= EF_MUZZLEFLASH
          w.muzzle_flash(m)
        end
        state(:army_atk7, :shoot7, :army_atk8) do |m, w|
          Fight.ai_face(m, w)
          Fight.sub_check_refire(m, :army_atk1, w)
        end

        sequence(:army_pain, :pain, 6, then_state: :army_run1)
        state(:army_pain6, :pain6, :army_run1) { |m, w| Ai.ai_pain(m, 1, w) }

        sequence(:army_painb, :painb, 14, then_state: :army_run1)
        state(:army_painb2, :painb2, :army_painb3) { |m, w| Ai.ai_painforward(m, 13, w) }
        state(:army_painb3, :painb3, :army_painb4) { |m, w| Ai.ai_painforward(m, 9, w) }
        state(:army_painb12, :painb12, :army_painb13) { |m, w| Ai.ai_pain(m, 2, w) }

        sequence(:army_painc, :painc, 13, then_state: :army_run1)
        state(:army_painc2, :painc2, :army_painc3) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:army_painc5, :painc5, :army_painc6) { |m, w| Ai.ai_painforward(m, 1, w) }
        state(:army_painc6, :painc6, :army_painc7) { |m, w| Ai.ai_painforward(m, 1, w) }
        state(:army_painc8, :painc8, :army_painc9) { |m, w| Ai.ai_pain(m, 1, w) }
        state(:army_painc9, :painc9, :army_painc10) { |m, w| Ai.ai_painforward(m, 4, w) }
        state(:army_painc10, :painc10, :army_painc11) { |m, w| Ai.ai_painforward(m, 3, w) }
        state(:army_painc11, :painc11, :army_painc12) { |m, w| Ai.ai_painforward(m, 6, w) }
        state(:army_painc12, :painc12, :army_painc13) { |m, w| Ai.ai_painforward(m, 8, w) }

        sequence(:army_die, :death, 10, then_state: :army_die10)
        state(:army_die3, :death3, :army_die4) do |m, w|
          m.solid = SOLID_NOT
          w.spawn_backpack(m, shells: 5) # self.ammo_shells = 5; DropBackpack()
        end

        sequence(:army_cdie, :deathc, 11, then_state: :army_cdie11)
        state(:army_cdie2, :deathc2, :army_cdie3) { |m, w| Ai.ai_back(m, 5, w) }
        state(:army_cdie3, :deathc3, :army_cdie4) do |m, w|
          m.solid = SOLID_NOT
          w.spawn_backpack(m, shells: 5)
          Ai.ai_back(m, 4, w)
        end
        state(:army_cdie4, :deathc4, :army_cdie5) { |m, w| Ai.ai_back(m, 13, w) }
        state(:army_cdie5, :deathc5, :army_cdie6) { |m, w| Ai.ai_back(m, 3, w) }
        state(:army_cdie6, :deathc6, :army_cdie7) { |m, w| Ai.ai_back(m, 4, w) }

        th :stand, :army_stand1
        th :walk, :army_walk1
        th :run, :army_run1
        th :missile, :army_atk1

        class << self
          # soldier.qc army_fire: FireBullets(4, dir, '0.1 0.1 0'), aimed
          # somewhat behind the player so a dodging player is harder to hit.
          def army_fire(m, w)
            Fight.ai_face(m, w)
            w.play_sound(m, CHAN_WEAPON, "soldier/sattck1.wav")
            en = m.enemy
            return unless en

            dir = en.origin - en.velocity * 0.2
            dir = (dir - m.origin).normalize
            Fight.fire_bullets(m, 4, dir, Math::Vec3.new(0.1, 0.1, 0.0), w)
          end

          # soldier.qc army_pain
          def th_pain(m, _attacker, _damage, w)
            return if m.pain_finished > w.game_time

            r = w.random
            if r < 0.2
              m.pain_finished = w.game_time + 0.6
              Monsters.run_state(m, :army_pain1, w)
              w.play_sound(m, CHAN_VOICE, "soldier/pain1.wav")
            elsif r < 0.6
              m.pain_finished = w.game_time + 1.1
              Monsters.run_state(m, :army_painb1, w)
              w.play_sound(m, CHAN_VOICE, "soldier/pain2.wav")
            else
              m.pain_finished = w.game_time + 1.1
              Monsters.run_state(m, :army_painc1, w)
              w.play_sound(m, CHAN_VOICE, "soldier/pain2.wav")
            end
          end

          # soldier.qc army_die
          def th_die(m, w)
            # Check for gib.
            if m.health < -35.0
              w.play_sound(m, CHAN_VOICE, "player/udeath.wav")
              Combat.throw_head(m, "progs/h_guard.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib1.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib2.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib3.mdl", m.health, w)
              return
            end

            # Regular death.
            w.play_sound(m, CHAN_VOICE, "soldier/death1.wav")
            if w.random < 0.5
              Monsters.run_state(m, :army_die1, w)
            else
              Monsters.run_state(m, :army_cdie1, w)
            end
          end

          def check_attack(m, w)
            Fight.soldier_check_attack(m, w)
          end

          # soldier.qc monster_army spawn function.
          def spawn(m, w)
            m.solid = SOLID_SLIDEBOX
            m.movetype = MOVETYPE_STEP
            m.mins = Math::Vec3.new(-16.0, -16.0, -24.0)
            m.maxs = Math::Vec3.new(16.0, 16.0, 40.0)
            m.health = 30.0
            Ai.walkmonster_start(m, w)
          end
        end
      end

      Monsters.register(Soldier)
    end
  end
end
