# frozen_string_literal: true

require "opengl"
require_relative "../math/vec3"

module Quake
  module Renderer
    # Renders the first-person weapon view model.
    # Uses the same projection as the world camera. Depth range is compressed
    # to [0, 0.3] so the weapon always draws in front of world geometry
    # without z-fighting (matches GLQuake's R_DrawViewModel).
    class GLViewmodel
      # Quake bob cvars (from view.c)
      CL_BOB      = 0.02   # cl_bob: amplitude multiplier
      CL_BOBCYCLE = 0.6    # cl_bobcycle: seconds per full bob cycle
      CL_BOBUP    = 0.5    # cl_bobup: fraction of cycle spent going up
      VIEWMODEL_Z_FUDGE = 2.0 # scr_viewsize 100 in Quake's V_CalcRefdef

      # Current bob value (applied to camera Z by the game loop)
      attr_reader :bob

      def initialize(pak, palette)
        @pak = pak
        @palette = palette
        @weapon_renderers = {} # model_path -> GLAliasModel
        @time = 0.0
        @bob_speed = 0.0
        @bob = 0.0
        @current_model_path = nil
        @animation_frames = []
        @animation_time = 0.0
      end

      def set_weapon(model_path)
        return if model_path == @current_model_path
        @current_model_path = model_path
        @animation_frames = []
        @animation_time = 0.0
        load_weapon(model_path) unless @weapon_renderers.key?(model_path)
      end

      def update(dt, speed)
        @time += dt
        @bob_speed = speed
        @bob = calc_bob
        @animation_time += dt if @animation_frames.any?
      end

      def play_attack(frames)
        @animation_frames = frames.to_a
        @animation_time = 0.0
      end

      def render(camera, aspect, visible: true, ambient_light: 200.0, shade_light: 200.0)
        return unless visible
        return unless @current_model_path

        gl_model = @weapon_renderers[@current_model_path]
        return unless gl_model

        # Compress depth range so weapon always appears in front of world
        GL.DepthRange(0.0, 0.3)
        # Weapon origin = view origin + forward*bob*0.4 plus the default
        # scr_viewsize 100 fudge from Quake's V_CalcRefdef. The camera
        # position already carries the vertical bob, and in C the gun's
        # own +bob cancels against the camera's, so none is added here.
        # The fudge is applied along the view's up axis (not world Z as in
        # the C source): a world-Z offset swings the gun down/away as the
        # view pitches, while the reference's gun stays glued to the view.
        pos = camera.position +
              camera.forward * (@bob * 0.4) +
              camera.up * VIEWMODEL_Z_FUDGE

        GL.Enable(GL::TEXTURE_2D)

        gl_model.render(
          frame_index: current_frame,
          lerp: 0.0,
          position: pos,
          # CalcGunAngle sets viewent pitch to -viewpitch and
          # R_RotateForEntity negates it again, so the gun's world rotation
          # is +viewpitch -- it pitches with the view.
          yaw: camera.yaw,
          pitch: camera.pitch,
          roll: camera.roll,
          ambient_light: ambient_light,
          shade_light: shade_light,
          view_model: true
        )

        GL.DepthRange(0.0, 1.0)
      end

      private

      # Exact V_CalcBob from Quake's view.c
      def calc_bob
        speed = @bob_speed

        # Asymmetric cycle: spend cl_bobup fraction going up, rest going down
        cycle = @time - (@time / CL_BOBCYCLE).floor * CL_BOBCYCLE
        cycle /= CL_BOBCYCLE

        if cycle < CL_BOBUP
          cycle = ::Math::PI * cycle / CL_BOBUP
        else
          cycle = ::Math::PI + ::Math::PI * (cycle - CL_BOBUP) / (1.0 - CL_BOBUP)
        end

        # 30% constant offset + 70% oscillation, proportional to speed
        bob = speed * CL_BOB
        bob = bob * 0.3 + bob * 0.7 * ::Math.sin(cycle)
        bob.clamp(-7.0, 4.0)
      end

      def current_frame
        return 0 if @animation_frames.empty?

        idx = (@animation_time * 10.0).to_i
        if idx >= @animation_frames.size
          @animation_frames = []
          @animation_time = 0.0
          return 0
        end

        @animation_frames[idx]
      end

      def load_weapon(model_path)
        begin
          data = @pak.read(model_path)
          return unless data

          mdl = Mdl::Reader.new(data).parse
          @weapon_renderers[model_path] = GLAliasModel.new(mdl, @palette)
          puts "  Loaded weapon model: #{model_path}"
        rescue => e
          puts "  Failed to load weapon #{model_path}: #{e.message}"
          @weapon_renderers[model_path] = nil
        end
      end
    end
  end
end
