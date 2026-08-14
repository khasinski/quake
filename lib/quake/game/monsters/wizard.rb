# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of wizard.qc (monster_wizard, the scrag): a flying monster with
      # the two-spit Wiz_StartFast attack and side-to-side flight.
      class Wizard < Definition
        classname "monster_wizard"

        # $frame lists from wizard.qc (frame 0 = hover1).
        frame_seq :hover, 15   # 0..14
        frame_seq :fly, 14     # 15..28
        frame_seq :magatt, 13  # 29..41
        frame_seq :pain, 4     # 42..45
        frame_seq :death, 8    # 46..53

        sequence(:wiz_stand, :hover, 8) { |m, w| Ai.ai_stand(m, w) }

        sequence(:wiz_walk, :hover, 8) { |m, w| Ai.ai_walk(m, 8, w) }
        state(:wiz_walk1, :hover1, :wiz_walk2) do |m, w|
          Ai.ai_walk(m, 8, w)
          Wizard.idle_sound(m, w)
        end

        sequence(:wiz_side, :hover, 8) { |m, w| Ai.ai_run(m, 8, w) }
        state(:wiz_side1, :hover1, :wiz_side2) do |m, w|
          Ai.ai_run(m, 8, w)
          Wizard.idle_sound(m, w)
        end

        sequence(:wiz_run, :fly, 14) { |m, w| Ai.ai_run(m, 16, w) }
        state(:wiz_run1, :fly1, :wiz_run2) do |m, w|
          Ai.ai_run(m, 16, w)
          Wizard.idle_sound(m, w)
        end

        # wiz_fast1..10 sweep up then back down the magatt frames.
        state(:wiz_fast1, :magatt1, :wiz_fast2) do |m, w|
          Fight.ai_face(m, w)
          Wizard.start_fast(m, w)
        end
        state(:wiz_fast2, :magatt2, :wiz_fast3) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast3, :magatt3, :wiz_fast4) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast4, :magatt4, :wiz_fast5) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast5, :magatt5, :wiz_fast6) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast6, :magatt6, :wiz_fast7) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast7, :magatt5, :wiz_fast8) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast8, :magatt4, :wiz_fast9) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast9, :magatt3, :wiz_fast10) { |m, w| Fight.ai_face(m, w) }
        state(:wiz_fast10, :magatt2, :wiz_run1) do |m, w|
          Fight.ai_face(m, w)
          Fight.sub_attack_finished(m, 2.0, w)
          Wizard.attack_finished(m, w)
        end

        sequence(:wiz_pain, :pain, 4, then_state: :wiz_run1)

        sequence(:wiz_death, :death, 8, then_state: :wiz_death8)
        state(:wiz_death1, :death1, :wiz_death2) do |m, w|
          m.velocity = Math::Vec3.new(-200.0 + 400.0 * w.random,
                                      -200.0 + 400.0 * w.random,
                                      100.0 + 100.0 * w.random)
          m.flags &= ~FL_ONGROUND
          w.play_sound(m, CHAN_VOICE, "wizard/wdeath.wav")
        end
        state(:wiz_death3, :death3, :wiz_death4) { |m, _w| m.solid = SOLID_NOT }

        th :stand, :wiz_stand1
        th :walk, :wiz_walk1
        th :run, :wiz_run1
        # wizard.qc Wiz_Missile
        th :missile, proc { |m, w| Monsters.run_state(m, :wiz_fast1, w) }

        class << self
          # wizard.qc Wiz_idlesound
          def idle_sound(m, w)
            wr = w.random * 5.0
            return unless m.waitmin < w.game_time

            m.waitmin = w.game_time + 2.0
            if wr > 4.5
              w.play_sound(m, CHAN_VOICE, "wizard/widle1.wav", 1.0, :idle)
            elsif wr < 1.5
              w.play_sound(m, CHAN_VOICE, "wizard/widle2.wav", 1.0, :idle)
            end
          end

          # wizard.qc Wiz_StartFast: spawns two delayed firers.  The original
          # assigns each missile's nextthink twice; the effective fire times
          # are +0.8 (right) and +0.3 (left).
          def start_fast(m, w)
            w.play_sound(m, CHAN_WEAPON, "wizard/wattack.wav")
            fwd, right, = Util.makevectors(m.angles_y)
            base = m.origin + Math::Vec3.new(0.0, 0.0, 30.0) + fwd * 14.0
            fire = method(:fast_fire)
            m.pending << { time: w.game_time + 0.8, org: base + right * 14.0,
                           movedir: right, fire: fire }
            m.pending << { time: w.game_time + 0.3, org: base + right * -14.0,
                           movedir: right * -1.0, fire: fire }
          end

          # wizard.qc Wiz_FastFire: a wizspike (weapons.qc spike_touch does
          # 9 damage) at 600 units/s.
          def fast_fire(m, ev, w)
            return unless m.health.positive?
            return unless m.enemy

            m.effects |= EF_MUZZLEFLASH
            w.muzzle_flash(m)
            dst = m.enemy.origin - ev[:movedir] * 13.0
            vec = (dst - ev[:org]).normalize
            w.play_sound(m, CHAN_WEAPON, "wizard/wattack.wav")
            w.spawn_projectile(
              kind: :wizspike, owner: m, origin: ev[:org],
              velocity: vec * 600.0, model: "progs/w_spike.mdl",
              movetype: :flymissile, damage: 9.0, lifetime: 6.0
            )
          end

          # wizard.qc WizardAttackFinished
          def attack_finished(m, _w)
            if m.enemy_range >= RANGE_MID || !m.enemy_vis
              m.attack_state = AS_STRAIGHT
              m.think = :wiz_run1
            else
              m.attack_state = AS_SLIDING
              m.think = :wiz_side1
            end
          end

          # wizard.qc WizardCheckAttack
          def check_attack(m, w)
            return false if w.game_time < m.attack_finished
            return false unless m.enemy_vis

            if m.enemy_range == RANGE_FAR
              if m.attack_state != AS_STRAIGHT
                m.attack_state = AS_STRAIGHT
                Monsters.run_state(m, :wiz_run1, w)
              end
              return false
            end

            targ = m.enemy
            spot1 = m.origin + m.view_ofs
            spot2 = targ.origin + targ.view_ofs
            hit, = w.shot_target(m, spot1, spot2)
            unless hit.equal?(targ)
              # Don't have a clear shot, so move to a side.
              if m.attack_state != AS_STRAIGHT
                m.attack_state = AS_STRAIGHT
                Monsters.run_state(m, :wiz_run1, w)
              end
              return false
            end

            chance = case m.enemy_range
                     when RANGE_MELEE then 0.9
                     when RANGE_NEAR then 0.6
                     when RANGE_MID then 0.2
                     else 0.0
                     end

            if w.random < chance
              m.attack_state = AS_MISSILE
              return true
            end

            if m.enemy_range == RANGE_MID
              if m.attack_state != AS_STRAIGHT
                m.attack_state = AS_STRAIGHT
                Monsters.run_state(m, :wiz_run1, w)
              end
            elsif m.attack_state != AS_SLIDING
              m.attack_state = AS_SLIDING
              Monsters.run_state(m, :wiz_side1, w)
            end

            false
          end

          # wizard.qc Wiz_Pain
          def th_pain(m, _attacker, damage, w)
            w.play_sound(m, CHAN_VOICE, "wizard/wpain.wav")
            return if w.random * 70.0 > damage # didn't flinch

            Monsters.run_state(m, :wiz_pain1, w)
          end

          # wizard.qc wiz_die
          def th_die(m, w)
            # Check for gib.
            if m.health < -40.0
              w.play_sound(m, CHAN_VOICE, "player/udeath.wav")
              Combat.throw_head(m, "progs/h_wizard.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib2.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib2.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib2.mdl", m.health, w)
              return
            end

            Monsters.run_state(m, :wiz_death1, w)
          end

          # wizard.qc monster_wizard spawn function.
          def spawn(m, w)
            m.solid = SOLID_SLIDEBOX
            m.movetype = MOVETYPE_STEP
            m.mins = Math::Vec3.new(-16.0, -16.0, -24.0)
            m.maxs = Math::Vec3.new(16.0, 16.0, 40.0)
            m.health = 80.0
            Ai.flymonster_start(m, w)
          end
        end
      end

      Monsters.register(Wizard)
    end
  end
end
