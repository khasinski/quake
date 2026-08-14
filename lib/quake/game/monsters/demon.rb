# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of demon.qc (monster_demon1, the fiend): leaping charger with a
      # two-swipe claw melee.
      class Demon < Definition
        classname "monster_demon1"

        # $frame lists from demon.qc (frame 0 = stand1).
        frame_seq :stand, 13    # 0..12
        frame_seq :walk, 8      # 13..20
        frame_seq :run, 6       # 21..26
        frame_seq :leap, 12     # 27..38
        frame_seq :pain, 6      # 39..44
        frame_seq :death, 9     # 45..53
        frame_seq :attacka, 15  # 54..68

        sequence(:demon1_stand, :stand, 13) { |m, w| Ai.ai_stand(m, w) }

        sequence(:demon1_walk, :walk, 8,
                 args: [8, 6, 6, 7, 4, 6, 10, 10]) do |m, w, d|
          Ai.ai_walk(m, d, w)
        end
        state(:demon1_walk1, :walk1, :demon1_walk2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "demon/idle1.wav", 1.0, :idle) if w.random < 0.2
          Ai.ai_walk(m, 8, w)
        end

        sequence(:demon1_run, :run, 6,
                 args: [20, 15, 36, 20, 15, 36]) do |m, w, d|
          Ai.ai_run(m, d, w)
        end
        state(:demon1_run1, :run1, :demon1_run2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "demon/idle1.wav", 1.0, :idle) if w.random < 0.2
          Ai.ai_run(m, 20, w)
        end

        state(:demon1_jump1, :leap1, :demon1_jump2) { |m, w| Fight.ai_face(m, w) }
        state(:demon1_jump2, :leap2, :demon1_jump3) { |m, w| Fight.ai_face(m, w) }
        state(:demon1_jump3, :leap3, :demon1_jump4) { |m, w| Fight.ai_face(m, w) }
        state(:demon1_jump4, :leap4, :demon1_jump5) do |m, w|
          Fight.ai_face(m, w)
          m.touch = :demon_jump_touch
          fwd, = Util.makevectors(m.angles_y)
          m.origin = m.origin + Math::Vec3.new(0.0, 0.0, 1.0)
          m.velocity = fwd * 600.0 + Math::Vec3.new(0.0, 0.0, 250.0)
          m.flags &= ~FL_ONGROUND if (m.flags & FL_ONGROUND) != 0
        end
        state(:demon1_jump5, :leap5, :demon1_jump6)
        state(:demon1_jump6, :leap6, :demon1_jump7)
        state(:demon1_jump7, :leap7, :demon1_jump8)
        state(:demon1_jump8, :leap8, :demon1_jump9)
        state(:demon1_jump9, :leap9, :demon1_jump10)
        # If three seconds pass, assume the demon is stuck and jump again.
        state(:demon1_jump10, :leap10, :demon1_jump1) do |m, w|
          m.nextthink = w.game_time + 3.0
        end
        state(:demon1_jump11, :leap11, :demon1_jump12)
        state(:demon1_jump12, :leap12, :demon1_run1)

        sequence(:demon1_atta, :attacka, 15, then_state: :demon1_run1,
                 args: [4, 0, 0, 1, 2, 1, 6, 8, 4, 2, nil, 5, 8, 4, 4]) do |m, w, d|
          Fight.ai_charge(m, d, w) if d
        end
        state(:demon1_atta5, :attacka5, :demon1_atta6) do |m, w|
          Fight.ai_charge(m, 2, w)
          Demon.melee(m, 200.0, w)
        end
        state(:demon1_atta11, :attacka11, :demon1_atta12) do |m, w|
          Demon.melee(m, -200.0, w)
        end

        sequence(:demon1_pain, :pain, 6, then_state: :demon1_run1)

        sequence(:demon1_die, :death, 9, then_state: :demon1_die9)
        state(:demon1_die1, :death1, :demon1_die2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "demon/ddeath.wav")
        end
        state(:demon1_die6, :death6, :demon1_die7) { |m, _w| m.solid = SOLID_NOT }

        th :stand, :demon1_stand1
        th :walk, :demon1_walk1
        th :run, :demon1_run1
        # demon.qc Demon_MeleeAttack (one of two attacks)
        th :melee, proc { |m, w| Monsters.run_state(m, :demon1_atta1, w) }
        th :missile, :demon1_jump1 # jump attack

        class << self
          # demon.qc Demon_Melee: ldmg = 10 + 5*random()
          def melee(m, side, w)
            Fight.ai_face(m, w)
            Physics::MonsterMove.walk_move(m, m.ideal_yaw, 12.0, w) # allow a little closing
            return unless m.enemy

            delta = m.enemy.origin - m.origin
            return if delta.length > 100.0
            return unless Combat.can_damage(m, m.enemy, w)

            w.play_sound(m, CHAN_WEAPON, "demon/dhit2.wav")
            ldmg = 10.0 + 5.0 * w.random
            Monsters.damage_target(m, m.enemy, ldmg, w)

            fwd, right, = Util.makevectors(m.angles_y)
            w.spawn_meat_spray(origin: m.origin + fwd * 16.0,
                               velocity: right * side)
          end

          # demon.qc Demon_JumpTouch: ldmg = 40 + 10*random() above 400 u/s.
          def demon_jump_touch(m, other, w)
            return if m.health <= 0

            if other && Monsters.target_takes_damage?(other) &&
               m.velocity.length > 400.0
              ldmg = 40.0 + 10.0 * w.random
              Monsters.damage_target(m, other, ldmg, w)
            end

            unless Physics::MonsterMove.check_bottom(m, w)
              if (m.flags & FL_ONGROUND) != 0
                # Jump randomly to not get hung up.
                m.touch = nil
                m.think = :demon1_jump1
                m.nextthink = w.game_time + 0.1
              end
              return # not on ground yet
            end

            m.touch = nil
            m.think = :demon1_jump11
            m.nextthink = w.game_time + 0.1
          end

          # demon.qc demon1_pain: no pain frames while leaping; 1s throttle;
          # random()*200 flinch gate.
          def th_pain(m, _attacker, damage, w)
            return if m.touch == :demon_jump_touch
            return if m.pain_finished > w.game_time

            m.pain_finished = w.game_time + 1.0
            w.play_sound(m, CHAN_VOICE, "demon/dpain1.wav")
            return if w.random * 200.0 > damage # didn't flinch

            Monsters.run_state(m, :demon1_pain1, w)
          end

          # demon.qc demon_die: gib below -80.
          def th_die(m, w)
            if m.health < -80.0
              w.play_sound(m, CHAN_VOICE, "player/udeath.wav")
              Combat.throw_head(m, "progs/h_demon.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib1.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib1.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib1.mdl", m.health, w)
              return
            end

            Monsters.run_state(m, :demon1_die1, w)
          end

          # demon.qc CheckDemonMelee
          def check_demon_melee(m, _w)
            if m.enemy_range == RANGE_MELEE
              # FIXME (original): check can reach
              m.attack_state = AS_MELEE
              return true
            end
            false
          end

          # demon.qc CheckDemonJump
          def check_demon_jump(m, w)
            enemy = m.enemy
            return false if m.origin.z + m.mins.z >
                            enemy.origin.z + enemy.mins.z + 0.75 * enemy.size_z
            return false if m.origin.z + m.maxs.z <
                            enemy.origin.z + enemy.mins.z + 0.25 * enemy.size_z

            dist = enemy.origin - m.origin
            dist = Math::Vec3.new(dist.x, dist.y, 0.0)
            d = dist.length
            return false if d < 100.0
            return false if d > 200.0 && w.random < 0.9

            true
          end

          # demon.qc DemonCheckAttack
          def check_attack(m, w)
            # If close enough for slashing, go for it.
            if check_demon_melee(m, w)
              m.attack_state = AS_MELEE
              return true
            end

            if check_demon_jump(m, w)
              m.attack_state = AS_MISSILE
              w.play_sound(m, CHAN_VOICE, "demon/djump.wav")
              return true
            end

            false
          end

          # demon.qc monster_demon1 spawn function (VEC_HULL2 box).
          def spawn(m, w)
            m.solid = SOLID_SLIDEBOX
            m.movetype = MOVETYPE_STEP
            m.mins = Math::Vec3.new(-32.0, -32.0, -24.0)
            m.maxs = Math::Vec3.new(32.0, 32.0, 64.0)
            m.health = 300.0
            Ai.walkmonster_start(m, w)
          end
        end
      end

      Monsters.register(Demon)
    end
  end
end
