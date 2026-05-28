# frozen_string_literal: true

module Quake
  module Physics
    # Full Quake player physics: gravity, friction, acceleration, jumping,
    # ground detection, stair stepping, and swimming.
    class Player
      attr_accessor :position, :velocity, :on_ground, :water_level, :water_type, :noclip, :gravity
      attr_reader :jump_held
      attr_reader :yaw, :pitch

      # Quake constants
      GRAVITY       = 800.0    # units/sec^2
      STOP_EPSILON  = 0.1
      FRICTION      = 4.0
      EDGE_FRICTION = 2.0
      STOP_SPEED    = 100.0
      MAX_SPEED     = 320.0
      MAX_VELOCITY  = 2000.0
      FORWARD_SPEED = 200.0
      BACK_SPEED    = 200.0
      SIDE_SPEED    = 350.0
      UP_SPEED      = 200.0
      ACCELERATE    = 10.0
      AIR_ACCELERATE = 10.0
      JUMP_SPEED    = 270.0
      STEP_SIZE     = 18.0
      WATER_FRICTION = 4.0
      WATER_ACCELERATE = 10.0
      UNSTICK_DISTANCE = 2.0
      MIN_UNSTICK_PROGRESS = 4.0
      UNSTICK_DIRECTIONS = [
        Math::Vec3.new(UNSTICK_DISTANCE, 0.0, 0.0),
        Math::Vec3.new(0.0, UNSTICK_DISTANCE, 0.0),
        Math::Vec3.new(-UNSTICK_DISTANCE, 0.0, 0.0),
        Math::Vec3.new(0.0, -UNSTICK_DISTANCE, 0.0),
        Math::Vec3.new(UNSTICK_DISTANCE, UNSTICK_DISTANCE, 0.0),
        Math::Vec3.new(-UNSTICK_DISTANCE, UNSTICK_DISTANCE, 0.0),
        Math::Vec3.new(UNSTICK_DISTANCE, -UNSTICK_DISTANCE, 0.0),
        Math::Vec3.new(-UNSTICK_DISTANCE, -UNSTICK_DISTANCE, 0.0)
      ].freeze

      # Camera
      SENSITIVITY   = 0.15
      MAX_MOUSE_DELTA = 50
      VIEW_HEIGHT   = 22.0 # eye offset from origin (origin is at player feet center)

      # Ground: surface normal Z must be > 0.7 (roughly < 45 degrees from horizontal)
      MIN_GROUND_NORMAL_Z = 0.7

      def initialize(position:, yaw: 0.0)
        @position = position
        @velocity = Math::Vec3::ORIGIN
        @yaw = yaw
        @pitch = 0.0
        @on_ground = false
        @water_level = 0 # 0=dry, 1=feet, 2=waist, 3=head
        @water_type = CONTENTS_EMPTY
        @jump_held = false
        @noclip = false
        @gravity = GRAVITY
        @ignore_mouse = 2
      end

      # Camera eye position (origin + view height)
      def eye_position
        Math::Vec3.new(@position.x, @position.y, @position.z + VIEW_HEIGHT)
      end

      def rotate(dx, dy)
        if @ignore_mouse > 0
          @ignore_mouse -= 1
          return
        end
        dx = dx.clamp(-MAX_MOUSE_DELTA, MAX_MOUSE_DELTA)
        dy = dy.clamp(-MAX_MOUSE_DELTA, MAX_MOUSE_DELTA)
        @yaw -= dx * SENSITIVITY
        @pitch += dy * SENSITIVITY
        @pitch = @pitch.clamp(-89.0, 89.0)
      end

      def update(dt, level, keys, brush_entities: nil)
        if @noclip
          noclip_move(dt, keys)
          return
        end

        @brush_entities = brush_entities
        check_velocity
        categorize_position(level)

        # Calculate wish direction from input
        wish_dir, wish_speed = compute_wish_velocity(keys)

        if @water_level >= 2
          water_move(dt, wish_dir, wish_speed, keys, level)
        else
          # Apply gravity if not on ground and not in water
          unless @on_ground
            @velocity = Math::Vec3.new(@velocity.x, @velocity.y,
                                       @velocity.z - @gravity * dt)
          end

          # Handle jumping (SET vz, don't add - matches Quake's PM_AirMove)
          if @on_ground && keys[SDL::SCANCODE_SPACE] && !@jump_held
            @velocity = Math::Vec3.new(@velocity.x, @velocity.y, JUMP_SPEED)
            @on_ground = false
            @jump_held = true
          end
          @jump_held = false unless keys[SDL::SCANCODE_SPACE]

          if @on_ground
            apply_friction(dt, level)
            accelerate(wish_dir, wish_speed, ACCELERATE, dt)
          else
            air_accelerate(wish_dir, wish_speed, dt)
          end
        end

        # Move with collision
        walk_move(dt, level)
      end

      # Forward direction (horizontal only, for movement)
      def forward_flat
        ry = deg2rad(@yaw)
        Math::Vec3.new(::Math.cos(ry), ::Math.sin(ry), 0.0)
      end

      def right_flat
        ry = deg2rad(@yaw - 90.0)
        Math::Vec3.new(::Math.cos(ry), ::Math.sin(ry), 0.0)
      end

      # Full forward including pitch (for camera)
      def forward
        ry = deg2rad(@yaw)
        rp = deg2rad(@pitch)
        cp = ::Math.cos(rp)
        Math::Vec3.new(::Math.cos(ry) * cp, ::Math.sin(ry) * cp, -::Math.sin(rp))
      end

      def right
        ry = deg2rad(@yaw - 90.0)
        Math::Vec3.new(::Math.cos(ry), ::Math.sin(ry), 0.0)
      end

      def up
        ry = deg2rad(@yaw)
        rp = deg2rad(@pitch)
        Math::Vec3.new(
          ::Math.cos(ry) * ::Math.sin(rp),
          ::Math.sin(ry) * ::Math.sin(rp),
          ::Math.cos(rp)
        )
      end

      private

      def deg2rad(deg)
        deg * ::Math::PI / 180.0
      end

      def compute_wish_velocity(keys)
        wish = Math::Vec3::ORIGIN
        wish = wish + forward_flat * FORWARD_SPEED if keys[SDL::SCANCODE_W]
        wish = wish - forward_flat * BACK_SPEED if keys[SDL::SCANCODE_S]
        wish = wish + right_flat * SIDE_SPEED if keys[SDL::SCANCODE_D]
        wish = wish - right_flat * SIDE_SPEED if keys[SDL::SCANCODE_A]

        len = wish.length
        return [Math::Vec3::ORIGIN, 0.0] if len < 0.001

        wish_speed = [len, MAX_SPEED].min
        [wish.normalize, wish_speed]
      end

      def check_velocity
        @position = Math::Vec3.new(
          quake_checked_position_component(@position.x),
          quake_checked_position_component(@position.y),
          quake_checked_position_component(@position.z)
        )
        @velocity = Math::Vec3.new(
          quake_checked_velocity_component(@velocity.x),
          quake_checked_velocity_component(@velocity.y),
          quake_checked_velocity_component(@velocity.z)
        )
      end

      def quake_checked_position_component(value)
        value.nan? ? 0.0 : value
      end

      def quake_checked_velocity_component(value)
        return 0.0 if value.nan?

        value.clamp(-MAX_VELOCITY, MAX_VELOCITY)
      end

      def apply_friction(dt, level)
        speed = ::Math.sqrt(@velocity.x**2 + @velocity.y**2)
        return if speed.zero?

        friction = FRICTION
        if level
          probe_x = @position.x + @velocity.x / speed * 16.0
          probe_y = @position.y + @velocity.y / speed * 16.0
          start = Math::Vec3.new(probe_x, probe_y, @position.z - 24.0)
          stop = Math::Vec3.new(probe_x, probe_y, start.z - 34.0)
          trace = trace_move(level, start, stop)
          friction *= EDGE_FRICTION if trace.fraction == 1.0
        end

        control = [speed, STOP_SPEED].max
        drop = control * friction * dt

        new_speed = [speed - drop, 0.0].max / speed
        @velocity = Math::Vec3.new(
          @velocity.x * new_speed,
          @velocity.y * new_speed,
          @velocity.z * new_speed
        )
      end

      def accelerate(wish_dir, wish_speed, accel, dt)
        current_speed = @velocity.dot(wish_dir)
        add_speed = wish_speed - current_speed
        return if add_speed <= 0

        accel_speed = [accel * dt * wish_speed, add_speed].min
        @velocity = @velocity + wish_dir * accel_speed
      end

      def air_accelerate(wish_dir, wish_speed, dt)
        current_speed = @velocity.dot(wish_dir)
        wish_spd = [wish_speed, 30.0].min # air strafe cap
        add_speed = wish_spd - current_speed
        return if add_speed <= 0

        accel_speed = [AIR_ACCELERATE * wish_speed * dt, add_speed].min
        @velocity = @velocity + wish_dir * accel_speed
      end

      def water_move(dt, wish_dir, wish_speed, keys, level)
        # WinQuake SV_WaterMove builds a full wish velocity first, then
        # applies water friction and accelerates toward that wish velocity.
        swim_wish = Math::Vec3::ORIGIN
        if keys[SDL::SCANCODE_W]
          swim_wish = swim_wish + forward * FORWARD_SPEED
        end
        if keys[SDL::SCANCODE_S]
          swim_wish = swim_wish - forward * BACK_SPEED
        end
        if keys[SDL::SCANCODE_D]
          swim_wish = swim_wish + right * SIDE_SPEED
        end
        if keys[SDL::SCANCODE_A]
          swim_wish = swim_wish - right * SIDE_SPEED
        end

        if swim_wish == Math::Vec3::ORIGIN && !keys[SDL::SCANCODE_SPACE] && !keys[SDL::SCANCODE_C]
          swim_wish = Math::Vec3.new(0.0, 0.0, -60.0)
        else
          swim_wish = Math::Vec3.new(swim_wish.x, swim_wish.y, swim_wish.z + UP_SPEED) if keys[SDL::SCANCODE_SPACE]
          swim_wish = Math::Vec3.new(swim_wish.x, swim_wish.y, swim_wish.z - UP_SPEED) if keys[SDL::SCANCODE_C]
        end

        wish_len = swim_wish.length
        if wish_len > MAX_SPEED
          swim_wish = swim_wish * (MAX_SPEED / wish_len)
          wish_len = MAX_SPEED
        end
        wish_speed2 = wish_len * 0.7

        speed = @velocity.length
        new_speed = 0.0
        if speed.positive?
          new_speed = [speed - dt * speed * WATER_FRICTION, 0.0].max
          @velocity = @velocity * (new_speed / speed)
        end

        return if wish_speed2.zero?

        add_speed = wish_speed2 - new_speed
        return if add_speed <= 0

        wish_dir2 = swim_wish.normalize
        accel_speed = [WATER_ACCELERATE * wish_speed2 * dt, add_speed].min
        @velocity = @velocity + wish_dir2 * accel_speed
      end

      def categorize_position(level)
        # Check ground: trace 1 unit down against world + brush entities
        if @velocity.z > 180
          @on_ground = false
        else
          trace_start = @position
          trace_end = Math::Vec3.new(@position.x, @position.y, @position.z - 1.0)
          result = HullTrace.trace_world_and_entities(
            level, trace_start, trace_end, @brush_entities
          )

          if result.fraction < 1.0 && result.plane_normal &&
             result.plane_normal.z > MIN_GROUND_NORMAL_Z
            @on_ground = true
            @position = result.end_pos if !result.start_solid && !result.all_solid
            # Zero out negative z velocity when grounded (matches Quake's
            # PM_CategorizePosition: pmove.velocity[2] = 0)
            if @velocity.z < 0
              @velocity = Math::Vec3.new(@velocity.x, @velocity.y, 0.0)
            end
          else
            @on_ground = false
          end
        end

        # Check water level using BSP leaf contents (not clipnodes).
        # Hull 1 clipnodes only track solid/empty; water content is in the
        # BSP node/leaf tree which point_in_leaf walks.
        @water_level = 0
        @water_type = CONTENTS_EMPTY

        # Feet check (player mins z = -24)
        feet_pos = Math::Vec3.new(@position.x, @position.y, @position.z - 23)
        contents = leaf_contents(level, feet_pos)
        if contents <= CONTENTS_WATER
          @water_type = contents
          @water_level = 1
          # Waist check
          mid_pos = Math::Vec3.new(@position.x, @position.y, @position.z + 4)
          if leaf_contents(level, mid_pos) <= CONTENTS_WATER
            @water_level = 2
            # Head check
            head_pos = Math::Vec3.new(@position.x, @position.y, @position.z + VIEW_HEIGHT)
            @water_level = 3 if leaf_contents(level, head_pos) <= CONTENTS_WATER
          end
        end
      end

      # Get the content type at a point using the BSP node/leaf tree.
      # This correctly detects water, slime, lava (unlike clipnodes).
      def leaf_contents(level, point)
        leaf_idx = Bsp::Vis.point_in_leaf(level, point)
        leaf = level.leafs[leaf_idx]
        leaf ? leaf.contents : CONTENTS_EMPTY
      end

      def walk_move(dt, level)
        old_position = @position
        old_velocity = @velocity

        # Desired new position
        desired = @position + @velocity * dt

        # Trace against world + brush entities
        result = trace_move(level, @position, desired)

        if result.all_solid
          @velocity = Math::Vec3::ORIGIN
          return
        end

        if result.fraction == 1.0
          @position = desired
          return
        end

        # Hit something. Try stair stepping.
        contact = result.end_pos
        if !@on_ground && @water_level == 0
          @position = contact
          slide_along_wall(result, dt, level)
          return
        end

        @position = contact
        @velocity = old_velocity
        slide_along_wall(result, dt, level)
        no_step_position = @position
        no_step_velocity = @velocity

        @position = old_position
        @velocity = Math::Vec3.new(old_velocity.x, old_velocity.y, 0.0)

        # Step up
        step_up = Math::Vec3.new(old_position.x, old_position.y, old_position.z + STEP_SIZE)
        up_trace = trace_move(level, old_position, step_up)
        raised = up_trace.end_pos

        # Move forward from raised position
        step_forward = Math::Vec3.new(desired.x, desired.y, raised.z)
        forward_trace = trace_move(level, raised, step_forward)
        forward_pos = forward_trace.end_pos
        if forward_trace.fraction < 1.0 && forward_trace.plane_normal
          @velocity = clip_velocity(@velocity, forward_trace.plane_normal)
          step_trace = forward_trace
          if step_made_no_xy_progress?(old_position, forward_pos)
            forward_pos, @velocity, step_trace = try_unstick(level, forward_pos, old_velocity, dt)
          end
          apply_wall_friction(step_trace.plane_normal) if step_trace&.plane_normal&.z&.zero?
        end

        # Step back down
        step_down = Math::Vec3.new(forward_pos.x, forward_pos.y, forward_pos.z - STEP_SIZE + old_velocity.z * dt)
        down_trace = trace_move(level, forward_pos, step_down)

        if down_trace.fraction < 1.0 && down_trace.plane_normal &&
           down_trace.plane_normal.z > MIN_GROUND_NORMAL_Z
          @position = down_trace.end_pos
          return
        end

        @position = no_step_position
        @velocity = no_step_velocity
      end

      def step_made_no_xy_progress?(old_position, step_position)
        (old_position.x - step_position.x).abs < DIST_EPSILON &&
          (old_position.y - step_position.y).abs < DIST_EPSILON
      end

      def try_unstick(level, origin, old_velocity, dt)
        retry_velocity = Math::Vec3.new(old_velocity.x, old_velocity.y, 0.0)

        UNSTICK_DIRECTIONS.each do |dir|
          push_trace = trace_move(level, origin, origin + dir)
          pushed = push_trace.end_pos
          retry_trace = trace_move(level, pushed, pushed + retry_velocity * dt)
          next if retry_trace.all_solid

          retry_pos = retry_trace.end_pos
          clipped_velocity = retry_velocity
          clipped_velocity = clip_velocity(retry_velocity, retry_trace.plane_normal) if retry_trace.plane_normal

          if (origin.x - retry_pos.x).abs > MIN_UNSTICK_PROGRESS ||
             (origin.y - retry_pos.y).abs > MIN_UNSTICK_PROGRESS
            return [retry_pos, clipped_velocity, retry_trace]
          end
        end

        [origin, Math::Vec3::ORIGIN, nil]
      end

      def trace_move(level, from, to)
        HullTrace.trace_world_and_entities(level, from, to, @brush_entities)
      end

      def slide_along_wall(trace_result, dt, level)
        normal = trace_result.plane_normal
        return unless normal

        primal_velocity = @velocity
        @velocity = clip_velocity(@velocity, normal)

        time_left = dt * (1.0 - trace_result.fraction)
        3.times do
          break if @velocity == Math::Vec3::ORIGIN

          desired = @position + @velocity * time_left
          result = trace_move(level, @position, desired)

          if result.all_solid
            @velocity = Math::Vec3::ORIGIN
            return
          end

          @position = result.end_pos if result.fraction.positive?
          break if result.fraction == 1.0 || !result.plane_normal

          time_left -= time_left * result.fraction
          @velocity = clip_velocity(@velocity, result.plane_normal)
          if @velocity.dot(primal_velocity) <= 0
            @velocity = Math::Vec3::ORIGIN
            return
          end
        end
      end

      def clip_velocity(velocity, normal)
        backoff = velocity.dot(normal)
        Math::Vec3.new(
          stop_epsilon_component(velocity.x - normal.x * backoff),
          stop_epsilon_component(velocity.y - normal.y * backoff),
          stop_epsilon_component(velocity.z - normal.z * backoff)
        )
      end

      def stop_epsilon_component(value)
        value > -STOP_EPSILON && value < STOP_EPSILON ? 0.0 : value
      end

      def apply_wall_friction(normal)
        d = normal.dot(forward) + 0.5
        return if d >= 0

        into = normal * normal.dot(@velocity)
        side = @velocity - into
        @velocity = Math::Vec3.new(side.x * (1.0 + d), side.y * (1.0 + d), @velocity.z)
      end

      def noclip_move(dt, keys)
        wish = Math::Vec3::ORIGIN
        wish = wish + forward_flat * FORWARD_SPEED if keys[SDL::SCANCODE_W]
        wish = wish - forward_flat * BACK_SPEED if keys[SDL::SCANCODE_S]
        wish = wish + right_flat * SIDE_SPEED if keys[SDL::SCANCODE_D]
        wish = wish - right_flat * SIDE_SPEED if keys[SDL::SCANCODE_A]
        wish = wish + Math::Vec3.new(0.0, 0.0, UP_SPEED) if keys[SDL::SCANCODE_SPACE]
        wish = wish - Math::Vec3.new(0.0, 0.0, UP_SPEED) if keys[SDL::SCANCODE_C]

        wish_len = wish.length
        if wish_len > MAX_SPEED
          wish = wish * (MAX_SPEED / wish_len)
        end

        @velocity = wish
        @position = @position + @velocity * dt
      end
    end
  end
end
