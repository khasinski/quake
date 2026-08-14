# frozen_string_literal: true

module Quake
  module Physics
    # Port of WinQuake sv_move.c (monster movement) plus the monster-related
    # builtins from pr_cmds.c (PF_changeyaw, PF_walkmove, PF_droptofloor).
    #
    # Operates on duck-typed "movers" (see Quake::Game::Monsters::MonsterState):
    #   origin / origin=   Vec3 (entity center)
    #   mins / maxs        Vec3 bounding box
    #   flags / flags=     Integer (FL_* bits below)
    #   angles_y/angles_y= Float yaw in degrees
    #   ideal_yaw/=        Float
    #   yaw_speed          Float (degrees per think)
    #   enemy              nil or object responding to #origin
    #   goalentity         nil or object responding to #origin/#mins/#maxs
    #
    # and a world context responding to:
    #   trace_box(mover, p1, p2)  -> TraceResult (SV_Move through the hull
    #                                selected for the mover's box size)
    #   trace_point(p1, p2)       -> TraceResult (hull 0 / MOVE_NOMONSTERS)
    #   point_contents(p)         -> CONTENTS_* integer
    #   random                    -> Float in [0, 1)
    module MonsterMove
      STEP_SIZE = 18.0 # sv_move.c STEPSIZE
      DI_NODIR = -1.0  # sv_move.c

      # defs.qc flag bits
      FL_FLY = 1
      FL_SWIM = 2
      FL_ONGROUND = 512
      FL_PARTIALGROUND = 1024

      # world.c SV_HullForEntity: pick the world clipping hull by the size of
      # the moving box.  <3 wide uses the point hull, <=32 the player hull
      # (soldier/zombie/wizard 32x32 boxes), else the 64-wide hull 2
      # (dog/demon/shambler).
      def self.hull_for_size(mins, maxs)
        size_x = maxs.x - mins.x
        if size_x < 3
          0
        elsif size_x <= 32
          1
        else
          2
        end
      end

      # ai.qc anglemod (also in mathlib.c)
      def self.anglemod(v)
        v -= 360.0 while v >= 360.0
        v += 360.0 while v.negative?
        v
      end

      # pr_cmds.c PF_changeyaw: turn angles_y towards ideal_yaw by at most
      # yaw_speed degrees.
      def self.change_yaw(ent)
        current = anglemod(ent.angles_y)
        ideal = ent.ideal_yaw
        speed = ent.yaw_speed
        return if current == ideal

        move = ideal - current
        if ideal > current
          move -= 360.0 if move >= 180.0
        elsif move <= -180.0
          move += 360.0
        end
        if move.positive?
          move = speed if move > speed
        elsif move < -speed
          move = -speed
        end
        ent.angles_y = anglemod(current + move)
      end

      # sv_move.c SV_CheckBottom: returns false if any part of the bottom of
      # the entity is off an edge that is not a staircase.
      def self.check_bottom(ent, world)
        mins = ent.origin + ent.mins
        maxs = ent.origin + ent.maxs

        # If all of the points under the corners are solid world, don't bother
        # with the tougher checks.
        z = mins.z - 1.0
        easy = [0, 1].all? do |x|
          [0, 1].all? do |y|
            pt = Math::Vec3.new(x == 1 ? maxs.x : mins.x,
                                y == 1 ? maxs.y : mins.y, z)
            world.point_contents(pt) == CONTENTS_SOLID
          end
        end
        return true if easy

        # Check it for real: the midpoint must be within STEPSIZE*2 of the
        # bottom...
        start_z = mins.z
        cx = (mins.x + maxs.x) * 0.5
        cy = (mins.y + maxs.y) * 0.5
        stop_z = start_z - 2.0 * STEP_SIZE
        trace = world.trace_point(Math::Vec3.new(cx, cy, start_z),
                                  Math::Vec3.new(cx, cy, stop_z))
        return false if trace.fraction == 1.0

        mid = bottom = trace.end_pos.z

        # ...and the corners must be within STEPSIZE of the midpoint.
        [0, 1].each do |x|
          [0, 1].each do |y|
            px = x == 1 ? maxs.x : mins.x
            py = y == 1 ? maxs.y : mins.y
            tr = world.trace_point(Math::Vec3.new(px, py, start_z),
                                   Math::Vec3.new(px, py, stop_z))
            bottom = tr.end_pos.z if tr.fraction != 1.0 && tr.end_pos.z > bottom
            return false if tr.fraction == 1.0 || mid - tr.end_pos.z > STEP_SIZE
          end
        end
        true
      end

      # sv_move.c SV_movestep: the move will be adjusted for slopes and
      # stairs, but if the move isn't possible, no move is done and false is
      # returned.
      def self.move_step(ent, move, world)
        oldorg = ent.origin

        # Flying/swimming monsters don't step up.
        if (ent.flags & (FL_SWIM | FL_FLY)) != 0
          enemy = ent.enemy
          2.times do |i|
            neworg = ent.origin + move
            if i.zero? && enemy
              dz = ent.origin.z - enemy.origin.z
              nz = neworg.z
              nz -= 8.0 if dz > 40.0
              nz += 8.0 if dz < 30.0
              neworg = Math::Vec3.new(neworg.x, neworg.y, nz)
            end
            trace = world.trace_box(ent, ent.origin, neworg)
            if trace.fraction == 1.0
              if (ent.flags & FL_SWIM) != 0 &&
                 world.point_contents(trace.end_pos) == CONTENTS_EMPTY
                return false # swim monster left water
              end

              ent.origin = trace.end_pos
              return true
            end
            break unless enemy
          end
          return false
        end

        # Push down from a step height above the wished position.
        neworg = ent.origin + move
        neworg = Math::Vec3.new(neworg.x, neworg.y, neworg.z + STEP_SIZE)
        endpos = Math::Vec3.new(neworg.x, neworg.y, neworg.z - STEP_SIZE * 2.0)

        trace = world.trace_box(ent, neworg, endpos)
        return false if trace.all_solid

        if trace.start_solid
          neworg = Math::Vec3.new(neworg.x, neworg.y, neworg.z - STEP_SIZE)
          trace = world.trace_box(ent, neworg, endpos)
          return false if trace.all_solid || trace.start_solid
        end

        if trace.fraction == 1.0
          # If the monster had the ground pulled out, go ahead and fall.
          if (ent.flags & FL_PARTIALGROUND) != 0
            ent.origin = ent.origin + move
            ent.flags &= ~FL_ONGROUND
            return true
          end
          return false # walked off an edge
        end

        # Check point traces down for dangling corners.
        ent.origin = trace.end_pos
        unless check_bottom(ent, world)
          if (ent.flags & FL_PARTIALGROUND) != 0
            # Entity had floor mostly pulled out from underneath it and is
            # trying to correct.
            return true
          end
          ent.origin = oldorg
          return false
        end

        ent.flags &= ~FL_PARTIALGROUND if (ent.flags & FL_PARTIALGROUND) != 0
        true # the move is ok
      end

      # sv_move.c SV_StepDirection: turns to the movement direction, and
      # walks the current distance if facing it.
      def self.step_direction(ent, yaw, dist, world)
        ent.ideal_yaw = yaw
        change_yaw(ent)

        rad = yaw * ::Math::PI * 2.0 / 360.0
        move = Math::Vec3.new(::Math.cos(rad) * dist, ::Math.sin(rad) * dist, 0.0)

        oldorigin = ent.origin
        if move_step(ent, move, world)
          delta = ent.angles_y - ent.ideal_yaw
          if delta > 45.0 && delta < 315.0
            # Not turned far enough, so don't take the step.
            ent.origin = oldorigin
          end
          return true
        end
        false
      end

      # sv_move.c SV_FixCheckBottom
      def self.fix_check_bottom(ent)
        ent.flags |= FL_PARTIALGROUND
      end

      # sv_move.c SV_NewChaseDir
      def self.new_chase_dir(actor, goal, dist, world)
        olddir = anglemod((actor.ideal_yaw / 45.0).to_i * 45.0)
        turnaround = anglemod(olddir - 180.0)

        deltax = goal.origin.x - actor.origin.x
        deltay = goal.origin.y - actor.origin.y
        d1 = if deltax > 10.0
               0.0
             elsif deltax < -10.0
               180.0
             else
               DI_NODIR
             end
        d2 = if deltay < -10.0
               270.0
             elsif deltay > 10.0
               90.0
             else
               DI_NODIR
             end

        # Try direct route (215 is the original's typo for 225 -- kept).
        if d1 != DI_NODIR && d2 != DI_NODIR
          tdir = if d1.zero?
                   d2 == 90.0 ? 45.0 : 315.0
                 else
                   d2 == 90.0 ? 135.0 : 215.0
                 end
          return if tdir != turnaround && step_direction(actor, tdir, dist, world)
        end

        # Try other directions.
        if ((rand_int(world) & 3) & 1) != 0 || deltay.abs > deltax.abs
          d1, d2 = d2, d1
        end

        return if d1 != DI_NODIR && d1 != turnaround &&
                  step_direction(actor, d1, dist, world)
        return if d2 != DI_NODIR && d2 != turnaround &&
                  step_direction(actor, d2, dist, world)

        # There is no direct path to the player, so pick another direction.
        return if olddir != DI_NODIR && step_direction(actor, olddir, dist, world)

        # Randomly determine direction of search.
        if (rand_int(world) & 1) != 0
          tdir = 0.0
          while tdir <= 315.0
            return if tdir != turnaround && step_direction(actor, tdir, dist, world)

            tdir += 45.0
          end
        else
          tdir = 315.0
          while tdir >= 0.0
            return if tdir != turnaround && step_direction(actor, tdir, dist, world)

            tdir -= 45.0
          end
        end

        return if turnaround != DI_NODIR &&
                  step_direction(actor, turnaround, dist, world)

        actor.ideal_yaw = olddir # can't move

        # If a bridge was pulled out from underneath a monster, it may not
        # have a valid standing position at all.
        fix_check_bottom(actor) unless check_bottom(actor, world)
      end

      # sv_move.c SV_CloseEnough
      def self.close_enough(ent, goal, dist)
        ent_min = ent.origin + ent.mins
        ent_max = ent.origin + ent.maxs
        goal_min = goal.origin + goal.mins
        goal_max = goal.origin + goal.maxs
        %i[x y z].each do |axis|
          return false if goal_min.public_send(axis) > ent_max.public_send(axis) + dist
          return false if goal_max.public_send(axis) < ent_min.public_send(axis) - dist
        end
        true
      end

      # sv_move.c SV_MoveToGoal
      def self.move_to_goal(ent, dist, world)
        return false if (ent.flags & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?

        goal = ent.goalentity
        return true unless goal

        # If the next step hits the enemy, return immediately.
        return true if ent.enemy && close_enough(ent, goal, dist)

        # Bump around...
        if (rand_int(world) & 3) == 1 || !step_direction(ent, ent.ideal_yaw, dist, world)
          new_chase_dir(ent, goal, dist, world)
        end
        true
      end

      # pr_cmds.c PF_walkmove
      def self.walk_move(ent, yaw, dist, world)
        return false if (ent.flags & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?

        rad = yaw * ::Math::PI * 2.0 / 360.0
        move = Math::Vec3.new(::Math.cos(rad) * dist, ::Math.sin(rad) * dist, 0.0)
        move_step(ent, move, world)
      end

      # pr_cmds.c PF_droptofloor: drop up to 256 units to the ground.
      def self.drop_to_floor(ent, world)
        start = ent.origin
        stop = Math::Vec3.new(start.x, start.y, start.z - 256.0)
        trace = world.trace_box(ent, start, stop)
        return false if trace.fraction == 1.0 || trace.all_solid

        ent.origin = trace.end_pos
        ent.flags |= FL_ONGROUND
        true
      end

      # C library rand() stand-in built on the world's injectable random source.
      private_class_method def self.rand_int(world)
        (world.random * 256.0).to_i
      end
    end
  end
end
