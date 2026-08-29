# frozen_string_literal: true

require_relative "physics"
require_relative "../progs/builtins"

module Quake
  module Server
    # Monster movement (ref/id-quake/WinQuake/sv_move.c, plus the PF_walkmove /
    # PF_droptofloor / PF_changeyaw bodies from pr_cmds.c that belong with it).
    #
    # The server object is the same host Physics takes: it answers vm, edicts,
    # world, program, time and frametime.
    class MonsterMove
      # sv_move.c:34
      STEPSIZE = 18.0
      # sv_move.c:285
      DI_NODIR = -1.0
      # the four bottom corners, in the x-outer/y-inner order of sv_move.c:60
      CORNERS = [[0, 0], [0, 1], [1, 0], [1, 1]].freeze

      attr_reader :server
      attr_accessor :rng

      def initialize(server, rng: Random)
        @server = server
        @rng = rng
      end

      # =====================================================================
      # SV_CheckBottom (sv_move.c:45-101)
      #
      # Returns false if any part of the bottom of the entity is off an edge
      # that is not a staircase.
      # =====================================================================
      def check_bottom(ent)
        origin = ent.origin
        emins = ent.mins
        emaxs = ent.maxs
        mins = [origin[0] + emins[0], origin[1] + emins[1], origin[2] + emins[2]]
        maxs = [origin[0] + emaxs[0], origin[1] + emaxs[1], origin[2] + emaxs[2]]

        # if all of the points under the corners are solid world, don't bother
        # with the tougher checks; the corners must be within 16 of the midpoint
        start = [0.0, 0.0, mins[2] - 1]
        easy = CORNERS.all? do |x, y|
          start[0] = x.zero? ? mins[0] : maxs[0]
          start[1] = y.zero? ? mins[1] : maxs[1]
          point_contents(start) == CONTENTS_SOLID
        end
        return true if easy # we got out easy

        # check it for real...
        start = [0.0, 0.0, mins[2]]
        stop = [0.0, 0.0, mins[2] - (2 * STEPSIZE)]

        # the midpoint must be within 16 of the bottom
        start[0] = stop[0] = (mins[0] + maxs[0]) * 0.5
        start[1] = stop[1] = (mins[1] + maxs[1]) * 0.5

        trace = trace_line(start, stop, ent)
        return false if trace.fraction == 1.0

        mid = bottom = trace.endpos[2]

        # the corners must be within 16 of the midpoint
        (0..1).each do |x|
          (0..1).each do |y|
            start[0] = stop[0] = x.zero? ? mins[0] : maxs[0]
            start[1] = stop[1] = y.zero? ? mins[1] : maxs[1]

            trace = trace_line(start, stop, ent)
            if trace.fraction != 1.0 && trace.endpos[2] > bottom
              bottom = trace.endpos[2]
            end
            return false if trace.fraction == 1.0 || mid - trace.endpos[2] > STEPSIZE
          end
        end

        true
      end

      # =====================================================================
      # SV_movestep (sv_move.c:114-219)
      #
      # Called by monster program code.  The move will be adjusted for slopes
      # and stairs, but if the move isn't possible, no move is done, false is
      # returned, and trace_normal is set to the normal of the blocking wall.
      # =====================================================================
      def move_step(entity, move, relink)
        world_edict = @server.edicts.world

        # try the move
        oldorg = entity.origin
        neworg = [oldorg[0] + move[0], oldorg[1] + move[1], oldorg[2] + move[2]]

        # flying monsters don't step up
        if (entity.flags.to_i & (FL_SWIM | FL_FLY)) != 0
          # try one move with vertical motion, then one without
          2.times do |i|
            origin = entity.origin
            neworg = [origin[0] + move[0], origin[1] + move[1],
                      origin[2] + move[2]]
            enemy = @server.edicts[entity.enemy.to_i]
            if i.zero? && enemy && enemy.num != world_edict.num
              dz = origin[2] - enemy.origin[2]
              neworg[2] -= 8 if dz > 40
              neworg[2] += 8 if dz < 30
            end

            trace = trace_move_entity(entity, origin, neworg, :normal)

            if trace.fraction == 1
              # swimming monsters can't leave the water
              if (entity.flags.to_i & FL_SWIM) != 0 &&
                 point_contents(trace.endpos) == CONTENTS_EMPTY
                return false
              end

              entity.origin = trace.endpos
              link_edict(entity, true) if relink
              return true
            end

            break if enemy.nil? || enemy.num == world_edict.num
          end

          return false
        end

        # push down from a step height above the wished position
        neworg[2] += STEPSIZE
        endpos = [neworg[0], neworg[1], neworg[2] - (STEPSIZE * 2)]

        trace = trace_move_entity(entity, neworg, endpos, :normal)
        return false if trace.allsolid

        if trace.startsolid
          neworg[2] -= STEPSIZE
          trace = trace_move_entity(entity, neworg, endpos, :normal)
          return false if trace.allsolid || trace.startsolid
        end

        if trace.fraction == 1
          # if monster had the ground pulled out, go ahead and fall
          if (entity.flags.to_i & FL_PARTIALGROUND) != 0
            origin = entity.origin
            entity.origin = [origin[0] + move[0], origin[1] + move[1],
                             origin[2] + move[2]]
            link_edict(entity, true) if relink
            entity.flags = (entity.flags.to_i & ~FL_ONGROUND).to_f

            return true
          end

          # walked off an edge
          return false
        end

        # check point traces down for dangling corners
        entity.origin = trace.endpos
        unless check_bottom(entity)
          if (entity.flags.to_i & FL_PARTIALGROUND) != 0
            # entity had floor mostly pulled out from underneath it and is
            # trying to correct
            link_edict(entity, true) if relink
            return true
          end
          entity.origin = oldorg
          return false
        end

        # the move is ok, put the entity back on the ground
        if (entity.flags.to_i & FL_PARTIALGROUND) != 0
          entity.flags = (entity.flags.to_i & ~FL_PARTIALGROUND).to_f
        end

        ground = trace.ent
        entity.groundentity = ground ? ground.num : 0
        link_edict(entity, true) if relink

        true
      end

      # PF_walkmove (pr_cmds.c:1229-1263): float(float yaw, float dist)
      # walkmove.  `do_trigger` is C's `relink` argument to SV_movestep.
      def walk_move(ent, yaw_degrees, dist, do_trigger: true)
        return false if (ent.flags.to_i & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?

        yaw = yaw_degrees * ::Math::PI * 2 / 360
        move = [::Math.cos(yaw) * dist, ::Math.sin(yaw) * dist, 0.0]

        # save program state, because SV_movestep may call other progs
        vm = @server.vm
        oldself = vm.self_edict

        result = move_step(ent, move, do_trigger)

        # restore program state
        vm.self_edict = oldself

        result
      end

      # =====================================================================
      # SV_StepDirection (sv_move.c:235-261)
      #
      # Turns to the movement direction, and walks the current distance if
      # facing it.  Note that the origin is rolled back when the turn was not
      # far enough, but true is still returned -- faithful to the original.
      # =====================================================================
      def step_direction(ent, yaw, dist)
        ent.ideal_yaw = yaw.to_f
        # PF_changeyaw operates on the `self` global, not on ent
        change_yaw

        radians = yaw * ::Math::PI * 2 / 360
        move = [::Math.cos(radians) * dist, ::Math.sin(radians) * dist, 0.0]

        oldorigin = ent.origin
        if move_step(ent, move, false)
          delta = ent.angles[1] - ent.ideal_yaw.to_f
          if delta > 45 && delta < 315
            # not turned far enough, so don't take the step
            ent.origin = oldorigin
          end
          link_edict(ent, true)
          return true
        end
        link_edict(ent, true)

        false
      end

      # SV_FixCheckBottom (sv_move.c:269-275)
      def fix_check_bottom(ent)
        ent.flags = (ent.flags.to_i | FL_PARTIALGROUND).to_f
      end

      # =====================================================================
      # SV_NewChaseDir (sv_move.c:286-362)
      # =====================================================================
      def new_chase_dir(actor, enemy, dist)
        olddir = anglemod((actor.ideal_yaw.to_f / 45).to_i * 45)
        turnaround = anglemod(olddir - 180)

        actor_origin = actor.origin
        enemy_origin = enemy.origin
        deltax = enemy_origin[0] - actor_origin[0]
        deltay = enemy_origin[1] - actor_origin[1]

        d1 = if deltax > 10
               0.0
             elsif deltax < -10
               180.0
             else
               DI_NODIR
             end
        d2 = if deltay < -10
               270.0
             elsif deltay > 10
               90.0
             else
               DI_NODIR
             end

        # try direct route
        if d1 != DI_NODIR && d2 != DI_NODIR
          tdir = if d1.zero?
                   d2 == 90 ? 45.0 : 315.0
                 else
                   # 215 is id's typo for 225; kept verbatim -- this is a
                   # faithful port of the original bug (sv_move.c:316).
                   d2 == 90 ? 135.0 : 215.0
                 end

          return if tdir != turnaround && step_direction(actor, tdir, dist)
        end

        # try other directions. C calls the integer abs() on float deltas
        # (sv_move.c:322), so both sides truncate toward zero before the
        # comparison -- deltas of -10.5 and 10.9 compare equal there.
        if ((rand_int & 3) & 1) != 0 || deltay.to_i.abs > deltax.to_i.abs
          d1, d2 = d2, d1
        end

        return if d1 != DI_NODIR && d1 != turnaround &&
                  step_direction(actor, d1, dist)

        return if d2 != DI_NODIR && d2 != turnaround &&
                  step_direction(actor, d2, dist)

        # there is no direct path to the player, so pick another direction
        return if olddir != DI_NODIR && step_direction(actor, olddir, dist)

        if (rand_int & 1) != 0 # randomly determine direction of search
          tdir = 0.0
          while tdir <= 315
            return if tdir != turnaround && step_direction(actor, tdir, dist)

            tdir += 45
          end
        else
          tdir = 315.0
          while tdir >= 0
            return if tdir != turnaround && step_direction(actor, tdir, dist)

            tdir -= 45
          end
        end

        return if turnaround != DI_NODIR && step_direction(actor, turnaround, dist)

        actor.ideal_yaw = olddir # can't move

        # if a bridge was pulled out from underneath a monster, it may not have
        # a valid standing position at all
        fix_check_bottom(actor) unless check_bottom(actor)
        nil
      end

      # SV_CloseEnough (sv_move.c:370-382)
      def close_enough(ent, goal, dist)
        goal_min = goal.absmin
        goal_max = goal.absmax
        ent_min = ent.absmin
        ent_max = ent.absmax

        3.times do |i|
          return false if goal_min[i] > ent_max[i] + dist
          return false if goal_max[i] < ent_min[i] - dist
        end

        true
      end

      # =====================================================================
      # SV_MoveToGoal (sv_move.c:390-413) -- the movetogoal builtin body.
      #
      # Only the "not on the ground" path writes OFS_RETURN; the close-enough
      # path deliberately leaves it untouched, exactly like the original.
      # =====================================================================
      def move_to_goal(ent, dist)
        eds = @server.edicts
        goal = eds[ent.goalentity.to_i]

        if (ent.flags.to_i & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?
          @server.vm.return_float(0.0)
          return
        end

        # if the next step hits the enemy, return immediately
        enemy = eds[ent.enemy.to_i]
        return if enemy && enemy.num != eds.world.num && goal &&
                  close_enough(ent, goal, dist)

        # bump around...
        if (rand_int & 3) == 1 || !step_direction(ent, ent.ideal_yaw.to_f, dist)
          new_chase_dir(ent, goal, dist)
        end
        nil
      end

      # =====================================================================
      # PF_droptofloor (pr_cmds.c:1272-1297): void() droptofloor
      # =====================================================================
      def drop_to_floor(entity)
        origin = entity.origin
        endpos = [origin[0], origin[1], origin[2] - 256]

        trace = trace_move_entity(entity, origin, endpos, :normal)
        return false if trace.fraction == 1 || trace.allsolid

        entity.origin = trace.endpos
        link_edict(entity, false)
        entity.flags = (entity.flags.to_i | FL_ONGROUND).to_f
        entity.groundentity = trace.ent ? trace.ent.num : 0

        true
      end

      # PF_changeyaw. SV_StepDirection calls the builtin directly in the C, so
      # so does this -- one implementation, shared.
      def change_yaw
        Progs::Builtins.change_yaw(@server.vm)
      end

      # anglemod (mathlib.c:159-168)
      def anglemod(angle)
        Progs::Builtins.anglemod(angle)
      end

      private

      # rand() -- injectable so tests can pin the direction search order.
      def rand_int
        @rng.rand(32_768)
      end

      def link_edict(ent, touch_triggers)
        @server.world.link_edict(ent, touch_triggers: touch_triggers)
      end

      def point_contents(point)
        @server.world.point_contents(point)
      end

      # SV_TraceMoveEntity (world.c) == SV_Move with the entity's own bbox.
      def trace_move_entity(ent, start, stop, kind)
        @server.world.move(start, ent.mins, ent.maxs, stop, kind, ent)
      end

      # SV_TraceLine (world.c): a point trace with MOVE_NOMONSTERS.
      def trace_line(start, stop, pass_edict)
        @server.world.move(start, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], stop,
                           :nomonsters, pass_edict)
      end
    end
  end
end
