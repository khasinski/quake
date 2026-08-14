# frozen_string_literal: true

module Quake
  module Game
    module Monsters
      # Context object the monster AI runs against.  Everything the AI needs
      # from the engine goes through here: traces, the clock, the player
      # target, an injectable random source, and callbacks for effects the
      # module cannot produce on its own (sounds, projectiles, gibs,
      # backpacks, beams, target firing).
      #
      # All callbacks are optional procs; unset ones are no-ops so the AI can
      # run headless in tests.
      class World
        attr_accessor :level, :brush_entities, :entities, :player,
                      :game_time, :skill, :coop, :deathmatch, :gravity, :rng,
                      :sight_entity, :sight_entity_time,
                      :total_monsters, :killed_monsters, :monsters,
                      # trace overrides (tests / engine specializations)
                      :trace_point_hook, :trace_box_hook, :point_contents_hook,
                      :pvs_hook,
                      # engine callbacks
                      :on_sound, :on_damage_player, :on_spawn_projectile,
                      :on_throw_gib, :on_throw_head, :on_spawn_backpack,
                      :on_fire_targets, :on_monster_killed,
                      :on_spawn_beam, :on_spawn_meat_spray,
                      :on_spawn_effect, :on_update_effect, :on_remove_effect,
                      :on_muzzle_flash, :on_dprint, :find_targetname_hook

        def initialize(level: nil, brush_entities: nil, entities: nil,
                       player: nil, game_time: 0.0, skill: 0, coop: 0,
                       deathmatch: 0, gravity: 800.0, rng: Random.new)
          @level = level
          @brush_entities = brush_entities
          @entities = entities
          @player = player
          @game_time = game_time
          @skill = skill
          @coop = coop
          @deathmatch = deathmatch
          @gravity = gravity
          @rng = rng
          @sight_entity = nil
          @sight_entity_time = -1.0
          @total_monsters = 0
          @killed_monsters = 0
          @monsters = []
        end

        # QuakeC random(): float in [0, 1)
        def random
          rng.rand
        end

        # weapons.qc crandom(): float in (-1, 1)
        def crandom
          2.0 * (random - 0.5)
        end

        # SV_Move point trace through hull 0 (traceline MOVE_NOMONSTERS).
        def trace_point(p1, p2)
          return trace_point_hook.call(p1, p2) if trace_point_hook
          return open_trace(p2) unless level

          Physics::HullTrace.trace_world_and_entities(
            level, p1, p2, brush_entities, hull_num: 0
          )
        end

        # SV_Move box trace: hull selected from the mover's box like
        # SV_HullForEntity (32-wide boxes hull 1, 64-wide hull 2).
        def trace_box(mover, p1, p2)
          return trace_box_hook.call(mover, p1, p2) if trace_box_hook
          return open_trace(p2) unless level

          hull = Physics::MonsterMove.hull_for_size(mover.mins, mover.maxs)
          Physics::HullTrace.trace_world_and_entities(
            level, p1, p2, brush_entities, hull_num: hull
          )
        end

        # SV_PointContents (hull 0)
        def point_contents(point)
          return point_contents_hook.call(point) if point_contents_hook
          return Physics::CONTENTS_EMPTY unless level

          Physics::HullTrace.point_contents(
            Physics::HullTrace.hull0_clipnodes(level), level.planes,
            level.models[0].head_nodes[0], point
          )
        end

        # PF_checkclient PVS gate; default everything-visible (the traceline
        # in visible() still applies).
        def pvs_visible?(from, to)
          pvs_hook ? pvs_hook.call(from, to) : true
        end

        # pr_cmds.c PF_checkclient: the client that might be visible, or nil.
        def checkclient(m)
          return nil unless player
          return nil unless player.health.to_f.positive?
          return nil unless pvs_visible?(m.origin + m.view_ofs,
                                         player.origin + player.view_ofs)

          player
        end

        # QuakeC traceline(spot1, spot2, FALSE, self) equivalent: clip to the
        # world, then find the nearest damageable target (player or living
        # monster other than `m`) along the segment.  Returns
        # [target_or_nil, end_pos, world_trace].
        def shot_target(m, from, to)
          tr = trace_point(from, to)
          best_t = tr.fraction
          best = nil
          shot_candidates(m).each do |cand|
            t = ray_box(from, to, cand.origin + cand.mins, cand.origin + cand.maxs)
            next unless t && t <= best_t

            best_t = t
            best = cand
          end
          [best, from + (to - from) * best_t, tr]
        end

        def shot_candidates(m)
          list = []
          list << player if player && player.health.to_f.positive?
          monsters.each do |o|
            next if o.equal?(m)
            next if o.health.to_f <= 0
            next if o.takedamage == DAMAGE_NO
            next if o.solid == SOLID_NOT

            list << o
          end
          list
        end

        # Slab-method segment/AABB intersection; returns entry t in [0,1].
        def ray_box(from, to, bmin, bmax)
          tmin = 0.0
          tmax = 1.0
          %i[x y z].each do |axis|
            o = from.public_send(axis)
            d = to.public_send(axis) - o
            lo = bmin.public_send(axis)
            hi = bmax.public_send(axis)
            if d.abs < 1e-9
              return nil if o < lo || o > hi
            else
              t1 = (lo - o) / d
              t2 = (hi - o) / d
              t1, t2 = t2, t1 if t1 > t2
              tmin = t1 if t1 > tmin
              tmax = t2 if t2 < tmax
              return nil if tmin > tmax
            end
          end
          tmin
        end

        # ---- callbacks -------------------------------------------------

        def play_sound(m, chan, name, vol = 1.0, attn = :norm)
          on_sound&.call(m, chan, name, vol, attn)
        end

        def damage_player(amount, attacker:, inflictor: nil)
          on_damage_player&.call(amount, attacker, inflictor)
        end

        def spawn_projectile(**kwargs)
          on_spawn_projectile&.call(**kwargs)
        end

        def throw_gib(**kwargs)
          on_throw_gib&.call(**kwargs)
        end

        def throw_head(m, **kwargs)
          on_throw_head&.call(m, **kwargs)
        end

        def spawn_backpack(m, **kwargs)
          on_spawn_backpack&.call(m, **kwargs)
        end

        def fire_targets(target, activator:)
          on_fire_targets&.call(target, activator)
        end

        def monster_killed(m)
          @killed_monsters += 1
          on_monster_killed&.call(m)
        end

        def spawn_beam(**kwargs)
          on_spawn_beam&.call(**kwargs)
        end

        def spawn_meat_spray(origin:, velocity:)
          on_spawn_meat_spray&.call(origin, velocity)
        end

        def spawn_effect(**kwargs)
          on_spawn_effect&.call(**kwargs)
        end

        def update_effect(handle, frame:)
          on_update_effect&.call(handle, frame)
        end

        def remove_effect(handle)
          on_remove_effect&.call(handle)
        end

        def muzzle_flash(m)
          on_muzzle_flash&.call(m)
        end

        def dprint(msg)
          on_dprint&.call(msg)
        end

        # QuakeC find(world, targetname, name)
        def find_targetname(name)
          return find_targetname_hook.call(name) if find_targetname_hook

          entities&.find { |e| e.targetname == name }
        end

        private

        def open_trace(end_pos)
          Physics::TraceResult.new(
            all_solid: false, start_solid: false, in_open: true,
            in_water: false, fraction: 1.0, end_pos: end_pos,
            plane_normal: nil, plane_dist: nil
          )
        end
      end

      # Convenience adapter for the player as an AI target (engine wires the
      # real player through this or an equivalent duck type).
      class PlayerTarget
        attr_accessor :origin, :velocity, :health, :view_ofs, :items, :flags,
                      :show_hostile, :mins, :maxs, :enemy

        def initialize(origin: Math::Vec3::ORIGIN, health: 100.0)
          @origin = origin
          @velocity = Math::Vec3::ORIGIN
          @health = health
          @view_ofs = Math::Vec3.new(0.0, 0.0, 22.0)
          @items = 0
          @flags = 0
          @show_hostile = 0.0
          @mins = Math::Vec3.new(-16.0, -16.0, -24.0)
          @maxs = Math::Vec3.new(16.0, 16.0, 32.0)
          @enemy = nil
        end

        def classname
          "player"
        end

        def size_z
          maxs.z - mins.z
        end

        def absmin
          origin + mins
        end

        def absmax
          origin + maxs
        end
      end
    end
  end
end
