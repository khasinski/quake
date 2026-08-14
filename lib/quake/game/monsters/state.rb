# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Small math helpers shared by the AI (QuakeC builtins).
      module Util
        module_function

        # mathlib vectoyaw()
        def vectoyaw(vec)
          return 0.0 if vec.x.zero? && vec.y.zero?

          yaw = ::Math.atan2(vec.y, vec.x) * 180.0 / ::Math::PI
          yaw += 360.0 if yaw.negative?
          yaw
        end

        def anglemod(v)
          Physics::MonsterMove.anglemod(v)
        end

        # makevectors() for a monster (pitch/roll 0): returns
        # [v_forward, v_right, v_up].
        def makevectors(yaw)
          rad = yaw * ::Math::PI / 180.0
          cy = ::Math.cos(rad)
          sy = ::Math.sin(rad)
          [Math::Vec3.new(cy, sy, 0.0),
           Math::Vec3.new(sy, -cy, 0.0),
           Math::Vec3.new(0.0, 0.0, 1.0)]
        end
      end

      # Per-monster runtime state, layered over a Quake::Entity.  Fields the
      # renderer/engine cares about (position, angles, frame, health, flags,
      # velocity, effects) are delegated to the entity; QuakeC-only fields
      # live here.
      class MonsterState
        attr_reader :ent, :monster_class
        attr_accessor :mins, :maxs, :view_ofs,
                      :ideal_yaw, :yaw_speed,
                      :enemy, :oldenemy, :goalentity, :movetarget,
                      :think, :nextthink, :touch,
                      :pausetime, :attack_finished, :attack_state,
                      :pain_finished, :search_time, :show_hostile,
                      :cnt, :lefty, :inpain, :waitmin, :movedist,
                      :enemy_vis, :enemy_infront, :enemy_range, :enemy_yaw,
                      :pending, :spawned, :dead, :effect_handle

        def initialize(ent, monster_class)
          @ent = ent
          @monster_class = monster_class
          @mins = Math::Vec3::ORIGIN
          @maxs = Math::Vec3::ORIGIN
          @view_ofs = Math::Vec3::ORIGIN
          @ideal_yaw = 0.0
          @yaw_speed = 0.0
          @enemy = nil
          @oldenemy = nil
          @goalentity = nil
          @movetarget = nil
          @think = nil
          @nextthink = 0.0
          @touch = nil
          @pausetime = 0.0
          @attack_finished = 0.0
          @attack_state = 0
          @pain_finished = 0.0
          @search_time = 0.0
          @show_hostile = 0.0
          @cnt = 0
          @lefty = 0
          @inpain = 0
          @waitmin = 0.0
          @movedist = 0.0
          @enemy_vis = false
          @enemy_infront = false
          @enemy_range = RANGE_FAR
          @enemy_yaw = 0.0
          @pending = []
          @spawned = false
          @dead = false
          @effect_handle = nil
          self.takedamage = DAMAGE_NO # entities start with takedamage NO
        end

        def classname = ent.classname
        def spawnflags = ent.spawnflags.to_i
        def target = ent.target
        def targetname = ent.targetname

        def origin = ent.position

        def origin=(v)
          ent.position = v
        end

        def health = ent.health.to_f

        def health=(v)
          ent.health = v.to_f
        end

        def angles_y = ent.angles.y

        def angles_y=(v)
          a = ent.angles
          ent.angles = Math::Vec3.new(a.x, v, a.z)
        end

        def flags = ent.flags.to_i

        def flags=(v)
          ent.flags = v
        end

        def frame = ent.frame.to_i

        def frame=(v)
          ent.frame = v
        end

        def effects = ent.effects.to_i

        def effects=(v)
          ent.effects = v
        end

        def velocity = ent.velocity || Math::Vec3::ORIGIN

        def velocity=(v)
          ent.velocity = v
        end

        def skin = ent.skin.to_i

        def skin=(v)
          ent.skin = v
        end

        # solid / movetype / takedamage mirror onto the entity's ivars so the
        # engine's existing damage/trace filters see them without entity.rb
        # changes.
        def solid = @solid.to_i

        def solid=(v)
          @solid = v
          ent.instance_variable_set(:@solid, v)
        end

        def movetype = @movetype.to_i

        def movetype=(v)
          @movetype = v
          ent.instance_variable_set(:@movetype, v)
        end

        def takedamage = @takedamage.to_i

        def takedamage=(v)
          @takedamage = v
          ent.instance_variable_set(:@takedamage, v)
        end

        def size = maxs - mins
        def size_z = maxs.z - mins.z
        def absmin = origin + mins
        def absmax = origin + maxs

        # AI-target protocol (monsters can be enemies of other monsters).
        def items = 0
      end

      # Base class for the per-monster definitions.  Provides the $frame
      # bookkeeping and the [$frame, next_state] { code } state-machine DSL
      # matching the QuakeC macro expansion.
      class Definition
        StateDef = Struct.new(:frame, :next_state, :block)

        class << self
          def frames = @frames ||= {}
          def states = @states ||= {}
          def th_states = @th_states ||= {}

          def classname(name = nil)
            @classname = name if name
            @classname
          end

          # Registers a $frame line: prefix1..prefixN in model order
          # (frame 0 = first $frame of the .qc file).
          def frame_seq(prefix, count)
            @frame_count ||= 0
            1.upto(count) do |i|
              frames[:"#{prefix}#{i}"] = @frame_count
              @frame_count += 1
            end
          end

          # void() name = [ $frame, next_state ] { block };
          def state(name, frame, next_state, &blk)
            states[name] = StateDef.new(frames.fetch(frame), next_state, blk)
          end

          # Compact helper for regular runs of states: name1..nameN over
          # frame_prefix1..N.  The last state links to then_state (defaults
          # to looping back to name1).  args[i] is yielded to the block.
          def sequence(name, frame_prefix, count, then_state: nil, args: nil, &blk)
            1.upto(count) do |i|
              nxt = i == count ? (then_state || :"#{name}1") : :"#{name}#{i + 1}"
              arg = args && args[i - 1]
              wrapped = blk && proc { |m, w| blk.call(m, w, arg) }
              state(:"#{name}#{i}", :"#{frame_prefix}#{i}", nxt, &wrapped)
            end
          end

          # self.th_<kind> assignment; value is a state symbol or a proc
          # (for choosers like zombie_missile / sham_melee).
          def th(kind, value)
            th_states[kind] = value
          end

          def th_stand(m, w) = enter(:stand, m, w)
          def th_walk(m, w) = enter(:walk, m, w)
          def th_run(m, w) = enter(:run, m, w)
          def th_missile(m, w) = enter(:missile, m, w)
          def th_melee(m, w) = enter(:melee, m, w)

          def melee? = th_states.key?(:melee)
          def missile? = th_states.key?(:missile)

          # State symbol for self.think = self.th_run (ai.qc HuntTarget).
          def run_state_name = th_states.fetch(:run)

          private

          def enter(kind, m, w)
            v = th_states.fetch(kind)
            v.is_a?(Symbol) ? Monsters.run_state(m, v, w) : v.call(m, w)
          end
        end
      end
    end
  end
end
