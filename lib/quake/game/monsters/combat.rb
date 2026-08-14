# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of combat.qc for monster targets (T_Damage, Killed, CanDamage,
      # monster_death_use) plus the player.qc gib helpers monsters use
      # (VelocityForDamage, ThrowGib, ThrowHead).
      module Combat
        module_function

        # combat.qc T_Damage, monster-target side.  Monsters carry no armor,
        # and momentum only applies to MOVETYPE_WALK targets (players), so
        # neither appears here.  Quad on the attacker is applied by the
        # caller, as T_Damage does before the target-side logic.
        def t_damage(m, damage, attacker, w, inflictor: nil)
          return 0.0 if m.takedamage == DAMAGE_NO

          take = damage.to_f.ceil.to_f

          # Do the damage.
          m.health = m.health - take

          if m.health <= 0
            killed(m, attacker, w)
            return take
          end

          # React to the damage: get mad unless of the same class (except for
          # soldiers) -- monster infighting.
          if attacker && !attacker.equal?(m) && !attacker.equal?(m.enemy)
            attacker_class = attacker.respond_to?(:classname) ? attacker.classname : nil
            if attacker_class != m.classname || m.classname == "monster_army"
              m.oldenemy = m.enemy if m.enemy && m.enemy.classname == "player"
              m.enemy = attacker
              Ai.found_target(m, w)
            end
          end

          m.monster_class.th_pain(m, attacker, take, w)
          # Nightmare mode monsters don't go into pain frames often.
          m.pain_finished = w.game_time + 5.0 if w.skill == 3

          take
        end

        # combat.qc Killed
        def killed(m, attacker, w)
          m.health = -99.0 if m.health < -99.0 # don't let sbar look bad

          m.enemy = attacker

          # Bump the monster counter.
          w.monster_killed(m) if (m.flags & FL_MONSTER) != 0

          m.takedamage = DAMAGE_NO
          m.touch = nil

          monster_death_use(m, w)
          m.monster_class.th_die(m, w)
          m.dead = true
        end

        # monsters.qc monster_death_use: when a monster dies, it fires all of
        # its targets with the current enemy as activator.
        def monster_death_use(m, w)
          # Fall to ground.
          m.flags &= ~FL_FLY if (m.flags & FL_FLY) != 0
          m.flags &= ~FL_SWIM if (m.flags & FL_SWIM) != 0

          return unless m.target && !m.target.empty?

          w.fire_targets(m.target, activator: m.enemy)
        end

        # combat.qc CanDamage (point-target path; monster melee never aims at
        # bmodels): five world tracelines with the corner offsets.
        CAN_DAMAGE_OFFSETS = [
          Math::Vec3.new(0.0, 0.0, 0.0),
          Math::Vec3.new(15.0, 15.0, 0.0),
          Math::Vec3.new(-15.0, -15.0, 0.0),
          Math::Vec3.new(-15.0, 15.0, 0.0),
          Math::Vec3.new(15.0, -15.0, 0.0)
        ].freeze

        def can_damage(m, targ, w)
          from = m.origin
          CAN_DAMAGE_OFFSETS.each do |ofs|
            return true if w.trace_point(from, targ.origin + ofs).fraction == 1.0
          end
          false
        end

        # player.qc VelocityForDamage
        def velocity_for_damage(dm, w)
          v = Math::Vec3.new(100.0 * w.crandom, 100.0 * w.crandom,
                             200.0 + 100.0 * w.random)
          if dm > -50.0
            v * 0.7
          elsif dm > -200.0
            v * 2.0
          else
            v * 10.0
          end
        end

        # player.qc ThrowGib: delegates the tossed-gib entity to the engine.
        def throw_gib(m, model, dm, w)
          w.throw_gib(
            model: model,
            origin: m.origin,
            velocity: velocity_for_damage(dm, w),
            avelocity: Math::Vec3.new(w.random * 600.0, w.random * 600.0,
                                      w.random * 600.0)
          )
        end

        # player.qc ThrowHead: the monster itself becomes the bouncing head
        # model; the model swap is the engine's job via the callback.
        def throw_head(m, model, dm, w)
          m.frame = 0
          m.nextthink = -1.0
          m.think = nil
          m.movetype = MOVETYPE_BOUNCE
          m.takedamage = DAMAGE_NO
          m.solid = SOLID_NOT
          m.view_ofs = Math::Vec3.new(0.0, 0.0, 8.0)
          m.velocity = velocity_for_damage(dm, w)
          m.origin = m.origin - Math::Vec3.new(0.0, 0.0, 24.0)
          m.flags &= ~FL_ONGROUND
          m.dead = true
          w.throw_head(m, model: model)
        end
      end
    end
  end
end
