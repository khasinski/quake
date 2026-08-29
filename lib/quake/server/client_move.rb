# frozen_string_literal: true

require_relative "world"
require_relative "../progs/builtins"

module Quake
  module Server
    # SV_ClientThink and its helpers (ref/id-quake/WinQuake/sv_user.c). In
    # progs mode the server owns player movement: this class only turns one
    # usercmd into the client edict's velocity/angles/v_angle, exactly like
    # sv_user.c does before SV_Physics_Client hands the result to SV_WalkMove.
    #
    # Vectors are plain [x, y, z] Float Arrays, matching the rest of the
    # server layer.
    class ClientMove
      # mathlib.h angle indices
      PITCH = 0
      YAW = 1
      ROLL = 2

      # server.h:127-129 movetype_t values used here
      MOVETYPE_NONE = 0
      MOVETYPE_WALK = 3
      MOVETYPE_NOCLIP = 8

      # server.h:148-161 edict flags used here
      FL_ONGROUND = 512
      FL_WATERJUMP = 2048

      # view.c:44-45 -- V_CalcRoll's cvars, used by SV_ClientThink.
      CL_ROLLSPEED = 200.0
      CL_ROLLANGLE = 2.0

      # sv_user.c:36 sv_idealpitchscale, and MAX_FORWARD (sv_user.c:44).
      SV_IDEALPITCHSCALE = 0.8
      MAX_FORWARD = 6
      # mathlib.h ON_EPSILON
      ON_EPSILON = 0.1

      # protocol.h:190-192 -- the button bits SV_ReadClientMove unpacks.
      BUTTON_ATTACK = 1
      BUTTON_JUMP = 2

      # usercmd_t (protocol.h:212-217) plus the view angles SV_ReadClientMove
      # writes straight into the edict.
      UserCmd = Struct.new(:forwardmove, :sidemove, :upmove, :viewangles,
                           :buttons, :impulse, keyword_init: true) do
        def initialize(*)
          super
          self.forwardmove ||= 0.0
          self.sidemove ||= 0.0
          self.upmove ||= 0.0
          self.viewangles ||= [0.0, 0.0, 0.0]
          self.buttons ||= 0
          self.impulse ||= 0
        end
      end

      def initialize(server)
        @server = server
      end

      # SV_ReadClientMove's edict writes (sv_user.c:378-411) followed by
      # SV_ClientThink (sv_user.c:335-372). `cmd` is a UserCmd, or anything
      # answering the same fields (a Hash is accepted too).
      def think(player, cmd)
        cmd = coerce(cmd)
        return if player.nil? || player.free?

        # SV_ReadClientMove (sv_user.c:388-410): angles, buttons and impulse
        # come straight off the wire into the edict before ClientThink runs.
        angles = cmd.viewangles
        player.v_angle = [angles[0].to_f, angles[1].to_f, angles[2].to_f]
        buttons = cmd.buttons.to_i
        player.button0 = (buttons & BUTTON_ATTACK).to_f
        player.button2 = ((buttons & BUTTON_JUMP) >> 1).to_f
        impulse = cmd.impulse.to_i
        player.impulse = impulse.to_f unless impulse.zero?

        # SV_ClientThink (sv_user.c:339-340)
        return if player.movetype.to_i == MOVETYPE_NONE

        drop_punch_angle(player)

        # if dead, behave differently (sv_user.c:345-346)
        return if player.health.to_f <= 0

        # angles - show 1/3 the pitch angle and all the roll angle
        # (sv_user.c:349-355)
        punch = player.punchangle || [0.0, 0.0, 0.0]
        v_angle = [player.v_angle[0] + punch[0],
                   player.v_angle[1] + punch[1],
                   player.v_angle[2] + punch[2]]
        out = player.angles.dup
        out[ROLL] = calc_roll(player.angles, player.velocity) * 4
        if player.fixangle.to_f.zero?
          out[PITCH] = -v_angle[PITCH] / 3
          out[YAW] = v_angle[YAW]
        end
        player.angles = out

        if (player.flags.to_i & FL_WATERJUMP) != 0
          water_jump(player)
          return
        end

        # walk (sv_user.c:363-368)
        if player.waterlevel.to_f >= 2 && player.movetype.to_i != MOVETYPE_NOCLIP
          water_move(cmd, player)
          return
        end

        air_move(cmd, player)
      end

      # SV_SetIdealPitch (sv_user.c:46-104). Cheap enough to keep: six traces
      # down the stairs in front of the player.
      def set_ideal_pitch(player)
        return unless (player.flags.to_i & FL_ONGROUND) != 0

        angleval = player.angles[YAW] * ::Math::PI * 2 / 360
        sinval = ::Math.sin(angleval)
        cosval = ::Math.cos(angleval)
        origin = player.origin
        view_ofs = player.view_ofs

        z = []
        MAX_FORWARD.times do |i|
          top = [origin[0] + (cosval * (i + 3) * 12),
                 origin[1] + (sinval * (i + 3) * 12),
                 origin[2] + view_ofs[2]]
          bottom = [top[0], top[1], top[2] - 160]

          trace = trace_line(top, bottom, player)
          return if trace.allsolid # looking at a wall, leave ideal as it was
          return if trace.fraction == 1 # near a dropoff

          z << (top[2] + (trace.fraction * (bottom[2] - top[2])))
        end

        # C declares `int step, dir, steps` (sv_user.c:53), so each height
        # difference truncates toward zero before the epsilon tests and before
        # it is scaled into idealpitch.
        dir = 0
        steps = 0
        (1...z.length).each do |j|
          step = (z[j] - z[j - 1]).to_i
          next if step > -ON_EPSILON && step < ON_EPSILON
          return if !dir.zero? && (step - dir > ON_EPSILON || step - dir < -ON_EPSILON)

          steps += 1
          dir = step
        end

        if dir.zero?
          player.idealpitch = 0.0
          return
        end
        return if steps < 2

        player.idealpitch = -dir * SV_IDEALPITCHSCALE
      end

      private

      # SV_UserFriction (sv_user.c:113-147)
      def user_friction(player)
        velocity = player.velocity
        origin = player.origin

        speed = ::Math.sqrt((velocity[0] * velocity[0]) + (velocity[1] * velocity[1]))
        return if speed.zero?

        # if the leading edge is over a dropoff, increase friction
        start = [origin[0] + (velocity[0] / speed * 16),
                 origin[1] + (velocity[1] / speed * 16),
                 origin[2] + player.mins[2]]
        stop = [start[0], start[1], start[2] - 34]

        trace = trace_line(start, stop, player)
        friction = if trace.fraction == 1.0
                     cvar("sv_friction") * cvar("edgefriction")
                   else
                     cvar("sv_friction")
                   end

        # apply friction
        stopspeed = cvar("sv_stopspeed")
        control = speed < stopspeed ? stopspeed : speed
        newspeed = speed - (frametime * control * friction)
        newspeed = 0.0 if newspeed.negative?
        newspeed /= speed

        player.velocity = [velocity[0] * newspeed, velocity[1] * newspeed, velocity[2] * newspeed]
      end

      # SV_Accelerate (sv_user.c:157-172)
      def accelerate(wishdir, wishspeed, player)
        velocity = player.velocity
        currentspeed = dot(velocity, wishdir)
        addspeed = wishspeed - currentspeed
        return if addspeed <= 0

        accelspeed = cvar("sv_accelerate") * frametime * wishspeed
        accelspeed = addspeed if accelspeed > addspeed

        player.velocity = [velocity[0] + (accelspeed * wishdir[0]),
                           velocity[1] + (accelspeed * wishdir[1]),
                           velocity[2] + (accelspeed * wishdir[2])]
      end

      # SV_AirAccelerate (sv_user.c:175-193). Note it normalizes wishveloc in
      # place and clamps the *projected* speed to 30.
      def air_accelerate(wishveloc, wishspeed, player)
        velocity = player.velocity
        wishveloc = wishveloc.dup
        wishspd = normalize!(wishveloc)
        wishspd = 30.0 if wishspd > 30
        currentspeed = dot(velocity, wishveloc)
        addspeed = wishspd - currentspeed
        return if addspeed <= 0

        accelspeed = cvar("sv_accelerate") * wishspeed * frametime
        accelspeed = addspeed if accelspeed > addspeed

        player.velocity = [velocity[0] + (accelspeed * wishveloc[0]),
                           velocity[1] + (accelspeed * wishveloc[1]),
                           velocity[2] + (accelspeed * wishveloc[2])]
      end

      # DropPunchAngle (sv_user.c:197-206)
      def drop_punch_angle(player)
        punchangle = player.punchangle.dup
        length = normalize!(punchangle)
        length -= 10 * frametime
        length = 0.0 if length.negative?
        player.punchangle = [punchangle[0] * length, punchangle[1] * length, punchangle[2] * length]
      end

      # SV_WaterMove (sv_user.c:215-260)
      def water_move(cmd, player)
        forward, right, = Progs::Builtins.angle_vectors(player.v_angle)

        # user intentions
        wishvel = Array.new(3) do |i|
          (forward[i] * cmd.forwardmove) + (right[i] * cmd.sidemove)
        end
        if cmd.forwardmove.zero? && cmd.sidemove.zero? && cmd.upmove.zero?
          wishvel[2] -= 60 # drift towards bottom
        else
          wishvel[2] += cmd.upmove
        end

        maxspeed = cvar("sv_maxspeed")
        wishspeed = length(wishvel)
        if wishspeed > maxspeed
          scale = maxspeed / wishspeed
          wishvel = [wishvel[0] * scale, wishvel[1] * scale, wishvel[2] * scale]
          wishspeed = maxspeed
        end
        wishspeed *= 0.7

        # water friction
        velocity = player.velocity
        speed = length(velocity)
        if speed.positive?
          newspeed = speed - (frametime * speed * cvar("sv_friction"))
          newspeed = 0.0 if newspeed.negative?
          scale = newspeed / speed
          velocity = [velocity[0] * scale, velocity[1] * scale, velocity[2] * scale]
          player.velocity = velocity
        else
          newspeed = 0.0
        end

        # water acceleration
        return if wishspeed.zero?

        addspeed = wishspeed - newspeed
        return if addspeed <= 0

        normalize!(wishvel)
        accelspeed = cvar("sv_accelerate") * wishspeed * frametime
        accelspeed = addspeed if accelspeed > addspeed

        player.velocity = [velocity[0] + (accelspeed * wishvel[0]),
                           velocity[1] + (accelspeed * wishvel[1]),
                           velocity[2] + (accelspeed * wishvel[2])]
      end

      # SV_WaterJump (sv_user.c:265-274)
      def water_jump(player)
        if @server.time > player.teleport_time.to_f || player.waterlevel.to_f.zero?
          player.flags = (player.flags.to_i & ~FL_WATERJUMP).to_f
          player.teleport_time = 0.0
        end
        velocity = player.velocity
        movedir = player.movedir
        player.velocity = [movedir[0], movedir[1], velocity[2]]
      end

      # SV_AirMove (sv_user.c:283-321)
      def air_move(cmd, player)
        onground = (player.flags.to_i & FL_ONGROUND) != 0

        forward, right, = Progs::Builtins.angle_vectors(player.angles)

        fmove = cmd.forwardmove.to_f
        smove = cmd.sidemove.to_f

        # hack to not let you back into teleporter (sv_user.c:294-296)
        fmove = 0.0 if @server.time < player.teleport_time.to_f && fmove.negative?

        wishvel = Array.new(3) { |i| (forward[i] * fmove) + (right[i] * smove) }

        wishvel[2] = if player.movetype.to_i != MOVETYPE_WALK
                       cmd.upmove.to_f
                     else
                       0.0
                     end

        wishdir = wishvel.dup
        wishspeed = normalize!(wishdir)
        maxspeed = cvar("sv_maxspeed")
        if wishspeed > maxspeed
          scale = maxspeed / wishspeed
          wishvel = [wishvel[0] * scale, wishvel[1] * scale, wishvel[2] * scale]
          wishspeed = maxspeed
        end

        if player.movetype.to_i == MOVETYPE_NOCLIP
          player.velocity = wishvel
        elsif onground
          user_friction(player)
          accelerate(wishdir, wishspeed, player)
        else
          # not on ground, so little effect on velocity
          air_accelerate(wishvel, wishspeed, player)
        end
      end

      # V_CalcRoll (view.c:85-107) -- shared by the client view and sv_user.
      def calc_roll(angles, velocity)
        _forward, right, = Progs::Builtins.angle_vectors(angles)
        side = dot(velocity, right)
        sign = side.negative? ? -1.0 : 1.0
        side = side.abs

        value = CL_ROLLANGLE
        side = side < CL_ROLLSPEED ? (side * value / CL_ROLLSPEED) : value

        side * sign
      end

      # SV_TraceLine (world.c) -- a point trace ignoring monsters.
      def trace_line(start, stop, pass_edict)
        @server.world.move(start, [0.0, 0.0, 0.0], [0.0, 0.0, 0.0], stop,
                           MOVE_NOMONSTERS, pass_edict)
      end

      def frametime
        @server.frametime.to_f
      end

      def cvar(name)
        @server.cvar(name)
      end

      def coerce(cmd)
        return cmd unless cmd.is_a?(Hash)

        UserCmd.new(**cmd)
      end

      def dot(a, b) = (a[0] * b[0]) + (a[1] * b[1]) + (a[2] * b[2])

      def length(v) = ::Math.sqrt(dot(v, v))

      # VectorNormalize (mathlib.c): normalizes in place, returns old length.
      def normalize!(v)
        len = length(v)
        if len.zero?
          v[0] = v[1] = v[2] = 0.0
        else
          inv = 1.0 / len
          v[0] *= inv
          v[1] *= inv
          v[2] *= inv
        end
        len
      end
    end
  end
end
