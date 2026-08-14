# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of fight.qc (attack decisions, melee helpers, refire logic) plus
      # the weapons.qc helpers monsters share with the player code
      # (FireBullets, LightningDamage).
      module Fight
        MonsterMove = Physics::MonsterMove

        module_function

        # subs.qc SUB_AttackFinished: in nightmare mode, all attack_finished
        # times become 0 (monsters refire via SUB_CheckRefire instead).
        def sub_attack_finished(m, normal, w)
          m.cnt = 0 # refire count for nightmare
          m.attack_finished = w.game_time + normal if w.skill != 3
        end

        # subs.qc SUB_CheckRefire: nightmare-only double refire.
        def sub_check_refire(m, state_name, w)
          return if w.skill != 3
          return if m.cnt == 1
          return unless m.enemy && Ai.visible(m, m.enemy, w)

          m.cnt = 1
          m.think = state_name
        end

        # fight.qc ai_face: stay facing the enemy
        def ai_face(m, _w = nil)
          return unless m.enemy

          m.ideal_yaw = Util.vectoyaw(m.enemy.origin - m.origin)
          Ai.change_yaw(m)
        end

        # fight.qc ai_charge: get as close as possible to the enemy
        def ai_charge(m, dist, w)
          ai_face(m, w)
          MonsterMove.move_to_goal(m, dist, w)
        end

        # fight.qc ai_charge_side: aim to the left of the enemy for a flyby
        def ai_charge_side(m, w)
          return unless m.enemy

          m.ideal_yaw = Util.vectoyaw(m.enemy.origin - m.origin)
          Ai.change_yaw(m)

          _fwd, right, = Util.makevectors(m.angles_y)
          dtemp = m.enemy.origin - right * 30.0
          heading = Util.vectoyaw(dtemp - m.origin)
          MonsterMove.walk_move(m, heading, 20.0, w)
        end

        # fight.qc ai_melee
        def ai_melee(m, w)
          return unless m.enemy # removed before stroke

          delta = m.enemy.origin - m.origin
          return if delta.length > 60.0

          ldmg = (w.random + w.random + w.random) * 3.0
          Monsters.damage_target(m, m.enemy, ldmg, w)
        end

        # fight.qc ai_melee_side
        def ai_melee_side(m, w)
          return unless m.enemy # removed before stroke

          ai_charge_side(m, w)

          delta = m.enemy.origin - m.origin
          return if delta.length > 60.0
          return unless Combat.can_damage(m, m.enemy, w)

          ldmg = (w.random + w.random + w.random) * 3.0
          Monsters.damage_target(m, m.enemy, ldmg, w)
        end

        # fight.qc CheckAttack: generic attack decision (used by the zombie).
        # Returns false if movement should continue.
        def check_attack(m, w)
          targ = m.enemy
          return false unless targ

          # See if any entities are in the way of the shot.
          spot1 = m.origin + m.view_ofs
          spot2 = targ.origin + targ.view_ofs
          hit, _pos, tr = w.shot_target(m, spot1, spot2)
          return false unless hit.equal?(targ) # don't have a clear shot
          return false if tr.in_open && tr.in_water # sight line crossed contents

          mc = m.monster_class
          if m.enemy_range == RANGE_MELEE && mc.melee?
            mc.th_melee(m, w)
            return true
          end

          # Missile attack.
          return false unless mc.missile?
          return false if w.game_time < m.attack_finished
          return false if m.enemy_range == RANGE_FAR

          chance = case m.enemy_range
                   when RANGE_MELEE
                     m.attack_finished = 0.0
                     0.9
                   when RANGE_NEAR
                     mc.melee? ? 0.2 : 0.4
                   when RANGE_MID
                     mc.melee? ? 0.05 : 0.1
                   else
                     0.0
                   end

          if w.random < chance
            mc.th_missile(m, w)
            sub_attack_finished(m, 2.0 * w.random, w)
            return true
          end
          false
        end

        # fight.qc SoldierCheckAttack
        def soldier_check_attack(m, w)
          targ = m.enemy
          return false unless targ

          spot1 = m.origin + m.view_ofs
          spot2 = targ.origin + targ.view_ofs
          hit, _pos, tr = w.shot_target(m, spot1, spot2)
          return false if tr.in_open && tr.in_water # sight line crossed contents
          return false unless hit.equal?(targ) # don't have a clear shot

          # Missile attack.
          return false if w.game_time < m.attack_finished
          return false if m.enemy_range == RANGE_FAR

          chance = case m.enemy_range
                   when RANGE_MELEE then 0.9
                   when RANGE_NEAR then 0.4
                   when RANGE_MID then 0.05
                   else 0.0
                   end

          if w.random < chance
            m.monster_class.th_missile(m, w)
            sub_attack_finished(m, 1.0 + w.random, w)
            m.lefty = m.lefty.zero? ? 1 : 0 if w.random < 0.3
            return true
          end
          false
        end

        # fight.qc ShamCheckAttack
        def sham_check_attack(m, w)
          if m.enemy_range == RANGE_MELEE && Combat.can_damage(m, m.enemy, w)
            m.attack_state = AS_MELEE
            return true
          end

          return false if w.game_time < m.attack_finished
          return false unless m.enemy_vis

          targ = m.enemy
          spot1 = m.origin + m.view_ofs
          spot2 = targ.origin + targ.view_ofs
          return false if (spot1 - spot2).length > 600.0

          hit, _pos, tr = w.shot_target(m, spot1, spot2)
          return false if tr.in_open && tr.in_water # sight line crossed contents
          return false unless hit.equal?(targ) # don't have a clear shot

          # Missile attack.
          return false if m.enemy_range == RANGE_FAR

          m.attack_state = AS_MISSILE
          sub_attack_finished(m, 2.0 + 2.0 * w.random, w)
          true
        end

        # weapons.qc FireBullets: combines multiple pellets into a single
        # damage call per target (Clear/Add/ApplyMultiDamage).
        def fire_bullets(m, shotcount, dir, spread, w)
          # makevectors(self.v_angle): monsters never set v_angle, so the
          # source offset and spread basis use the yaw-0 axes -- a quirk of
          # the original kept for fidelity.
          fwd, right, up = Util.makevectors(0.0)
          src = m.origin + fwd * 10.0
          src = Math::Vec3.new(src.x, src.y, m.absmin.z + m.size_z * 0.7)

          multi_ent = nil
          multi_damage = 0.0
          apply = lambda do
            if multi_ent && multi_damage.positive?
              Monsters.damage_target(m, multi_ent, multi_damage, w)
            end
            multi_damage = 0.0
          end

          shotcount.times do
            direction = dir + right * (w.crandom * spread.x) +
                        up * (w.crandom * spread.y)
            hit, = w.shot_target(m, src, src + direction * 2048.0)
            next unless hit # missed everything damageable

            # weapons.qc TraceAttack(4, dir)
            unless hit.equal?(multi_ent)
              apply.call
              multi_ent = hit
            end
            multi_damage += 4.0
          end
          apply.call
        end

        # weapons.qc LightningDamage: three parallel beams, 10 damage per
        # distinct target.  The original discards normalize()'s return value
        # and reads the freshly written f_x when computing f_y, so both
        # offset components end up -f_y of the *unnormalized* delta; kept
        # verbatim for fidelity.
        def lightning_damage(m, p1, p2, damage, w)
          f = p2 - p1
          fx = 0.0 - f.y
          f = Math::Vec3.new(fx, fx, 0.0) * 16.0

          e1, = w.shot_target(m, p1, p2)
          Monsters.damage_target(m, e1, damage, w) if e1

          e2, = w.shot_target(m, p1 + f, p2 + f)
          Monsters.damage_target(m, e2, damage, w) if e2 && !e2.equal?(e1)

          e3, = w.shot_target(m, p1 - f, p2 - f)
          if e3 && !e3.equal?(e1) && !e3.equal?(e2)
            Monsters.damage_target(m, e3, damage, w)
          end
        end
      end
    end
  end
end
