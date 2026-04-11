# frozen_string_literal: true

require "json"
require "sdl2"

module Quake
  module Debug
    # DSL for scripting headless game runs.
    #
    # Example script.rb:
    #
    #   load_map "maps/e1m1.bsp"
    #   teleport 480, 600, 96, yaw: 90
    #   ticks 30
    #   screenshot "shots/start.png"
    #
    #   hold :w
    #   ticks 60                # 1 second forward
    #   release :w
    #
    #   ticks 30
    #   screenshot "shots/forward.png"
    #   dump_state
    class Script
      DEFAULT_DT = 1.0 / 60.0

      KEY_MAP = {
        w: SDL::SCANCODE_W, a: SDL::SCANCODE_A,
        s: SDL::SCANCODE_S, d: SDL::SCANCODE_D,
        space: SDL::SCANCODE_SPACE,
        ctrl: SDL::SCANCODE_LCTRL,
        shift: SDL::SCANCODE_LSHIFT,
        c: SDL::SCANCODE_C
      }.freeze

      def initialize(engine, output: $stdout)
        @engine = engine
        @output = output
        @held = {}
      end

      def run_file(path)
        instance_eval(File.read(path), path)
      end

      def run_block(&block)
        instance_eval(&block)
      end

      # ---- Map / level ----

      def load_map(map_name)
        @output.puts ">> load_map #{map_name}"
        @engine.load_map(map_name)
      end

      # ---- Player control ----

      def teleport(x, y, z, yaw: nil, pitch: nil)
        @output.puts ">> teleport (#{x}, #{y}, #{z}) yaw=#{yaw} pitch=#{pitch}"
        @engine.teleport(x, y, z, yaw: yaw, pitch: pitch)
      end

      def set_yaw(yaw)
        @engine.player.instance_variable_set(:@yaw, yaw.to_f)
      end

      def set_pitch(pitch)
        @engine.player.instance_variable_set(:@pitch, pitch.to_f)
      end

      def noclip(enabled = true)
        @engine.player.noclip = enabled
      end

      # ---- Input ----

      def hold(key)
        sc = scancode(key)
        @held[sc] = true
        @engine.set_key(sc, true)
      end

      def release(key)
        sc = scancode(key)
        @held[sc] = false
        @engine.set_key(sc, false)
      end

      def press(key, frames: 2)
        hold(key)
        ticks(frames)
        release(key)
      end

      def clear_keys
        @held = {}
        @engine.clear_keys
      end

      # ---- Time ----

      def ticks(count, dt: DEFAULT_DT)
        count.to_i.times { @engine.tick(dt) }
      end

      def wait_seconds(seconds, dt: DEFAULT_DT)
        ticks((seconds / dt).round, dt: dt)
      end

      # ---- Output ----

      def screenshot(filename)
        FileUtils.mkdir_p(File.dirname(filename)) if filename.include?("/")
        @engine.screenshot(filename)
        @output.puts ">> screenshot #{filename}"
      end

      def dump_state
        state = @engine.dump_state
        @output.puts ">> state"
        @output.puts JSON.pretty_generate(state)
        state
      end

      # Print just specific fields
      def dump(*paths)
        state = @engine.dump_state
        paths.each do |path|
          value = path.to_s.split(".").inject(state) do |acc, key|
            acc.is_a?(Hash) ? acc[key.to_sym] : nil
          end
          @output.puts "  #{path} = #{value.inspect}"
        end
      end

      def find_entity(classname:, targetname: nil)
        @engine.entities.find do |e|
          e.classname == classname && (targetname.nil? || e.targetname == targetname)
        end
      end

      def list_entities(classname_pattern = nil)
        ents = @engine.entities
        if classname_pattern
          re = Regexp.new(classname_pattern)
          ents = ents.select { |e| e.classname =~ re }
        end
        ents.each do |e|
          @output.puts "  #{e.classname} pos=#{[e.position.x, e.position.y, e.position.z].inspect} " \
                       "target=#{e.target.inspect} targetname=#{e.targetname.inspect}"
        end
        ents.size
      end

      # Trigger a brush entity by name (simulates a button press)
      def trigger(target_name)
        @engine.brush_game.send(:fire_targets, target_name)
        @output.puts ">> trigger #{target_name}"
      end

      def log(msg)
        @output.puts msg
      end

      private

      def scancode(key)
        case key
        when Symbol then KEY_MAP.fetch(key) { raise "Unknown key: #{key}" }
        when Integer then key
        else raise "Unknown key: #{key.inspect}"
        end
      end
    end
  end
end

require "fileutils"
