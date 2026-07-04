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
                   fov: 90.0, near: 4.0, far: 6144.0)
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
      GLU.Perspective(fov_y(aspect), aspect, @near, @far)
    end

    # Quake's fov cvar is the horizontal FOV on a 4:3 screen. Like
    # Quakespasm's fov_adapt (Hor+), the vertical FOV stays at its 4:3
    # value on wide screens and the horizontal FOV widens instead --
    # otherwise widescreen crops the view and the weapon model.
    def fov_y(_aspect = nil)
      2.0 * ::Math.atan(::Math.tan(deg2rad(@fov) / 2.0) * 0.75) * 180.0 / ::Math::PI
    end

    # Actual horizontal FOV for a given aspect (follows from fov_y)
    def fov_x(aspect)
      2.0 * ::Math.atan(::Math.tan(deg2rad(fov_y) / 2.0) * aspect) * 180.0 / ::Math::PI
    end

    # R_SetFrustum: 4 view-frustum planes as [normal, dist] pairs, where a
    # point is inside when normal.dot(point) - dist >= 0.
    def frustum_planes(aspect)
      vecs = quake_angle_vectors
      forward = vecs.fetch(:forward)
      right = vecs.fetch(:right)
      up = vecs.fetch(:up)

      fx = fov_x(aspect)
      fy = fov_y
      normals = [
        rotate_around_axis(forward, up, -(90.0 - fx / 2.0)),
        rotate_around_axis(forward, up, 90.0 - fx / 2.0),
        rotate_around_axis(forward, right, 90.0 - fy / 2.0),
        rotate_around_axis(forward, right, -(90.0 - fy / 2.0))
      ]
      normals.map { |normal| [normal, normal.dot(@position)] }
    end

    def apply_gl
      GL.MatrixMode(GL::MODELVIEW)
      GL.LoadIdentity

      # Quake coords (X-forward, Y-left, Z-up) -> GL coords (X-right, Y-up, Z-backward)
      # Rotate -90 around X to convert Z-up to Y-up
      # Rotate 90 around Z to convert X-forward to -Z-backward
      GL.Rotatef(-90.0, 1.0, 0.0, 0.0)  # Z-up -> Y-up
      GL.Rotatef(90.0, 0.0, 0.0, 1.0)   # X-forward -> GL

      GL.Rotatef(-@roll, 1.0, 0.0, 0.0)
      GL.Rotatef(-@pitch, 0.0, 1.0, 0.0)
      GL.Rotatef(-@yaw, 0.0, 0.0, 1.0)
      GL.Translatef(-@position.x, -@position.y, -@position.z)
    end

    private

    def deg2rad(deg)
      deg * ::Math::PI / 180.0
    end

    # Rodrigues rotation of v around unit axis by degrees
    def rotate_around_axis(v, axis, degrees)
      rad = deg2rad(degrees)
      cos = ::Math.cos(rad)
      sin = ::Math.sin(rad)
      cross = axis.cross(v)
      dot = axis.dot(v)
      Math::Vec3.new(
        v.x * cos + cross.x * sin + axis.x * dot * (1.0 - cos),
        v.y * cos + cross.y * sin + axis.y * dot * (1.0 - cos),
        v.z * cos + cross.z * sin + axis.z * dot * (1.0 - cos)
      )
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
