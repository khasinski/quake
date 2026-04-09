# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_particles"

# Mock palette for particle tests (no GL required)
class MockPalette
  def rgb(idx)
    [idx, idx, idx]
  end
end

class GLParticlesTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  # We can't test GL rendering, but we can test particle lifecycle
  # by accessing internals. The particle system itself is pure data
  # until render() is called.

  def setup
    # GLParticles without GL - we just test data operations
    @palette = MockPalette.new
  end

  def test_particle_struct
    p = Quake::Renderer::GLParticles::Particle.new(
      1.0, 2.0, 3.0, 10.0, 0.0, 0.0,
      1.0, 1.0, 1.0, 1.0,
      2.0, 0.0, nil, 0.0
    )
    assert_equal 1.0, p.x
    assert_equal 2.0, p.y
    assert_equal 3.0, p.z
    assert_equal 2.0, p.life
  end

  def test_ramp_tables_defined
    assert_equal 8, Quake::Renderer::GLParticles::RAMP1.size
    assert_equal 8, Quake::Renderer::GLParticles::RAMP2.size
    assert_equal 8, Quake::Renderer::GLParticles::RAMP3.size
  end

  def test_max_particles_constant
    assert_equal 2048, Quake::Renderer::GLParticles::MAX_PARTICLES
  end

  def test_gravity_constant
    assert_equal 800.0, Quake::Renderer::GLParticles::GRAVITY
  end
end
