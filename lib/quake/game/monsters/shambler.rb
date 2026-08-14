# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of shambler.qc (monster_shambler): smash/claw melee and the
      # three-bolt lightning attack.  (The half-damage-from-explosions rule
      # lives in combat.qc T_RadiusDamage; see Monsters.radius_damage_scale.)
      class Shambler < Definition
        classname "monster_shambler"

        # $frame lists from shambler.qc (frame 0 = stand1).
        frame_seq :stand, 17   # 0..16
        frame_seq :walk, 12    # 17..28
        frame_seq :run, 6      # 29..34
        frame_seq :smash, 12   # 35..46
        frame_seq :swingr, 9   # 47..55
        frame_seq :swingl, 9   # 56..64
        frame_seq :magic, 12   # 65..76
        frame_seq :pain, 6     # 77..82
        frame_seq :death, 11   # 83..93

        sequence(:sham_stand, :stand, 17) { |m, w| Ai.ai_stand(m, w) }

        sequence(:sham_walk, :walk, 12,
                 args: [10, 9, 9, 5, 6, 12, 8, 3, 13, 9, 7, 7]) do |m, w, d|
          Ai.ai_walk(m, d, w)
        end
        state(:sham_walk12, :walk12, :sham_walk1) do |m, w|
          Ai.ai_walk(m, 7, w)
          w.play_sound(m, CHAN_VOICE, "shambler/sidle.wav", 1.0, :idle) if w.random > 0.8
        end

        sequence(:sham_run, :run, 6,
                 args: [20, 24, 20, 20, 24, 20]) do |m, w, d|
          Ai.ai_run(m, d, w)
        end
        state(:sham_run6, :run6, :sham_run1) do |m, w|
          Ai.ai_run(m, 20, w)
          w.play_sound(m, CHAN_VOICE, "shambler/sidle.wav", 1.0, :idle) if w.random > 0.8
        end

        sequence(:sham_smash, :smash, 12, then_state: :sham_run1,
                 args: [2, 6, 6, 5, 4, 1, 0, 0, 0, nil, 5, 4]) do |m, w, d|
          Fight.ai_charge(m, d, w) if d
        end
        state(:sham_smash1, :smash1, :sham_smash2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "shambler/melee1.wav")
          Fight.ai_charge(m, 2, w)
        end
        state(:sham_smash10, :smash10, :sham_smash11) do |m, w|
          Shambler.smash_damage(m, w)
        end

        sequence(:sham_swingl, :swingl, 9, then_state: :sham_run1,
                 args: [5, 3, 7, 3, 7, 9, nil, 4, nil]) do |m, w, d|
          Fight.ai_charge(m, d, w) if d
        end
        state(:sham_swingl1, :swingl1, :sham_swingl2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "shambler/melee2.wav")
          Fight.ai_charge(m, 5, w)
        end
        state(:sham_swingl7, :swingl7, :sham_swingl8) do |m, w|
          Fight.ai_charge(m, 5, w)
          Shambler.claw(m, 250.0, w)
        end
        state(:sham_swingl9, :swingl9, :sham_run1) do |m, w|
          Fight.ai_charge(m, 8, w)
          m.think = :sham_swingr1 if w.random < 0.5
        end

        sequence(:sham_swingr, :swingr, 9, then_state: :sham_run1,
                 args: [1, 8, 14, 7, 3, 6, nil, 3, nil]) do |m, w, d|
          Fight.ai_charge(m, d, w) if d
        end
        state(:sham_swingr1, :swingr1, :sham_swingr2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "shambler/melee1.wav")
          Fight.ai_charge(m, 1, w)
        end
        state(:sham_swingr7, :swingr7, :sham_swingr8) do |m, w|
          Fight.ai_charge(m, 6, w)
          Shambler.claw(m, -250.0, w)
        end
        state(:sham_swingr9, :swingr9, :sham_run1) do |m, w|
          Fight.ai_charge(m, 1, w)
          Fight.ai_charge(m, 10, w)
          m.think = :sham_swingl1 if w.random < 0.5
        end

        state(:sham_magic1, :magic1, :sham_magic2) do |m, w|
          Fight.ai_face(m, w)
          w.play_sound(m, CHAN_WEAPON, "shambler/sattck1.wav")
        end
        state(:sham_magic2, :magic2, :sham_magic3) { |m, w| Fight.ai_face(m, w) }
        state(:sham_magic3, :magic3, :sham_magic4) do |m, w|
          Fight.ai_face(m, w)
          m.nextthink += 0.2
          m.effects |= EF_MUZZLEFLASH
          w.muzzle_flash(m)
          Fight.ai_face(m, w)
          # Charge-up glow between the hands (progs/s_light.mdl).
          m.effect_handle = w.spawn_effect(
            model: "progs/s_light.mdl", origin: m.origin,
            angles_y: m.angles_y, frame: 0, duration: 0.7
          )
        end
        state(:sham_magic4, :magic4, :sham_magic5) do |m, w|
          m.effects |= EF_MUZZLEFLASH
          w.update_effect(m.effect_handle, frame: 1) if m.effect_handle
        end
        state(:sham_magic5, :magic5, :sham_magic6) do |m, w|
          m.effects |= EF_MUZZLEFLASH
          w.update_effect(m.effect_handle, frame: 2) if m.effect_handle
        end
        state(:sham_magic6, :magic6, :sham_magic9) do |m, w|
          w.remove_effect(m.effect_handle) if m.effect_handle
          m.effect_handle = nil
          Shambler.cast_lightning(m, w)
          w.play_sound(m, CHAN_WEAPON, "shambler/sboom.wav")
        end
        state(:sham_magic9, :magic9, :sham_magic10) do |m, w|
          Shambler.cast_lightning(m, w)
        end
        state(:sham_magic10, :magic10, :sham_magic11) do |m, w|
          Shambler.cast_lightning(m, w)
        end
        state(:sham_magic11, :magic11, :sham_magic12) do |m, w|
          Shambler.cast_lightning(m, w) if w.skill == 3
        end
        state(:sham_magic12, :magic12, :sham_run1)

        sequence(:sham_pain, :pain, 6, then_state: :sham_run1)

        sequence(:sham_death, :death, 11, then_state: :sham_death11)
        state(:sham_death3, :death3, :sham_death4) { |m, _w| m.solid = SOLID_NOT }

        th :stand, :sham_stand1
        th :walk, :sham_walk1
        th :run, :sham_run1
        th :missile, :sham_magic1
        # shambler.qc sham_melee: smash or left/right claw chooser.
        th :melee, proc { |m, w|
          chance = w.random
          if chance > 0.6 || m.health == 600.0
            Monsters.run_state(m, :sham_smash1, w)
          elsif chance > 0.3
            Monsters.run_state(m, :sham_swingr1, w)
          else
            Monsters.run_state(m, :sham_swingl1, w)
          end
        }

        class << self
          # shambler.qc sham_smash10: ldmg = (random+random+random)*40
          def smash_damage(m, w)
            return unless m.enemy

            Fight.ai_charge(m, 0, w)

            delta = m.enemy.origin - m.origin
            return if delta.length > 100.0
            return unless Combat.can_damage(m, m.enemy, w)

            ldmg = (w.random + w.random + w.random) * 40.0
            Monsters.damage_target(m, m.enemy, ldmg, w)
            w.play_sound(m, CHAN_VOICE, "shambler/smack.wav")

            fwd, right, = Util.makevectors(m.angles_y)
            w.spawn_meat_spray(origin: m.origin + fwd * 16.0,
                               velocity: right * (w.crandom * 100.0))
            w.spawn_meat_spray(origin: m.origin + fwd * 16.0,
                               velocity: right * (w.crandom * 100.0))
          end

          # shambler.qc ShamClaw: ldmg = (random+random+random)*20
          def claw(m, side, w)
            return unless m.enemy

            Fight.ai_charge(m, 10, w)

            delta = m.enemy.origin - m.origin
            return if delta.length > 100.0

            ldmg = (w.random + w.random + w.random) * 20.0
            Monsters.damage_target(m, m.enemy, ldmg, w)
            w.play_sound(m, CHAN_VOICE, "shambler/smack.wav")

            return if side.zero?

            fwd, right, = Util.makevectors(m.angles_y)
            w.spawn_meat_spray(origin: m.origin + fwd * 16.0,
                               velocity: right * side)
          end

          # shambler.qc CastLightning: 10 damage per bolt via LightningDamage.
          def cast_lightning(m, w)
            return unless m.enemy

            m.effects |= EF_MUZZLEFLASH
            w.muzzle_flash(m)
            Fight.ai_face(m, w)

            org = m.origin + Math::Vec3.new(0.0, 0.0, 40.0)
            dir = (m.enemy.origin + Math::Vec3.new(0.0, 0.0, 16.0) - org).normalize

            # Original traces from org to self.origin + dir*600.
            tr = w.trace_point(org, m.origin + dir * 600.0)
            w.spawn_beam(owner: m, from: org, to: tr.end_pos, kind: :lightning1)
            Fight.lightning_damage(m, org, tr.end_pos, 10.0, w)
          end

          # shambler.qc sham_pain: shurt2 always; random()*400 flinch gate;
          # 2s pain throttle.
          def th_pain(m, _attacker, damage, w)
            w.play_sound(m, CHAN_VOICE, "shambler/shurt2.wav")
            return if m.health <= 0 # already dying, don't go into pain frame
            return if w.random * 400.0 > damage # didn't flinch
            return if m.pain_finished > w.game_time

            m.pain_finished = w.game_time + 2.0
            Monsters.run_state(m, :sham_pain1, w)
          end

          # shambler.qc sham_die: gib below -60.
          def th_die(m, w)
            if m.health < -60.0
              w.play_sound(m, CHAN_VOICE, "player/udeath.wav")
              Combat.throw_head(m, "progs/h_shams.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib1.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib2.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib3.mdl", m.health, w)
              return
            end

            # Regular death.
            w.play_sound(m, CHAN_VOICE, "shambler/sdeath.wav")
            Monsters.run_state(m, :sham_death1, w)
          end

          # fight.qc ShamCheckAttack
          def check_attack(m, w)
            Fight.sham_check_attack(m, w)
          end

          # shambler.qc monster_shambler spawn function (VEC_HULL2 box).
          def spawn(m, w)
            m.solid = SOLID_SLIDEBOX
            m.movetype = MOVETYPE_STEP
            m.mins = Math::Vec3.new(-32.0, -32.0, -24.0)
            m.maxs = Math::Vec3.new(32.0, 32.0, 64.0)
            m.health = 600.0
            Ai.walkmonster_start(m, w)
          end
        end
      end

      Monsters.register(Shambler)
    end
  end
end
