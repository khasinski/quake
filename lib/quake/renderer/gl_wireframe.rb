# frozen_string_literal: true

require "opengl"

module Quake
  module Renderer
    class GLWireframe
      def initialize(level)
        @level = level
        @face_polygons = precompute_polygons
        puts "Precomputed #{@face_polygons.size} face polygons"
      end

      def render(camera, aspect)
        GL.Clear(GL::COLOR_BUFFER_BIT | GL::DEPTH_BUFFER_BIT)

        camera.apply_projection_gl(aspect)
        camera.apply_gl

        GL.Color3f(0.0, 1.0, 0.0)

        @face_polygons.each do |verts|
          GL.Begin(GL::LINE_LOOP)
          verts.each { |v| GL.Vertex3f(v.x, v.y, v.z) }
          GL.End
        end
      end

      private

      def precompute_polygons
        @level.faces.map { |face| Bsp::FaceVertices.extract(@level, face) }
      end
    end
  end
end
