# frozen_string_literal: true

require_relative "../test_helper"

class Vec3Test < Minitest::Test
  Vec3 = Quake::Math::Vec3

  def test_addition
    a = Vec3.new(1.0, 2.0, 3.0)
    b = Vec3.new(4.0, 5.0, 6.0)
    c = a + b
    assert_equal 5.0, c.x
    assert_equal 7.0, c.y
    assert_equal 9.0, c.z
  end

  def test_subtraction
    a = Vec3.new(4.0, 5.0, 6.0)
    b = Vec3.new(1.0, 2.0, 3.0)
    c = a - b
    assert_equal 3.0, c.x
    assert_equal 3.0, c.y
    assert_equal 3.0, c.z
  end

  def test_scalar_multiply
    v = Vec3.new(1.0, 2.0, 3.0) * 2.0
    assert_equal 2.0, v.x
    assert_equal 4.0, v.y
    assert_equal 6.0, v.z
  end

  def test_negation
    v = -Vec3.new(1.0, -2.0, 3.0)
    assert_equal(-1.0, v.x)
    assert_equal 2.0, v.y
    assert_equal(-3.0, v.z)
  end

  def test_dot_product
    a = Vec3.new(1.0, 0.0, 0.0)
    b = Vec3.new(0.0, 1.0, 0.0)
    assert_in_delta 0.0, a.dot(b)

    c = Vec3.new(1.0, 2.0, 3.0)
    d = Vec3.new(4.0, 5.0, 6.0)
    assert_in_delta 32.0, c.dot(d)
  end

  def test_cross_product
    x = Vec3.new(1.0, 0.0, 0.0)
    y = Vec3.new(0.0, 1.0, 0.0)
    z = x.cross(y)
    assert_in_delta 0.0, z.x
    assert_in_delta 0.0, z.y
    assert_in_delta 1.0, z.z
  end

  def test_length
    v = Vec3.new(3.0, 4.0, 0.0)
    assert_in_delta 5.0, v.length
  end

  def test_normalize
    v = Vec3.new(0.0, 3.0, 4.0).normalize
    assert_in_delta 0.0, v.x
    assert_in_delta 0.6, v.y
    assert_in_delta 0.8, v.z
    assert_in_delta 1.0, v.length
  end

  def test_normalize_zero_vector
    v = Vec3::ORIGIN.normalize
    assert_equal Vec3::ORIGIN, v
  end

  def test_to_a
    v = Vec3.new(1.0, 2.0, 3.0)
    assert_equal [1.0, 2.0, 3.0], v.to_a
  end

  def test_origin_is_frozen
    assert Vec3::ORIGIN.frozen?
  end
end
