# frozen_string_literal: true

require "opengl"
require "glu"

module Quake
  class Camera
    attr_accessor :position, :yaw, :pitch, :roll
    attr_reader :fov, :near, :far

    SPEED = 320.0       # units per second (Quake run speed)
    SENSITIVITY = 0.15  # degrees per pixel
    MAX_MOUSE_DELTA = 50 # clamp insane deltas (e.g. first frame warp)

    def initialize(position: Math::Vec3::ORIGIN, yaw: 0.0, pitch: 0.0,
                   fov: 90.0, near: 4.0, far: 4096.0)
      @position = position
      @yaw = yaw
      @pitch = pitch
      @roll = 0.0
      @fov = fov
      @near = near
      @far = far
      @ignore_mouse = 2  # skip first N motion events (SDL warp artifacts)
    end

    def forward
      quake_angle_vectors.fetch(:forward)
    end

    def right
      quake_angle_vectors.fetch(:right)
    end

    def up
      quake_angle_vectors.fetch(:up)
    end

    def move_forward(dt)
      @position = @position + forward * (SPEED * dt)
    end

    def move_right(dt)
      @position = @position + right * (SPEED * dt)
    end

    def move_up(dt)
      @position = @position + up * (SPEED * dt)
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

    def apply_projection_gl(aspect)
      GL.MatrixMode(GL::PROJECTION)
      GL.LoadIdentity
      GLU.Perspective(@fov, aspect, @near, @far)
    end

    def apply_gl
      GL.MatrixMode(GL::MODELVIEW)
      GL.LoadIdentity

      # Quake coords (X-forward, Y-left, Z-up) -> GL coords (X-right, Y-up, Z-backward)
      # Rotate -90 around X to convert Z-up to Y-up
      # Rotate 90 around Z to convert X-forward to -Z-backward
      GL.Rotatef(-90.0, 1.0, 0.0, 0.0)  # Z-up -> Y-up
      GL.Rotatef(90.0, 0.0, 0.0, 1.0)   # X-forward -> GL

      GL.Rotatef(-@pitch, 0.0, 1.0, 0.0)
      GL.Rotatef(-@roll, 1.0, 0.0, 0.0)
      GL.Rotatef(-@yaw, 0.0, 0.0, 1.0)
      GL.Translatef(-@position.x, -@position.y, -@position.z)
    end

    private

    def deg2rad(deg)
      deg * ::Math::PI / 180.0
    end

    def quake_angle_vectors
      sy = ::Math.sin(deg2rad(@yaw))
      cy = ::Math.cos(deg2rad(@yaw))
      sp = ::Math.sin(deg2rad(@pitch))
      cp = ::Math.cos(deg2rad(@pitch))
      sr = ::Math.sin(deg2rad(@roll))
      cr = ::Math.cos(deg2rad(@roll))

      {
        forward: Math::Vec3.new(cp * cy, cp * sy, -sp),
        right: Math::Vec3.new((-sr * sp * cy) + (cr * sy),
                              (-sr * sp * sy) - (cr * cy),
                              -sr * cp),
        up: Math::Vec3.new((cr * sp * cy) + (sr * sy),
                           (cr * sp * sy) - (sr * cy),
                           cr * cp)
      }
    end
  end
end
