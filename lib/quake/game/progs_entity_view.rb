# frozen_string_literal: true

require_relative "../math/vec3"

module Quake
  module Game
    # Read-only adapter presenting one QuakeC edict with the same surface the
    # renderers already expect from Quake::Entity. This is the engine-side
    # entity_t of cl_ents.c: render-facing fields prefer decoded network
    # updates when present and fall back to the live edict before the first
    # update arrives.
    #
    # Vectors come out of the edict as plain [x, y, z] Float Arrays (the
    # server layer's representation) and are handed to the renderer as
    # Math::Vec3, which is what the GL code takes.
    class ProgsEntityView
      # Fields the renderers read through Entity#[] (the BSP entity string
      # key/value bag) mapped onto the QuakeC fields that carry the same
      # value.
      STRING_KEYS = %w[model classname netname target targetname message].freeze

      attr_reader :edict

      def initialize(server, edict, engine = nil)
        @server = server
        @edict = edict
        @engine = engine
      end

      def num = @edict.num

      # Entity#[]: the renderers only ever ask for "model", but the rest of
      # the string fields are cheap to answer and keep debug dumps working.
      def [](key)
        key = key.to_s
        return nil unless STRING_KEYS.include?(key)

        string_field(key)
      end

      def model = entity_update&.fetch(:model, nil) || string_field("model")

      def classname = string_field("classname").to_s

      def targetname = string_field("targetname")

      # Brush submodels are precached as "*1", "*2", ... (sv_main.c:1320);
      # everything else (alias models, sprites) has no submodel index.
      def model_index
        name = model
        return nil unless name&.start_with?("*")

        name[1..].to_i
      end

      def brush_entity? = !model_index.nil?

      # ED_Free parks a freed edict with no model; SV_WriteEntitiesToClient
      # (sv_main.c:466) also skips any entity without a modelindex, which is
      # how QuakeC hides entities without removing them.
      def removed?
        return true if @edict.free?

        index = entity_update&.fetch(:modelindex, nil)
        return index.to_i.zero? unless index.nil?

        @edict.modelindex.to_i.zero?
      end

      def position = vec3(entity_update&.fetch(:origin, nil) || @edict.origin)

      def angles = vec3(entity_update&.fetch(:angles, nil) || @edict.angles)

      # Entity#angle, the scalar spawn key. QuakeC folds it into angles at
      # spawn time, so the yaw is all that is left of it.
      def angle = @edict.angles[1]

      def velocity = vec3(@edict.velocity)

      def frame = entity_update&.fetch(:frame, nil)&.to_i || @edict.frame.to_i

      def skin = entity_update&.fetch(:skin, nil)&.to_i || @edict.skin.to_i

      def effects = entity_update&.fetch(:effects, nil)&.to_i || @edict.effects.to_i

      def health = @edict.health.to_f

      def flags = @edict.flags.to_i

      def items = @edict.items.to_i

      def colormap = entity_update&.fetch(:colormap, nil)&.to_i || @edict.colormap.to_i

      # Entity carries a parsed lightstyle string; QuakeC drives light styles
      # through PF_lightstyle instead, so there is never one here.
      def lightstyle = nil

      def style = -1

      # Engine::brush_entity_summaries only reaches this in legacy mode, but
      # dump_state should not explode if it ever does.
      def state = :idle

      def inspect
        "#<Quake::Game::ProgsEntityView #{@edict.num} #{classname}>"
      end

      private

      def string_field(name)
        handle = @edict[name]
        return nil if handle.nil?

        value = @server.vm.string(handle.to_i)
        value&.empty? ? nil : value
      end

      def entity_update
        @engine&.progs_entity_updates&.[](@edict.num)
      end

      def vec3(v)
        Math::Vec3.new(v[0].to_f, v[1].to_f, v[2].to_f)
      end
    end
  end
end
