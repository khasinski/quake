# frozen_string_literal: true

module Quake
  module Math
    Vec3 = Data.define(:x, :y, :z) do
      def +(other) = Vec3.new(x + other.x, y + other.y, z + other.z)
      def -(other) = Vec3.new(x - other.x, y - other.y, z - other.z)
      def *(scalar) = Vec3.new(x * scalar, y * scalar, z * scalar)
      def -@ = Vec3.new(-x, -y, -z)

      def dot(other) = x * other.x + y * other.y + z * other.z

      def cross(other)
        Vec3.new(
          y * other.z - z * other.y,
          z * other.x - x * other.z,
          x * other.y - y * other.x
        )
      end

      def length = ::Math.sqrt(x * x + y * y + z * z)

      def normalize
        l = length
        return self if l == 0.0
        Vec3.new(x / l, y / l, z / l)
      end

      def to_a = [x, y, z]

    end

    Vec3::ORIGIN = Vec3.new(0.0, 0.0, 0.0).freeze
  end
end
