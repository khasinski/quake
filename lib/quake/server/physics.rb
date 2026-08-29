# frozen_string_literal: true

# SOLID_*, MOVETYPE_*, FL_* and CONTENTS_* live in world.rb.
require_relative "world"

module Quake
  module Server
    # SV_Physics and friends (ref/id-quake/WinQuake/sv_phys.c).
    #
    # pushmove objects do not obey gravity, and do not interact with each other
    # or trigger fields, but block normal movement and push normal objects when
    # they move.  onground is set for toss objects when they come to a complete
    # rest; it is set for stepping or walking objects.
    #
    # The server object is the host: it answers vm, edicts, world, program,
    # time, time=, frametime, gravity, max_velocity, num_clients and
    # client_edicts (and optionally start_sound / dprint).
    class Physics
      # sv_phys.c:883 / sv_move.c:34
      STEPSIZE = 18.0
      # world.c -- the trace back-off used everywhere in the hull code
      DIST_EPSILON = 0.03125
      # sv_phys.c:220
      STOP_EPSILON = 0.1
      # sv_phys.c:265
      MAX_CLIP_PLANES = 5
      # sv_phys.c:75
      MOVE_EPSILON = 0.01

      # SV_FlyMove blocked bitmask (sv_phys.c:260-263)
      MOVE_CLIP_NONE  = 0
      MOVE_CLIP_FLOOR = 1 << 0
      MOVE_CLIP_WALL  = 1 << 1
      MOVE_CLIP_STOP  = 1 << 2

      # sv_phys.c:57-64 cvar defaults
      SV_MAXVELOCITY = 2000.0
      SV_GRAVITY = 800.0
      SV_FRICTION = 4.0
      SV_STOPSPEED = 100.0
      SV_NOSTEP = 0.0
      SV_ACCELERATE = 10.0

      # A plane whose normal[2] is above this counts as standable floor
      # (sv_phys.c:323, 965, 1194).
      MIN_GROUND_NORMAL_Z = 0.7

      WATER_SOUND = "misc/h2ohit1.wav"
      LAND_SOUND = "demon/dland2.wav"

      attr_reader :server

      def initialize(server)
        @server = server
      end

      # =====================================================================
      # SV_Physics (sv_phys.c:1350-1428)
      # =====================================================================
      def run_frame
        vm = @server.vm
        eds = @server.edicts
        world_edict = eds.world

        # let the progs know that a new frame has started
        vm.self_edict = world_edict
        vm.other_edict = world_edict
        vm.set_global("time", @server.time)
        execute_global_function("StartFrame")

        # Treat each object in turn.  Even the world gets a chance to think.
        clients = num_clients
        i = 0
        while i < eds.num_edicts
          ent = eds[i]
          unless ent.free?
            # force retouch even for stationary
            link_edict(ent, true) unless force_retouch.zero?

            if i.positive? && i <= clients
              physics_client(ent, i)
            else
              run_entity(ent)
            end
          end
          i += 1
        end

        retouch = force_retouch
        set_force_retouch(retouch - 1.0) unless retouch.zero?

        @server.time = @server.time + frametime
      end

      # The movetype dispatch of SV_Physics (sv_phys.c:1393-1411).
      def run_entity(ent)
        case ent.movetype.to_i
        when MOVETYPE_PUSH then physics_pusher(ent)
        when MOVETYPE_NONE then physics_none(ent)
        when MOVETYPE_NOCLIP then physics_noclip(ent)
        when MOVETYPE_STEP then physics_step(ent)
        when MOVETYPE_TOSS, MOVETYPE_BOUNCE, MOVETYPE_FLY, MOVETYPE_FLYMISSILE
          physics_toss(ent)
        else
          raise ArgumentError, "SV_Physics: bad movetype #{ent.movetype.to_i}"
        end
      end

      # SV_Physics_Client (sv_phys.c:989-1055) -- player character actions.
      def physics_client(player, playernum)
        return unless client_active?(playernum)

        vm = @server.vm

        # call standard client pre-think
        vm.set_global("time", @server.time)
        vm.self_edict = player
        execute_global_function("PlayerPreThink")

        # do a move
        check_velocity(player)

        # decide which move function to call
        case player.movetype.to_i
        when MOVETYPE_NONE
          return unless run_think(player)
        when MOVETYPE_WALK
          return unless run_think(player)

          unless check_water(player) || (player.flags.to_i & FL_WATERJUMP) != 0
            add_gravity(player)
          end
          check_stuck(player)
          walk_move(player)
        when MOVETYPE_TOSS, MOVETYPE_BOUNCE
          physics_toss(player)
        when MOVETYPE_FLY
          return unless run_think(player)

          fly_move(player, frametime, nil)
        when MOVETYPE_NOCLIP
          return unless run_think(player)

          player.origin = vector_ma(player.origin, frametime, player.velocity)
        else
          raise ArgumentError,
                "SV_Physics_Client: bad movetype #{player.movetype.to_i}"
        end

        # call standard player post-think
        link_edict(player, true)

        vm.set_global("time", @server.time)
        vm.self_edict = player
        execute_global_function("PlayerPostThink")
      end

      # SV_RunThink (sv_phys.c:144-177).  Runs thinking code if time.  There is
      # some play in the exact time the think function will be called, because
      # it is called before any movement is done in a frame.  Not used for
      # pushmove objects, because they must be exact.
      # Returns false if the entity removed itself.
      def run_think(ent)
        thinktime = ent.nextthink.to_f
        return true if thinktime <= 0 || thinktime > @server.time + frametime

        # Don't let things stay in the past.  It is possible to start that way
        # by a trigger with a local time.
        thinktime = @server.time if thinktime < @server.time

        ent.nextthink = 0.0
        vm = @server.vm
        vm.set_global("time", thinktime)
        vm.self_edict = ent
        vm.other_edict = @server.edicts.world
        vm.execute(ent.think.to_i)

        !ent.free?
      end

      # SV_Impact (sv_phys.c:186-209) -- two entities have touched, so run
      # their touch functions.
      def impact(e1, e2)
        return if e1.nil? || e2.nil?

        vm = @server.vm
        old_self = vm.self_edict
        old_other = vm.other_edict

        vm.set_global("time", @server.time)
        if e1.touch.to_i != 0 && e1.solid.to_i != SOLID_NOT
          vm.self_edict = e1
          vm.other_edict = e2
          vm.execute(e1.touch.to_i)
        end

        if e2.touch.to_i != 0 && e2.solid.to_i != SOLID_NOT
          vm.self_edict = e2
          vm.other_edict = e1
          vm.execute(e2.touch.to_i)
        end

        vm.self_edict = old_self
        vm.other_edict = old_other
      end

      # ClipVelocity (sv_phys.c:222-245) -- slide off of the impacting object.
      # Returns [out_velocity, blocked_flags] (1 = floor, 2 = step / wall).
      def clip_velocity(vin, normal, overbounce)
        blocked = MOVE_CLIP_NONE
        blocked |= MOVE_CLIP_FLOOR if normal[2].positive?
        blocked |= MOVE_CLIP_WALL if normal[2].zero?

        backoff = dot_product(vin, normal) * overbounce

        out = Array.new(3)
        3.times do |i|
          change = normal[i] * backoff
          value = vin[i] - change
          value = 0.0 if value > -STOP_EPSILON && value < STOP_EPSILON
          out[i] = value
        end

        [out, blocked]
      end

      # SV_FlyMove (sv_phys.c:266-394).  The basic solid body movement clip
      # that slides along multiple planes.  Returns the clipflags if the
      # velocity was modified (hit something solid): 1 = floor, 2 = wall/step,
      # 4 = dead stop.  `steptrace`, when given, is a one element Array used as
      # C's trace_t out-param: the trace of any vertical wall hit is stored in
      # steptrace[0].
      def fly_move(ent, time, steptrace = nil)
        numbumps = 4
        blocked = MOVE_CLIP_NONE
        original_velocity = ent.velocity
        primal_velocity = ent.velocity
        planes = []
        time_left = time

        numbumps.times do
          velocity = ent.velocity
          break if velocity[0].zero? && velocity[1].zero? && velocity[2].zero?

          origin = ent.origin
          endpos = [origin[0] + (time_left * velocity[0]),
                    origin[1] + (time_left * velocity[1]),
                    origin[2] + (time_left * velocity[2])]

          trace = trace_move_entity(ent, origin, endpos, :normal)

          if trace.allsolid
            # entity is trapped in another solid
            ent.velocity = [0.0, 0.0, 0.0]
            return MOVE_CLIP_FLOOR | MOVE_CLIP_WALL
          end

          if trace.fraction.positive?
            # actually covered some distance
            ent.origin = trace.endpos
            original_velocity = ent.velocity
            planes = []
          end

          # moved the entire distance
          break if trace.fraction == 1

          # C SV_Errors here when trace.ent is NULL; a world hit is reported
          # with the world edict, so fall back to it rather than dying.
          ground = trace.ent || @server.edicts.world
          normal = trace.plane_normal

          if normal[2] > MIN_GROUND_NORMAL_Z
            blocked |= MOVE_CLIP_FLOOR
            if ground.solid.to_i == SOLID_BSP
              ent.flags = (ent.flags.to_i | FL_ONGROUND).to_f
              ent.groundentity = ground.num
            end
          end
          if normal[2].zero?
            blocked |= MOVE_CLIP_WALL
            # save for player extrafriction
            steptrace[0] = trace if steptrace
          end

          # Run the impact function.  Entity may be removed.
          impact(ent, ground)
          break if ent.free?

          time_left -= time_left * trace.fraction

          # clipped to another plane
          if planes.size >= MAX_CLIP_PLANES
            # this shouldn't really happen...
            ent.velocity = [0.0, 0.0, 0.0]
            return MOVE_CLIP_FLOOR | MOVE_CLIP_WALL
          end
          planes << normal

          # modify original_velocity so it parallels all of the clip planes
          new_velocity = nil
          i = 0
          while i < planes.size
            new_velocity, = clip_velocity(original_velocity, planes[i], 1.0)
            j = 0
            while j < planes.size
              if j != i && dot_product(new_velocity, planes[j]).negative?
                break # not ok
              end

              j += 1
            end
            break if j == planes.size

            i += 1
          end

          if i != planes.size
            # go along this plane
            ent.velocity = new_velocity
          else
            # go along the crease
            if planes.size != 2
              ent.velocity = [0.0, 0.0, 0.0]
              return MOVE_CLIP_FLOOR | MOVE_CLIP_WALL | MOVE_CLIP_STOP
            end
            dir = cross_product(planes[0], planes[1])
            d = dot_product(dir, ent.velocity)
            ent.velocity = [dir[0] * d, dir[1] * d, dir[2] * d]
          end

          # If velocity is against the original velocity, stop dead to avoid
          # tiny oscillations in sloping corners.
          if dot_product(ent.velocity, primal_velocity) <= 0
            ent.velocity = [0.0, 0.0, 0.0]
            return blocked
          end
        end

        blocked
      end

      # SV_CheckVelocity (sv_phys.c:110-132)
      def check_velocity(ent)
        maxvelocity = max_velocity
        origin = ent.origin
        velocity = ent.velocity

        3.times do |i|
          if velocity[i].to_f.nan?
            dprint("Got a NaN velocity on #{classname_of(ent)}\n")
            velocity[i] = 0.0
          end
          if origin[i].to_f.nan?
            dprint("Got a NaN origin on #{classname_of(ent)}\n")
            origin[i] = 0.0
          end
          if velocity[i] > maxvelocity
            velocity[i] = maxvelocity
          elsif velocity[i] < -maxvelocity
            velocity[i] = -maxvelocity
          end
        end

        ent.origin = origin
        ent.velocity = velocity
      end

      # SV_AddGravity (sv_phys.c:403-417).  NQ scales by the entity's optional
      # "gravity" field when the progs define one.
      def add_gravity(ent)
        scale = entity_gravity_scale(ent)
        velocity = ent.velocity
        velocity[2] -= scale * gravity * frametime
        ent.velocity = velocity
      end

      # SV_PushEntity (sv_phys.c:434-459).  Does not change the entity's
      # velocity at all.  Returns the trace (its `ent` is the blocker).
      def push_entity(ent, push)
        origin = ent.origin
        endpos = [origin[0] + push[0], origin[1] + push[1], origin[2] + push[2]]

        movetype = if ent.movetype.to_i == MOVETYPE_FLYMISSILE
                     :missile
                   elsif [SOLID_TRIGGER, SOLID_NOT].include?(ent.solid.to_i)
                     # only clip against bmodels
                     :nomonsters
                   else
                     :normal
                   end

        trace = trace_move_entity(ent, origin, endpos, movetype)
        ent.origin = trace.endpos
        link_edict(ent, true)

        impact(ent, trace.ent) if trace.ent

        trace
      end

      # =====================================================================
      # PUSHMOVE
      # =====================================================================

      # SV_Push (sv_phys.c:467-594)
      def push(pusher, move)
        eds = @server.edicts
        absmin = pusher.absmin
        absmax = pusher.absmax
        mins = [absmin[0] + move[0], absmin[1] + move[1], absmin[2] + move[2]]
        maxs = [absmax[0] + move[0], absmax[1] + move[1], absmax[2] + move[2]]

        # move the pusher to it's final position
        pushorig = pusher.origin
        pusher.origin = [pushorig[0] + move[0], pushorig[1] + move[1],
                         pushorig[2] + move[2]]
        link_edict(pusher, false)

        # see if any solid entities are inside the final position
        moved_edict = []
        moved_from = []

        index = 1
        while index < eds.num_edicts
          check = eds[index]
          index += 1
          next if check.free?

          movetype = check.movetype.to_i
          next if [MOVETYPE_PUSH, MOVETYPE_NONE, MOVETYPE_NOCLIP].include?(movetype)

          # if entity is standing on the pusher, it will definitely be moved
          unless (check.flags.to_i & FL_ONGROUND) != 0 &&
                 check.groundentity.to_i == pusher.num
            cmin = check.absmin
            cmax = check.absmax
            next if cmin[0] >= maxs[0] || cmin[1] >= maxs[1] ||
                    cmin[2] >= maxs[2] || cmax[0] <= mins[0] ||
                    cmax[1] <= mins[1] || cmax[2] <= mins[2]

            # see if the ent's bbox is inside the pusher's final position
            next unless test_entity_position(check)
          end

          # remove the onground flag for non-players
          if movetype != MOVETYPE_WALK
            check.flags = (check.flags.to_i & ~FL_ONGROUND).to_f
          end

          moved_from << check.origin
          moved_edict << check

          # try moving the contacted entity
          pusher.solid = SOLID_NOT.to_f
          push_entity(check, move)
          pusher.solid = SOLID_BSP.to_f

          block = test_entity_position(check)
          unless block
            link_edict(check, false)
            next
          end

          # if entity has no volume (no model?), leave it
          check_mins = check.mins
          check_maxs = check.maxs
          if check_mins[0] == check_maxs[0]
            link_edict(check, false)
            next
          end

          if [SOLID_NOT, SOLID_TRIGGER].include?(check.solid.to_i)
            # corpse
            check_mins[0] = 0.0
            check_mins[1] = 0.0
            check.mins = check_mins
            check.maxs = check_mins
            link_edict(check, false)
            next
          end

          pusher.origin = pushorig
          link_edict(pusher, false)

          # if the pusher has a "blocked" function, call it, otherwise just
          # stay in place until the obstacle is gone
          if pusher.blocked.to_i != 0
            vm = @server.vm
            vm.self_edict = pusher
            vm.other_edict = check
            vm.execute(pusher.blocked.to_i)
          end

          # move back any entities we already moved
          moved_edict.each_with_index do |moved, i|
            moved.origin = moved_from[i]
            link_edict(moved, false)
          end
          return false
        end

        true
      end

      # SV_PushMove (sv_phys.c:602-619)
      def push_move(pusher, movetime)
        velocity = pusher.velocity
        if velocity[0].zero? && velocity[1].zero? && velocity[2].zero?
          pusher.ltime = pusher.ltime.to_f + movetime
          return
        end

        move = [velocity[0] * movetime, velocity[1] * movetime,
                velocity[2] * movetime]

        pusher.ltime = pusher.ltime.to_f + movetime if push(pusher, move)
      end

      # SV_Physics_Pusher (sv_phys.c:626-672)
      def physics_pusher(ent)
        oldltime = ent.ltime.to_f
        thinktime = ent.nextthink.to_f

        movetime = if thinktime < oldltime + frametime
                     [thinktime - oldltime, 0.0].max
                   else
                     frametime
                   end

        # advances ent.ltime if not blocked
        push_move(ent, movetime) unless movetime.zero?

        return unless thinktime > oldltime && thinktime <= ent.ltime.to_f

        ent.nextthink = 0.0
        vm = @server.vm
        vm.set_global("time", @server.time)
        vm.self_edict = ent
        vm.other_edict = @server.edicts.world
        vm.execute(ent.think.to_i)
      end

      # =====================================================================
      # CLIENT MOVEMENT
      # =====================================================================

      # SV_CheckStuck (sv_phys.c:691-726).  A big hack to try and fix the rare
      # case of getting stuck in the world clipping hull.
      def check_stuck(player)
        unless test_entity_position(player)
          player.oldorigin = player.origin
          return
        end

        org = player.origin
        player.origin = player.oldorigin
        unless test_entity_position(player)
          dprint("Unstuck.\n")
          link_edict(player, true)
          return
        end

        18.times do |z|
          (-1..1).each do |i|
            (-1..1).each do |j|
              player.origin = [org[0] + i, org[1] + j, org[2] + z]
              next if test_entity_position(player)

              dprint("Unstuck.\n")
              link_edict(player, true)
              return
            end
          end
        end

        player.origin = org
        dprint("player is stuck.\n")
      end

      # SV_CheckWater (sv_phys.c:734-762)
      def check_water(player)
        origin = player.origin
        mins = player.mins
        point = [origin[0], origin[1], origin[2] + mins[2] + 1]

        player.waterlevel = 0.0
        player.watertype = CONTENTS_EMPTY.to_f

        contents = point_contents(point)
        if contents <= CONTENTS_WATER
          player.watertype = contents.to_f
          player.waterlevel = 1.0
          maxs = player.maxs
          point[2] = origin[2] + ((mins[2] + maxs[2]) * 0.5)
          contents = point_contents(point)
          if contents <= CONTENTS_WATER
            player.waterlevel = 2.0
            point[2] = origin[2] + player.view_ofs[2]
            contents = point_contents(point)
            player.waterlevel = 3.0 if contents <= CONTENTS_WATER
          end
        end

        player.waterlevel.to_f > 1
      end

      # SV_WallFriction (sv_phys.c:770-791)
      def wall_friction(player, trace)
        return if trace.nil? || trace.plane_normal.nil?

        forward = angle_vectors_forward(player.v_angle)
        normal = trace.plane_normal
        d = dot_product(normal, forward)

        d += 0.5
        return if d >= 0

        # cut the tangential velocity
        velocity = player.velocity
        i = dot_product(normal, velocity)
        into = [normal[0] * i, normal[1] * i, normal[2] * i]
        side = [velocity[0] - into[0], velocity[1] - into[1],
                velocity[2] - into[2]]

        velocity[0] = side[0] * (1 + d)
        velocity[1] = side[1] * (1 + d)
        player.velocity = velocity
      end

      # SV_TryUnstick (sv_phys.c:805-874).  Player has come to a dead stop,
      # possibly due to the problem with limited float precision at some angle
      # joins in the BSP hull.  Try fixing by pushing one pixel in each
      # direction.  This is a hack, but in the interest of good gameplay...
      UNSTICK_DIRECTIONS = [
        [2.0, 0.0, 0.0], [0.0, 2.0, 0.0], [-2.0, 0.0, 0.0], [0.0, -2.0, 0.0],
        [2.0, 2.0, 0.0], [-2.0, 2.0, 0.0], [2.0, -2.0, 0.0], [-2.0, -2.0, 0.0]
      ].freeze

      def try_unstick(player, oldvel)
        oldorg = player.origin

        UNSTICK_DIRECTIONS.each do |dir|
          # try pushing a little in an axial direction
          push_entity(player, dir)

          # retry the original move
          player.velocity = [oldvel[0], oldvel[1], 0.0]
          clip = fly_move(player, 0.1, nil)

          origin = player.origin
          if (oldorg[1] - origin[1]).abs > 4 || (oldorg[0] - origin[0]).abs > 4
            return clip
          end

          # go back to the original pos and try again
          player.origin = oldorg
        end

        # still can't move
        player.velocity = [0.0, 0.0, 0.0]
        MOVE_CLIP_FLOOR | MOVE_CLIP_WALL | MOVE_CLIP_STOP
      end

      # SV_WalkMove (sv_phys.c:884-979) -- only used by players.
      def walk_move(player)
        # do a regular slide move unless it looks like you ran into a step
        oldonground = (player.flags.to_i & FL_ONGROUND) != 0
        player.flags = (player.flags.to_i & ~FL_ONGROUND).to_f

        oldorg = player.origin
        oldvel = player.velocity

        # One shared trace_t slot, exactly as in C: SV_FlyMove only writes it
        # on a wall hit, SV_PushEntity always overwrites it.
        steptrace = [nil]
        clip = fly_move(player, frametime, steptrace)
        trace = steptrace[0]
        return if (clip & MOVE_CLIP_WALL).zero?

        # don't stair up while jumping
        return if !oldonground && player.waterlevel.to_f.zero?

        # gibbed by a trigger
        return if player.movetype.to_i != MOVETYPE_WALK
        return unless sv_nostep.zero?
        return if (player.flags.to_i & FL_WATERJUMP) != 0

        nosteporg = player.origin
        nostepvel = player.velocity

        # try moving up and forward to go up a step

        # back to start pos
        player.origin = oldorg

        upmove = [0.0, 0.0, STEPSIZE]
        downmove = [0.0, 0.0, -STEPSIZE + (oldvel[2] * frametime)]

        # move up - FIXME: don't link?
        trace = push_entity(player, upmove)

        # move forward
        player.velocity = [oldvel[0], oldvel[1], 0.0]
        steptrace = [nil]
        clip = fly_move(player, frametime, steptrace)
        trace = steptrace[0] if steptrace[0]

        # Check for stuckness, possibly due to the limited precision of floats
        # in the clipping hulls.
        if clip.nonzero?
          origin = player.origin
          if (oldorg[1] - origin[1]).abs < DIST_EPSILON &&
             (oldorg[0] - origin[0]).abs < DIST_EPSILON
            # stepping up didn't make any progress
            clip = try_unstick(player, oldvel)
          end
        end

        # extra friction based on view angle
        wall_friction(player, trace) if (clip & MOVE_CLIP_WALL) != 0

        # move down - FIXME: don't link?
        trace = push_entity(player, downmove)
        ground = trace.ent

        if trace.plane_normal && trace.plane_normal[2] > MIN_GROUND_NORMAL_Z
          if player.solid.to_i == SOLID_BSP
            player.flags = (player.flags.to_i | FL_ONGROUND).to_f
            player.groundentity = ground ? ground.num : 0
          end
        else
          # If the push down didn't end up on good ground, use the move without
          # the step up.  This happens near wall / slope combinations, and can
          # cause the player to hop up higher on a slope too steep to climb.
          player.origin = nosteporg
          player.velocity = nostepvel
        end
      end

      # =====================================================================
      # SIMPLE MOVETYPES
      # =====================================================================

      # SV_Physics_None (sv_phys.c:1068-1073) -- non moving objects can only
      # think.
      def physics_none(ent)
        run_think(ent)
      end

      # SV_Physics_Noclip (sv_phys.c:1082-1093) -- a moving object that doesn't
      # obey physics.
      def physics_noclip(ent)
        return unless run_think(ent)

        ent.angles = vector_ma(ent.angles, frametime, ent.avelocity)
        ent.origin = vector_ma(ent.origin, frametime, ent.velocity)

        link_edict(ent, false)
      end

      # =====================================================================
      # TOSS / BOUNCE
      # =====================================================================

      # SV_CheckWaterTransition (sv_phys.c:1109-1137)
      def check_water_transition(ent)
        contents = point_contents(ent.origin)
        if ent.watertype.to_i.zero?
          # just spawned here
          ent.watertype = contents.to_f
          ent.waterlevel = 1.0
          return
        end

        if contents <= CONTENTS_WATER
          if ent.watertype.to_i == CONTENTS_EMPTY
            # just crossed into water
            start_sound(ent, 0, WATER_SOUND, 255, 1)
          end
          ent.watertype = contents.to_f
          ent.waterlevel = 1.0
        else
          if ent.watertype.to_i != CONTENTS_EMPTY
            # just crossed out of water
            start_sound(ent, 0, WATER_SOUND, 255, 1)
          end
          ent.watertype = CONTENTS_EMPTY.to_f
          ent.waterlevel = contents.to_f
        end
      end

      # SV_Physics_Toss (sv_phys.c:1146-1204).  Toss, bounce, and fly
      # movement.  When onground, do nothing.
      def physics_toss(ent)
        # regular thinking
        return unless run_think(ent)

        # if onground, return without moving
        return if (ent.flags.to_i & FL_ONGROUND) != 0

        check_velocity(ent)

        # add gravity
        movetype = ent.movetype.to_i
        if movetype != MOVETYPE_FLY && movetype != MOVETYPE_FLYMISSILE
          add_gravity(ent)
        end

        # move angles
        ent.angles = vector_ma(ent.angles, frametime, ent.avelocity)

        # move origin
        velocity = ent.velocity
        move = [velocity[0] * frametime, velocity[1] * frametime,
                velocity[2] * frametime]
        trace = push_entity(ent, move)
        return if trace.fraction == 1
        return if ent.free?

        backoff = ent.movetype.to_i == MOVETYPE_BOUNCE ? 1.5 : 1.0

        normal = trace.plane_normal || [0.0, 0.0, 0.0]
        clipped, = clip_velocity(ent.velocity, normal, backoff)
        ent.velocity = clipped

        # stop if on ground
        if normal[2] > MIN_GROUND_NORMAL_Z &&
           (clipped[2] < 60 || ent.movetype.to_i != MOVETYPE_BOUNCE)
          ent.flags = (ent.flags.to_i | FL_ONGROUND).to_f
          ent.groundentity = trace.ent ? trace.ent.num : 0
          ent.velocity = [0.0, 0.0, 0.0]
          ent.avelocity = [0.0, 0.0, 0.0]
        end

        # check for in water
        check_water_transition(ent)
      end

      # =====================================================================
      # STEPPING MOVEMENT
      # =====================================================================

      # SV_Physics_Step (sv_phys.c:1226-1254).  Monsters freefall when they
      # don't have a ground entity, otherwise all movement is done with
      # discrete steps.  This is also used for objects that have become still
      # on the ground, but will fall if the floor is pulled out from under
      # them.
      def physics_step(ent)
        # freefall if not onground
        if (ent.flags.to_i & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?
          hitsound = ent.velocity[2] < gravity * -0.1

          add_gravity(ent)
          check_velocity(ent)
          fly_move(ent, frametime, nil)
          link_edict(ent, true)

          if (ent.flags.to_i & FL_ONGROUND) != 0 && hitsound
            # just hit ground
            start_sound(ent, 0, LAND_SOUND, 255, 1)
          end
        end

        # regular thinking
        run_think(ent)
        check_water_transition(ent)
      end

      private

      # ---- host plumbing -------------------------------------------------

      def frametime
        @server.frametime.to_f
      end

      def gravity
        value = @server.respond_to?(:gravity) ? @server.gravity : nil
        value.nil? ? SV_GRAVITY : value.to_f
      end

      def max_velocity
        value = @server.respond_to?(:max_velocity) ? @server.max_velocity : nil
        value.nil? ? SV_MAXVELOCITY : value.to_f
      end

      def sv_nostep
        value = if @server.respond_to?(:nostep)
                  @server.nostep
                elsif @server.respond_to?(:cvar)
                  @server.cvar("sv_nostep")
                end
        value.nil? ? SV_NOSTEP : value.to_f
      end

      def num_clients
        value = @server.respond_to?(:num_clients) ? @server.num_clients : nil
        value.nil? ? 0 : value.to_i
      end

      # svs.clients[playernum - 1].active (sv_phys.c:992). A slot that nobody
      # has connected to must be skipped entirely -- otherwise the settle
      # frames at the end of SV_SpawnServer run PlayerPreThink on an empty
      # player edict.
      def client_active?(playernum)
        return true unless @server.respond_to?(:client_active?)

        @server.client_active?(playernum)
      end

      def force_retouch
        value = @server.vm.global("force_retouch")
        value.nil? ? 0.0 : value.to_f
      end

      def set_force_retouch(value)
        @server.vm.set_global("force_retouch", value)
      end

      def execute_global_function(name)
        vm = @server.vm
        func = vm.global(name)
        return if func.nil? || func.to_i.zero?

        vm.execute(func.to_i)
      end

      def link_edict(ent, touch_triggers)
        @server.world.link_edict(ent, touch_triggers: touch_triggers)
      end

      def point_contents(point)
        @server.world.point_contents(point)
      end

      def test_entity_position(ent)
        @server.world.test_entity_position(ent)
      end

      # SV_TraceMoveEntity (world.c) == SV_Move with the entity's own bbox.
      def trace_move_entity(ent, start, stop, kind)
        @server.world.move(start, ent.mins, ent.maxs, stop, kind, ent)
      end

      def start_sound(ent, channel, sample, volume, attenuation)
        return unless @server.respond_to?(:start_sound)

        @server.start_sound(ent, channel, sample, volume, attenuation)
      end

      def dprint(text)
        return unless @server.respond_to?(:dprint)

        @server.dprint(text)
      end

      def classname_of(ent)
        ent.respond_to?(:classname_string) ? ent.classname_string : "entity"
      end

      # GetEdictFieldValue(ent, "gravity") (sv_phys.c:410-411): id1 progs have
      # no such field, mods (and Quake 2 style entities) do.
      def entity_gravity_scale(ent)
        fields = @server.edicts.fields
        ofs = fields.respond_to?(:[]) ? fields["gravity"] : nil
        return 1.0 unless ofs

        value = ent.get(ofs).to_f
        value.zero? ? 1.0 : value
      end

      # ---- vector helpers ------------------------------------------------

      def vector_ma(base, scale, dir)
        [base[0] + (scale * dir[0]),
         base[1] + (scale * dir[1]),
         base[2] + (scale * dir[2])]
      end

      def dot_product(a, b)
        (a[0] * b[0]) + (a[1] * b[1]) + (a[2] * b[2])
      end

      def cross_product(a, b)
        [(a[1] * b[2]) - (a[2] * b[1]),
         (a[2] * b[0]) - (a[0] * b[2]),
         (a[0] * b[1]) - (a[1] * b[0])]
      end

      # AngleVectors (mathlib.c) -- only the forward vector is needed here.
      def angle_vectors_forward(angles)
        yaw = angles[1] * (::Math::PI * 2 / 360)
        pitch = angles[0] * (::Math::PI * 2 / 360)
        cp = ::Math.cos(pitch)
        [cp * ::Math.cos(yaw), cp * ::Math.sin(yaw), -::Math.sin(pitch)]
      end
    end
  end
end
