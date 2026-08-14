# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Port of ai.qc (perception, standing/walking/running states, target
      # acquisition) and the monsters.qc *_start spawn helpers.
      module Ai
        MonsterMove = Physics::MonsterMove

        # Wrapper for goal entities (path_corner Quake::Entity objects) so
        # sv_move's SV_CloseEnough / trigger-touch code can treat them
        # uniformly.  path_corner boxes are +/-8 (ai.qc movetarget_f).
        class Goal
          CORNER_MINS = Math::Vec3.new(-8.0, -8.0, -8.0)
          CORNER_MAXS = Math::Vec3.new(8.0, 8.0, 8.0)

          attr_reader :entity

          def initialize(entity)
            @entity = entity
          end

          def origin = entity.position
          def mins = CORNER_MINS
          def maxs = CORNER_MAXS
          def absmin = origin + mins
          def absmax = origin + maxs
          def classname = entity.classname
          def target = entity.target

          def path_corner?
            entity.classname == "path_corner"
          end
        end

        module_function

        # ---- perception (ai.qc) ------------------------------------------

        # ai.qc range(): categorize distance eye-to-eye.
        def range(m, targ, _w = nil)
          spot1 = m.origin + m.view_ofs
          spot2 = targ.origin + targ.view_ofs
          r = (spot1 - spot2).length
          return RANGE_MELEE if r < 120.0
          return RANGE_NEAR if r < 500.0
          return RANGE_MID if r < 1000.0

          RANGE_FAR
        end

        # ai.qc visible(): traceline through other monsters (TRUE flag);
        # blocked by walls or a sight line crossing water contents.
        def visible(m, targ, w)
          spot1 = m.origin + m.view_ofs
          spot2 = targ.origin + targ.view_ofs
          tr = w.trace_point(spot1, spot2)
          return false if tr.in_open && tr.in_water # sight line crossed contents

          tr.fraction == 1.0
        end

        # ai.qc infront()
        def infront(m, targ)
          forward, = Util.makevectors(m.angles_y)
          vec = (targ.origin - m.origin).normalize
          vec.dot(forward) > 0.3
        end

        def change_yaw(m)
          MonsterMove.change_yaw(m)
        end

        # ---- target acquisition (ai.qc) ----------------------------------

        # ai.qc HuntTarget
        def hunt_target(m, w)
          m.goalentity = m.enemy
          m.think = m.monster_class.run_state_name
          m.ideal_yaw = Util.vectoyaw(m.enemy.origin - m.origin)
          m.nextthink = w.game_time + 0.1
          Fight.sub_attack_finished(m, 1.0, w) # wait a while before first attack
        end

        # ai.qc SightSound (episode 1 shareware classes)
        SIGHT_SOUNDS = {
          "monster_shambler" => "shambler/ssight.wav",
          "monster_demon1" => "demon/sight2.wav",
          "monster_wizard" => "wizard/wsight.wav",
          "monster_zombie" => "zombie/z_idle.wav",
          "monster_dog" => "dog/dsight.wav",
          "monster_army" => "soldier/sight1.wav"
        }.freeze

        def sight_sound(m, w)
          sound = SIGHT_SOUNDS[m.classname]
          w.play_sound(m, CHAN_VOICE, sound, 1.0, :norm) if sound
        end

        # ai.qc FoundTarget
        def found_target(m, w)
          if m.enemy && m.enemy.classname == "player"
            # Let other monsters see this monster for a while.
            w.sight_entity = m
            w.sight_entity_time = w.game_time
          end
          m.show_hostile = w.game_time + 1.0 # wake up other monsters
          sight_sound(m, w)
          hunt_target(m, w)
        end

        # ai.qc FindTarget: returns true if an enemy was sighted.
        def find_target(m, w)
          # spawnflags & 3 is the original's crucified-zombie ambush hack.
          if w.sight_entity && w.sight_entity_time >= w.game_time - 0.1 &&
             (m.spawnflags & 3).zero?
            client = w.sight_entity
            return false if client.enemy == m.enemy
          else
            client = w.checkclient(m)
            return false unless client # current check entity isn't in PVS
          end

          return false if client.equal?(m.enemy)
          return false if (client.flags.to_i & FL_NOTARGET) != 0
          return false if (client.items.to_i & IT_INVISIBILITY) != 0

          r = range(m, client)
          return false if r == RANGE_FAR
          return false unless visible(m, client, w)

          if r == RANGE_NEAR
            return false if client.show_hostile.to_f < w.game_time && !infront(m, client)
          elsif r == RANGE_MID
            return false unless infront(m, client)
          end

          # Got one.
          m.enemy = client
          if m.enemy.classname != "player"
            m.enemy = m.enemy.enemy
            if m.enemy.nil? || m.enemy.classname != "player"
              m.enemy = nil
              return false
            end
          end

          found_target(m, w)
          true
        end

        # ---- movement helpers (ai.qc) ------------------------------------

        def ai_forward(m, dist, w)
          MonsterMove.walk_move(m, m.angles_y, dist, w)
        end

        def ai_back(m, dist, w)
          MonsterMove.walk_move(m, m.angles_y + 180.0, dist, w)
        end

        # ai.qc ai_pain: stagger back a bit
        def ai_pain(m, dist, w)
          ai_back(m, dist, w)
        end

        def ai_painforward(m, dist, w)
          MonsterMove.walk_move(m, m.ideal_yaw, dist, w)
        end

        # ai.qc ai_walk: the monster is walking its beat
        def ai_walk(m, dist, w)
          m.movedist = dist
          return if find_target(m, w) # check for noticing a player

          MonsterMove.move_to_goal(m, dist, w)
        end

        # ai.qc ai_stand
        def ai_stand(m, w)
          return if find_target(m, w)

          if w.game_time > m.pausetime
            m.monster_class.th_walk(m, w)
            return
          end
          # change angle slightly
        end

        # ai.qc ai_turn: don't move, but turn towards ideal_yaw
        def ai_turn(m, w)
          return if find_target(m, w)

          change_yaw(m)
        end

        # ai.qc FacingIdeal
        def facing_ideal?(m)
          delta = Util.anglemod(m.angles_y - m.ideal_yaw)
          !(delta > 45.0 && delta < 315.0)
        end

        # ai.qc CheckAnyAttack
        def check_any_attack(m, w)
          return false unless m.enemy_vis

          mc = m.monster_class
          if mc.respond_to?(:check_attack)
            mc.check_attack(m, w)
          else
            Fight.check_attack(m, w)
          end
        end

        # ai.qc ai_run_melee: turn and close until within an angle to launch
        # a melee attack
        def ai_run_melee(m, w)
          m.ideal_yaw = m.enemy_yaw
          change_yaw(m)
          return unless facing_ideal?(m)

          m.monster_class.th_melee(m, w)
          m.attack_state = AS_STRAIGHT
        end

        # ai.qc ai_run_missile
        def ai_run_missile(m, w)
          m.ideal_yaw = m.enemy_yaw
          change_yaw(m)
          return unless facing_ideal?(m)

          m.monster_class.th_missile(m, w)
          m.attack_state = AS_STRAIGHT
        end

        # ai.qc ai_run_slide: strafe sideways, but stay at approximately the
        # same range
        def ai_run_slide(m, w)
          m.ideal_yaw = m.enemy_yaw
          change_yaw(m)
          ofs = m.lefty != 0 ? 90.0 : -90.0
          return if MonsterMove.walk_move(m, m.ideal_yaw + ofs, m.movedist, w)

          m.lefty = 1 - m.lefty
          MonsterMove.walk_move(m, m.ideal_yaw - ofs, m.movedist, w)
        end

        # ai.qc ai_run: the monster has an enemy it is trying to kill
        def ai_run(m, dist, w)
          m.movedist = dist

          # See if the enemy is dead.
          if m.enemy.nil? || m.enemy.health.to_f <= 0
            m.enemy = nil
            # FIXME (original): look all around for other targets
            if m.oldenemy && m.oldenemy.health.to_f.positive?
              m.enemy = m.oldenemy
              hunt_target(m, w)
            else
              if m.movetarget
                m.monster_class.th_walk(m, w)
              else
                m.monster_class.th_stand(m, w)
              end
              return
            end
          end

          m.show_hostile = w.game_time + 1.0 # wake up other monsters

          # Check knowledge of enemy.
          m.enemy_vis = visible(m, m.enemy, w)
          m.search_time = w.game_time + 5.0 if m.enemy_vis

          # Look for other coop players.
          if w.coop.to_i != 0 && m.search_time < w.game_time
            return if find_target(m, w)
          end

          m.enemy_infront = infront(m, m.enemy)
          m.enemy_range = range(m, m.enemy)
          m.enemy_yaw = Util.vectoyaw(m.enemy.origin - m.origin)

          if m.attack_state == AS_MISSILE
            ai_run_missile(m, w)
            return
          end
          if m.attack_state == AS_MELEE
            ai_run_melee(m, w)
            return
          end

          return if check_any_attack(m, w) # beginning an attack

          if m.attack_state == AS_SLIDING
            ai_run_slide(m, w)
            return
          end

          # Head straight in.
          MonsterMove.move_to_goal(m, dist, w)
        end

        # ---- spawn helpers (monsters.qc) ---------------------------------

        # monsters.qc walkmonster_start: delay drop to floor to make sure all
        # doors have been spawned; spread think times so they don't all
        # happen at the same time.
        def walkmonster_start(m, w)
          m.nextthink = w.game_time + 0.1 + w.random * 0.5
          m.think = :__walkmonster_start_go
          w.total_monsters += 1
        end

        # monsters.qc walkmonster_start_go
        def walkmonster_start_go(m, w)
          m.origin = m.origin + Math::Vec3.new(0.0, 0.0, 1.0) # raise off floor a bit
          MonsterMove.drop_to_floor(m, w)

          unless MonsterMove.walk_move(m, 0.0, 0.0, w)
            w.dprint("walkmonster in wall at: #{m.origin.to_a}")
          end

          m.takedamage = DAMAGE_AIM
          m.ideal_yaw = m.angles_y
          m.yaw_speed = 20.0 if m.yaw_speed.zero?
          m.view_ofs = Math::Vec3.new(0.0, 0.0, 25.0)
          m.flags |= FL_MONSTER

          start_goal_setup(m, w)

          # Spread think times so they don't all happen at same time.
          m.nextthink += w.random * 0.5
        end

        # monsters.qc flymonster_start
        def flymonster_start(m, w)
          m.nextthink = w.game_time + 0.1 + w.random * 0.5
          m.think = :__flymonster_start_go
          w.total_monsters += 1
        end

        # monsters.qc flymonster_start_go
        def flymonster_start_go(m, w)
          m.takedamage = DAMAGE_AIM
          m.ideal_yaw = m.angles_y
          m.yaw_speed = 10.0 if m.yaw_speed.zero?
          m.view_ofs = Math::Vec3.new(0.0, 0.0, 25.0)
          m.flags |= FL_FLY
          m.flags |= FL_MONSTER

          unless MonsterMove.walk_move(m, 0.0, 0.0, w)
            w.dprint("flymonster in wall at: #{m.origin.to_a}")
          end

          start_goal_setup(m, w)
        end

        # monsters.qc swimmonster_start (for later registered swim monsters)
        def swimmonster_start(m, w)
          m.nextthink = w.game_time + 0.1 + w.random * 0.5
          m.think = :__swimmonster_start_go
          w.total_monsters += 1
        end

        # monsters.qc swimmonster_start_go (keeps the original's duplicate
        # total_monsters increment)
        def swimmonster_start_go(m, w)
          m.takedamage = DAMAGE_AIM
          w.total_monsters += 1
          m.ideal_yaw = m.angles_y
          m.yaw_speed = 10.0 if m.yaw_speed.zero?
          m.view_ofs = Math::Vec3.new(0.0, 0.0, 10.0)
          m.flags |= FL_SWIM
          m.flags |= FL_MONSTER

          if m.target && !m.target.empty?
            tgt = w.find_targetname(m.target)
            if tgt
              m.goalentity = m.movetarget = Goal.new(tgt)
              m.ideal_yaw = Util.vectoyaw(m.goalentity.origin - m.origin)
              m.monster_class.th_walk(m, w)
            else
              w.dprint("Monster can't find target at #{m.origin.to_a}")
              m.pausetime = 99_999_999.0
              m.monster_class.th_stand(m, w)
            end
          else
            m.pausetime = 99_999_999.0
            m.monster_class.th_stand(m, w)
          end

          m.nextthink += w.random * 0.5
        end

        # Shared target/movetarget setup from walkmonster_start_go /
        # flymonster_start_go.
        def start_goal_setup(m, w)
          if m.target && !m.target.empty?
            tgt = w.find_targetname(m.target)
            if tgt
              m.goalentity = m.movetarget = Goal.new(tgt)
              m.ideal_yaw = Util.vectoyaw(m.goalentity.origin - m.origin)
            else
              # this used to be an objerror
              w.dprint("Monster can't find target at #{m.origin.to_a}")
            end
            if m.movetarget && m.movetarget.classname == "path_corner"
              m.monster_class.th_walk(m, w)
            else
              m.pausetime = 99_999_999.0
            end
            # v1.06 quirk: missing braces around the else body make
            # th_stand() run even after th_walk(); pausetime stays 0 for
            # path patrols, so ai_stand hands control back to th_walk on the
            # very next think.
            m.monster_class.th_stand(m, w)
          else
            m.pausetime = 99_999_999.0
            m.monster_class.th_stand(m, w)
          end
        end
      end
    end
  end
end
