# frozen_string_literal: true

require_relative "../physics/monster_move"

module Quake
  module Game
    # Faithful port of the QuakeC v1.06 monster AI for the shareware
    # Episode 1 monsters (ai.qc, fight.qc, monsters.qc, combat.qc plus
    # soldier.qc, dog.qc, zombie.qc, wizard.qc, demon.qc, shambler.qc).
    #
    # The module is self-contained: it operates on Quake::Entity objects plus
    # a Monsters::World context (see monsters/world.rb) that supplies traces,
    # the player target, the clock, an injectable random source and callbacks
    # for everything that needs engine facilities (sounds, projectiles, gibs,
    # backpacks, target firing, beams).
    #
    # Public API:
    #   Monsters.monster_classname?(name)
    #   Monsters.setup(ent, world)            -> MonsterState (spawn function)
    #   Monsters.update(ent, dt, world)       -> run 0.1s think ticks
    #   Monsters.damage(ent, amount, attacker, world, inflictor: nil)
    #   Monsters.use(ent, activator, world)   -> monsters.qc monster_use
    #   Monsters.state(ent) / Monsters.frame(ent)
    #   Monsters.radius_damage_scale(ent)     -> combat.qc shambler rule
    module Monsters
      # defs.qc constants
      RANGE_MELEE = 0
      RANGE_NEAR = 1
      RANGE_MID = 2
      RANGE_FAR = 3

      AS_STRAIGHT = 1
      AS_SLIDING = 2
      AS_MELEE = 3
      AS_MISSILE = 4

      DAMAGE_NO = 0
      DAMAGE_YES = 1
      DAMAGE_AIM = 2

      SOLID_NOT = 0
      SOLID_TRIGGER = 1
      SOLID_BBOX = 2
      SOLID_SLIDEBOX = 3

      MOVETYPE_NONE = 0
      MOVETYPE_STEP = 4
      MOVETYPE_BOUNCE = 10

      CHAN_AUTO = 0
      CHAN_WEAPON = 1
      CHAN_VOICE = 2
      CHAN_ITEM = 3
      CHAN_BODY = 4

      EF_MUZZLEFLASH = 2

      FL_FLY = Physics::MonsterMove::FL_FLY
      FL_SWIM = Physics::MonsterMove::FL_SWIM
      FL_MONSTER = 32
      FL_NOTARGET = 128
      FL_ONGROUND = Physics::MonsterMove::FL_ONGROUND
      FL_PARTIALGROUND = Physics::MonsterMove::FL_PARTIALGROUND

      IT_INVISIBILITY = 524_288

      # zombie.qc
      SPAWN_CRUCIFIED = 1

      REGISTRY = {}

      def self.register(definition)
        REGISTRY[definition.classname] = definition
      end

      def self.monster_classname?(name)
        REGISTRY.key?(name)
      end

      # Spawn-time entry point: the monster_<name>() QuakeC spawn function.
      # Returns the MonsterState, or nil (monster removed / unknown class).
      def self.setup(ent, world)
        definition = REGISTRY[ent.classname]
        return nil unless definition
        return nil if world.deathmatch.to_i != 0 # "if (deathmatch) remove(self)"

        m = MonsterState.new(ent, definition)
        ent.instance_variable_set(:@monster_state, m)
        world.monsters << m
        definition.spawn(m, world)
        m.spawned = true
        m
      end

      # Per-frame update; runs any due 0.1s QuakeC think ticks plus the
      # minimal MOVETYPE_STEP ballistics needed for leaps and falling corpses.
      def self.update(ent, dt, world)
        m = resolve(ent)
        return unless m

        step_physics(m, dt, world)
        process_pending(m, world)

        guard = 0
        while m.think && m.nextthink&.positive? && world.game_time >= m.nextthink &&
              guard < 12
          guard += 1
          think = m.think
          m.nextthink = 0.0
          run_think(m, think, world)
        end

        check_movetarget(m, world) if m.spawned && m.health > 0
        m
      end

      # combat.qc T_Damage, monster-target side.  `amount` is the final
      # damage (the attacker's quad multiplier is applied by the caller, as
      # T_Damage does before reaching the target).  Returns damage taken.
      def self.damage(ent, amount, attacker, world, inflictor: nil)
        m = resolve(ent)
        return 0.0 unless m

        # An engine-side player attacker is normalized to the world's player
        # target so enemy/oldenemy tracking uses one canonical object.
        if attacker && world.player && !attacker.equal?(world.player) &&
           attacker.respond_to?(:classname) && attacker.classname == "player"
          attacker = world.player
        end
        Combat.t_damage(m, amount, attacker, world, inflictor: inflictor)
      end

      # monsters.qc monster_use: using a monster makes it angry at the
      # current activator.
      def self.use(ent, activator, world)
        m = resolve(ent)
        return unless m
        return if m.enemy
        return if m.health <= 0

        activator ||= world.player
        return unless activator
        return if (activator.items.to_i & IT_INVISIBILITY) != 0
        return if (activator.flags.to_i & FL_NOTARGET) != 0
        return unless activator.respond_to?(:classname) && activator.classname == "player"

        # Delay reaction so if the monster is teleported, its sound is still
        # heard.
        m.enemy = activator
        m.nextthink = world.game_time + 0.1
        m.think = :__found_target
      end

      def self.state(ent)
        resolve(ent)
      end

      def self.frame(ent)
        resolve(ent)&.frame
      end

      # combat.qc T_RadiusDamage: "shambler takes half damage from all
      # explosions".  The engine's radius-damage path should scale by this.
      def self.radius_damage_scale(ent)
        classname = ent.respond_to?(:classname) ? ent.classname : nil
        classname == "monster_shambler" ? 0.5 : 1.0
      end

      # monsters.qc [$frame, next] macro expansion: set frame, schedule the
      # next state in 0.1s, then run the state code (which may override
      # think/nextthink).
      def self.run_state(m, name, world)
        sd = m.monster_class.states.fetch(name)
        m.frame = sd.frame
        m.nextthink = world.game_time + 0.1
        m.think = sd.next_state
        sd.block&.call(m, world)
      end

      def self.run_think(m, name, world)
        case name
        when :__walkmonster_start_go then Ai.walkmonster_start_go(m, world)
        when :__flymonster_start_go then Ai.flymonster_start_go(m, world)
        when :__swimmonster_start_go then Ai.swimmonster_start_go(m, world)
        when :__found_target then Ai.found_target(m, world)
        else
          run_state(m, name, world)
        end
      end

      # Damage dispatch used by monster attacks: the target is either the
      # player (routed through the engine callback) or another monster
      # (full monster-side T_Damage, which drives infighting).
      def self.damage_target(m, targ, amount, world, inflictor: nil)
        if targ.is_a?(MonsterState)
          Combat.t_damage(targ, amount, m, world, inflictor: inflictor)
        elsif targ.respond_to?(:classname) && targ.classname == "player"
          world.damage_player(amount, attacker: m, inflictor: inflictor || m)
        end
      end

      def self.target_takes_damage?(targ)
        if targ.is_a?(MonsterState)
          targ.takedamage != DAMAGE_NO
        elsif targ.respond_to?(:health)
          targ.health.to_f.positive?
        else
          false
        end
      end

      # ---- internals ---------------------------------------------------

      def self.resolve(ent)
        return ent if ent.is_a?(MonsterState)

        ent.instance_variable_get(:@monster_state)
      end
      private_class_method :resolve

      # Minimal sv_phys.c SV_Physics_Step for monsters in the air (leaping
      # dogs/fiends, falling corpses): gravity, a box move, ground landing
      # and touch dispatch.
      def self.step_physics(m, dt, world)
        return unless m.movetype == MOVETYPE_STEP
        return unless (m.flags & (FL_ONGROUND | FL_FLY | FL_SWIM)).zero?
        return unless dt.positive?

        vel = m.velocity
        vel = Math::Vec3.new(vel.x, vel.y, vel.z - world.gravity * dt)
        m.velocity = vel

        trace = world.trace_box(m, m.origin, m.origin + vel * dt)
        m.origin = trace.end_pos unless trace.all_solid

        # Leap attacks touch the player on overlap while airborne.
        if m.touch && (player = world.player) && player.health.to_f.positive?
          if boxes_overlap?(m.absmin, m.absmax,
                            player.origin + player.mins, player.origin + player.maxs)
            dispatch_touch(m, player, world)
          end
        end

        return unless trace.fraction < 1.0

        if trace.plane_normal && trace.plane_normal.z > 0.7
          m.flags |= FL_ONGROUND
          m.velocity = Math::Vec3::ORIGIN
        end
        dispatch_touch(m, nil, world) if m.touch
      end
      private_class_method :step_physics

      def self.dispatch_touch(m, other, world)
        touch = m.touch
        return unless touch

        m.monster_class.public_send(touch, m, other, world)
      end
      private_class_method :dispatch_touch

      # Timed sub-attacks (wizard Wiz_FastFire firer entities).
      def self.process_pending(m, world)
        return if m.pending.empty?

        due, rest = m.pending.partition { |ev| world.game_time >= ev[:time] }
        m.pending = rest
        due.each { |ev| ev[:fire].call(m, ev, world) }
      end
      private_class_method :process_pending

      # ai.qc t_movetarget: path corner touch (SOLID_TRIGGER overlap).
      def self.check_movetarget(m, world)
        corner = m.movetarget
        return unless corner
        return if m.enemy # fighting, not following a path
        return unless corner.respond_to?(:path_corner?) && corner.path_corner?
        return unless boxes_overlap?(m.absmin, m.absmax, corner.absmin, corner.absmax)

        next_ent = corner.target && world.find_targetname(corner.target)
        if next_ent
          m.goalentity = m.movetarget = Ai::Goal.new(next_ent)
          m.ideal_yaw = Util.vectoyaw(m.goalentity.origin - m.origin)
        else
          m.movetarget = nil
          m.goalentity = nil
          m.pausetime = world.game_time + 999_999
          m.monster_class.th_stand(m, world)
        end
      end
      private_class_method :check_movetarget

      def self.boxes_overlap?(amin, amax, bmin, bmax)
        %i[x y z].all? do |axis|
          amin.public_send(axis) <= bmax.public_send(axis) &&
            amax.public_send(axis) >= bmin.public_send(axis)
        end
      end
    end
  end
end

require_relative "monsters/world"
require_relative "monsters/state"
require_relative "monsters/ai"
require_relative "monsters/fight"
require_relative "monsters/combat"
require_relative "monsters/soldier"
require_relative "monsters/dog"
require_relative "monsters/zombie"
require_relative "monsters/wizard"
require_relative "monsters/demon"
require_relative "monsters/shambler"
