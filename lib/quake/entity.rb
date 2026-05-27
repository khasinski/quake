# frozen_string_literal: true

module Quake
  # Represents a parsed entity from the BSP entities lump.
  # All Quake entities (players, monsters, items, triggers, brush models)
  # are defined as key-value property bags in the BSP entity string.
  class Entity
    attr_accessor :properties, :position, :angle, :angles, :classname,
                  :model_index, :think_time, :state, :move_dir,
                  :target, :targetname, :speed, :wait, :lip, :health,
                  :sounds, :message, :count, :spawnflags, :killtarget

    def initialize(properties = {})
      @properties = properties
      @classname = properties["classname"] || ""

      # Parse common fields
      @position = parse_vec3(properties["origin"]) || Math::Vec3::ORIGIN
      @angle = (properties["angle"] || "0").to_f
      @angles = parse_vec3(properties["angles"]) || Math::Vec3::ORIGIN

      # Brush model reference: "*1", "*2", etc.
      @model_index = nil
      if (model_str = properties["model"])
        @model_index = model_str[1..].to_i if model_str.start_with?("*")
      end

      # Targeting
      @target = properties["target"]
      @targetname = properties["targetname"]
      @killtarget = properties["killtarget"]

      # Movement/behavior
      @speed = (properties["speed"] || default_speed).to_f
      @wait = (properties["wait"] || default_wait).to_f
      @lip = (properties["lip"] || default_lip).to_f
      @health = (properties["health"] || "0").to_f
      @sounds = (properties["sounds"] || "0").to_i
      @message = properties["message"]
      @count = (properties["count"] || default_count).to_i
      @spawnflags = (properties["spawnflags"] || "0").to_i

      # Runtime state
      @state = :idle
      @think_time = 0.0
      @move_dir = Math::Vec3::ORIGIN
    end

    def [](key) = @properties[key]

    def brush_entity? = !@model_index.nil?

    def removed? = !!@removed

    def damageable?
      !removed? && @health.positive?
    end

    def take_damage(amount)
      return 0.0 unless damageable?

      @health -= amount.to_f
      @removed = true if @health <= 0
      amount.to_f
    end

    # Direction vector from the "angle" field (Quake convention)
    def forward_vector
      case @angle.to_i
      when -1 # UP
        Math::Vec3.new(0.0, 0.0, 1.0)
      when -2 # DOWN
        Math::Vec3.new(0.0, 0.0, -1.0)
      else
        rad = @angle * ::Math::PI / 180.0
        Math::Vec3.new(::Math.cos(rad), ::Math.sin(rad), 0.0)
      end
    end

    private

    def parse_vec3(str)
      return nil unless str
      parts = str.split.map(&:to_f)
      return nil unless parts.size == 3
      Math::Vec3.new(parts[0], parts[1], parts[2])
    end

    def default_speed
      case @classname
      when "func_door" then "100"
      when "func_plat" then "150"
      when "func_button" then "40"
      when "func_train" then "100"
      when "trigger_push" then "1000"
      else "100"
      end
    end

    def default_wait
      case @classname
      when "func_button" then "1"
      when "trigger_multiple" then "0.2"
      when "trigger_once", "trigger_secret", "trigger_counter" then "-1"
      else "3"
      end
    end

    def default_lip
      case @classname
      when "func_button" then "4"
      else "8"
      end
    end

    def default_count
      case @classname
      when "trigger_counter" then "2"
      else "0"
      end
    end
  end

  # Parses the BSP entity string into an array of Entity objects.
  module EntityParser
    def self.parse(entity_string)
      entities = []
      current = nil

      entity_string.each_line do |line|
        line = line.strip
        case line
        when "{"
          current = {}
        when "}"
          entities << Entity.new(current) if current
          current = nil
        else
          if current && line =~ /\A"([^"]+)"\s+"([^"]*)"\z/
            current[$1] = $2
          end
        end
      end

      entities
    end

    # Build a lookup table: targetname -> [Entity]
    def self.build_target_map(entities)
      map = Hash.new { |h, k| h[k] = [] }
      entities.each do |ent|
        map[ent.targetname] << ent if ent.targetname
      end
      map
    end
  end
end
