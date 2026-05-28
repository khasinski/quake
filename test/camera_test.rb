# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/quake/camera"

class CameraTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_view_vectors_match_quake_angle_vectors_without_roll
    camera = Quake::Camera.new(yaw: 90.0, pitch: 30.0)

    assert_vec3_in_delta Vec3.new(0.0, 0.8660254, -0.5), camera.forward
    assert_vec3_in_delta Vec3.new(1.0, 0.0, 0.0), camera.right
    assert_vec3_in_delta Vec3.new(0.0, 0.5, 0.8660254), camera.up
  end

  def test_view_vectors_match_quake_angle_vectors_with_roll
    camera = Quake::Camera.new(yaw: 30.0, pitch: 20.0)
    camera.roll = 10.0

    assert_vec3_in_delta Vec3.new(0.813798, 0.469846, -0.34202), camera.forward
    assert_vec3_in_delta Vec3.new(0.44097, -0.882564, -0.163176), camera.right
    assert_vec3_in_delta Vec3.new(0.378522, 0.018028, 0.925417), camera.up
  end

  private

  def assert_vec3_in_delta(expected, actual, delta = 0.00001)
    assert_in_delta expected.x, actual.x, delta
    assert_in_delta expected.y, actual.y, delta
    assert_in_delta expected.z, actual.z, delta
  end
end
