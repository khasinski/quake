# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of dog.qc (monster_dog).
      class Dog < Definition
        classname "monster_dog"

        # $frame lists from dog.qc (frame 0 = attack1).
        frame_seq :attack, 8   # 0..7
        frame_seq :death, 9    # 8..16
        frame_seq :deathb, 9   # 17..25
        frame_seq :pain, 6     # 26..31
        frame_seq :painb, 16   # 32..47
        frame_seq :run, 12     # 48..59
        frame_seq :leap, 9     # 60..68
        frame_seq :stand, 9    # 69..77
        frame_seq :walk, 8     # 78..85

        sequence(:dog_stand, :stand, 9) { |m, w| Ai.ai_stand(m, w) }

        sequence(:dog_walk, :walk, 8) { |m, w| Ai.ai_walk(m, 8, w) }
        state(:dog_walk1, :walk1, :dog_walk2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "dog/idle.wav", 1.0, :idle) if w.random < 0.2
          Ai.ai_walk(m, 8, w)
        end

        sequence(:dog_run, :run, 12,
                 args: [16, 32, 32, 20, 64, 32, 16, 32, 32, 20, 64, 32]) do |m, w, d|
          Ai.ai_run(m, d, w)
        end
        state(:dog_run1, :run1, :dog_run2) do |m, w|
          w.play_sound(m, CHAN_VOICE, "dog/idle.wav", 1.0, :idle) if w.random < 0.2
          Ai.ai_run(m, 16, w)
        end

        sequence(:dog_atta, :attack, 8, then_state: :dog_run1) do |m, w|
          Fight.ai_charge(m, 10, w)
        end
        state(:dog_atta4, :attack4, :dog_atta5) do |m, w|
          w.play_sound(m, CHAN_VOICE, "dog/dattack1.wav")
          Dog.dog_bite(m, w)
        end

        sequence(:dog_leap, :leap, 9, then_state: :dog_leap9)
        state(:dog_leap1, :leap1, :dog_leap2) { |m, w| Fight.ai_face(m, w) }
        state(:dog_leap2, :leap2, :dog_leap3) do |m, w|
          Fight.ai_face(m, w)
          m.touch = :dog_jump_touch
          fwd, = Util.makevectors(m.angles_y)
          m.origin = m.origin + Math::Vec3.new(0.0, 0.0, 1.0)
          m.velocity = fwd * 300.0 + Math::Vec3.new(0.0, 0.0, 200.0)
          m.flags &= ~FL_ONGROUND if (m.flags & FL_ONGROUND) != 0
        end

        sequence(:dog_pain, :pain, 6, then_state: :dog_run1)

        sequence(:dog_painb, :painb, 16, then_state: :dog_run1)
        state(:dog_painb3, :painb3, :dog_painb4) { |m, w| Ai.ai_pain(m, 4, w) }
        state(:dog_painb4, :painb4, :dog_painb5) { |m, w| Ai.ai_pain(m, 12, w) }
        state(:dog_painb5, :painb5, :dog_painb6) { |m, w| Ai.ai_pain(m, 12, w) }
        state(:dog_painb6, :painb6, :dog_painb7) { |m, w| Ai.ai_pain(m, 2, w) }
        state(:dog_painb8, :painb8, :dog_painb9) { |m, w| Ai.ai_pain(m, 4, w) }
        state(:dog_painb10, :painb10, :dog_painb11) { |m, w| Ai.ai_pain(m, 10, w) }

        sequence(:dog_die, :death, 9, then_state: :dog_die9)
        sequence(:dog_dieb, :deathb, 9, then_state: :dog_dieb9)

        th :stand, :dog_stand1
        th :walk, :dog_walk1
        th :run, :dog_run1
        th :melee, :dog_atta1
        th :missile, :dog_leap1

        class << self
          # dog.qc dog_bite
          def dog_bite(m, w)
            return unless m.enemy

            Fight.ai_charge(m, 10, w)
            return unless Combat.can_damage(m, m.enemy, w)

            delta = m.enemy.origin - m.origin
            return if delta.length > 100.0

            ldmg = (w.random + w.random + w.random) * 8.0
            Monsters.damage_target(m, m.enemy, ldmg, w)
          end

          # dog.qc Dog_JumpTouch
          def dog_jump_touch(m, other, w)
            return if m.health <= 0

            if other && Monsters.target_takes_damage?(other) &&
               m.velocity.length > 300.0
              ldmg = 10.0 + 10.0 * w.random
              Monsters.damage_target(m, other, ldmg, w)
            end

            unless Physics::MonsterMove.check_bottom(m, w)
              if (m.flags & FL_ONGROUND) != 0
                # Jump randomly to not get hung up.
                m.touch = nil
                m.think = :dog_leap1
                m.nextthink = w.game_time + 0.1
              end
              return # not on ground yet
            end

            m.touch = nil
            m.think = :dog_run1
            m.nextthink = w.game_time + 0.1
          end

          # dog.qc dog_pain
          def th_pain(m, _attacker, _damage, w)
            w.play_sound(m, CHAN_VOICE, "dog/dpain1.wav")
            if w.random > 0.5
              Monsters.run_state(m, :dog_pain1, w)
            else
              Monsters.run_state(m, :dog_painb1, w)
            end
          end

          # dog.qc dog_die
          def th_die(m, w)
            # Check for gib.
            if m.health < -35.0
              w.play_sound(m, CHAN_VOICE, "player/udeath.wav")
              Combat.throw_gib(m, "progs/gib3.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib3.mdl", m.health, w)
              Combat.throw_gib(m, "progs/gib3.mdl", m.health, w)
              Combat.throw_head(m, "progs/h_dog.mdl", m.health, w)
              return
            end

            # Regular death.
            w.play_sound(m, CHAN_VOICE, "dog/ddeath.wav")
            m.solid = SOLID_NOT
            if w.random > 0.5
              Monsters.run_state(m, :dog_die1, w)
            else
              Monsters.run_state(m, :dog_dieb1, w)
            end
          end

          # dog.qc CheckDogMelee: returns true if a melee attack would hit
          # right now.
          def check_dog_melee(m, _w)
            if m.enemy_range == RANGE_MELEE
              # FIXME (original): check can reach
              m.attack_state = AS_MELEE
              return true
            end
            false
          end

          # dog.qc CheckDogJump
          def check_dog_jump(m, _w)
            enemy = m.enemy
            return false if m.origin.z + m.mins.z >
                            enemy.origin.z + enemy.mins.z + 0.75 * enemy.size_z
            return false if m.origin.z + m.maxs.z <
                            enemy.origin.z + enemy.mins.z + 0.25 * enemy.size_z

            dist = enemy.origin - m.origin
            dist = Math::Vec3.new(dist.x, dist.y, 0.0)
            d = dist.length
            return false if d < 80.0
            return false if d > 150.0

            true
          end

          # dog.qc DogCheckAttack
          def check_attack(m, w)
            # If close enough for slashing, go for it.
            if check_dog_melee(m, w)
              m.attack_state = AS_MELEE
              return true
            end

            if check_dog_jump(m, w)
              m.attack_state = AS_MISSILE
              return true
            end

            false
          end

          # dog.qc monster_dog spawn function.
          def spawn(m, w)
            m.solid = SOLID_SLIDEBOX
            m.movetype = MOVETYPE_STEP
            m.mins = Math::Vec3.new(-32.0, -32.0, -24.0)
            m.maxs = Math::Vec3.new(32.0, 32.0, 40.0)
            m.health = 25.0
            Ai.walkmonster_start(m, w)
          end
        end
      end

      Monsters.register(Dog)
    end
  end
end
