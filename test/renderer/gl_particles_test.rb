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
    assert_equal [0x6f, 0x6d, 0x6b, 0x69, 0x67, 0x65, 0x63, 0x61],
                 Quake::Renderer::GLParticles::RAMP1
    assert_equal [0x6f, 0x6e, 0x6d, 0x6c, 0x6b, 0x6a, 0x68, 0x66],
                 Quake::Renderer::GLParticles::RAMP2
    assert_equal [0x6d, 0x6b, 0x06, 0x05, 0x04, 0x03, 0x00, 0x00],
                 Quake::Renderer::GLParticles::RAMP3
  end

  def test_max_particles_constant
    assert_equal 2048, Quake::Renderer::GLParticles::MAX_PARTICLES
  end

  def test_gravity_constant
    assert_equal 800.0, Quake::Renderer::GLParticles::GRAVITY
  end

  def test_particle_dot_texture_matches_glquake_alpha_mask
    particles = Quake::Renderer::GLParticles.new(@palette)
    rgba = particles.send(:particle_texture_rgba).unpack("C*")
    alpha = rgba.each_slice(4).map(&:last)

    assert_equal 64, alpha.size
    assert_equal [
      0, 255, 255, 0, 0, 0, 0, 0,
      255, 255, 255, 255, 0, 0, 0, 0,
      255, 255, 255, 255, 0, 0, 0, 0,
      0, 255, 255, 0, 0, 0, 0, 0
    ], alpha.first(32)
    assert_equal [255, 255, 255], rgba.first(3)
  end

  def test_render_draws_glquake_textured_triangle_scaled_by_view_distance
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      100.0, 2.0, 3.0, 0.0, 0.0, 0.0,
      0.25, 0.5, 0.75, 1.0,
      1.0, 0.0, nil, 0.0
    )
    particles.instance_variable_get(:@particles) << particle
    camera = ParticleCamera.new(
      Vec3::ORIGIN,
      Vec3.new(1.0, 0.0, 0.0),
      Vec3.new(0.0, -1.0, 0.0),
      Vec3.new(0.0, 0.0, 1.0)
    )
    vertices = []
    texcoords = []
    calls = []

    stub_gl_methods(
      GenTextures: ->(_count, buf) { buf.replace([77].pack("V")) },
      BindTexture: ->(_target, texture) { calls << [:bind, texture] },
      TexImage2D: ->(*_args) {},
      TexParameteri: ->(*_args) {},
      Enable: ->(cap) { calls << [:enable, cap] },
      TexEnvi: ->(_target, _name, param) { calls << [:texenv, param] },
      BlendFunc: ->(*_args) {},
      DepthMask: ->(flag) { calls << [:depth_mask, flag] },
      Begin: ->(mode) { calls << [:begin, mode] },
      Color3f: ->(r, g, b) { calls << [:color, r, g, b] },
      TexCoord2f: ->(s, t) { texcoords << [s, t] },
      Vertex3f: ->(x, y, z) { vertices << [x, y, z] },
      End: -> { calls << :end },
      Disable: ->(cap) { calls << [:disable, cap] }
    ) do
      particles.render(camera: camera)
    end

    assert_includes calls, [:bind, 77]
    assert_includes calls, [:texenv, GL::MODULATE]
    assert_includes calls, [:begin, GL::TRIANGLES]
    assert_includes calls, [:color, 0.25, 0.5, 0.75]
    assert_equal [[0.0, 0.0], [1.0, 0.0], [0.0, 1.0]], texcoords
    expected_vertices = [
      [100.0, 2.0, 3.0],
      [100.0, 2.0, 5.1],
      [100.0, -0.1, 3.0]
    ]
    expected_vertices.zip(vertices).each do |expected, actual|
      expected.zip(actual).each { |expected_coord, actual_coord| assert_in_delta expected_coord, actual_coord }
    end
    assert_includes calls, [:texenv, GL::REPLACE]
    assert_includes calls, [:disable, GL::ALPHA_TEST]
    assert_operator calls.index([:depth_mask, GL::FALSE]), :<, calls.index([:begin, GL::TRIANGLES])
    assert_operator calls.index([:depth_mask, GL::TRUE]), :>, calls.index(:end)
  end

  def test_fire_particles_use_quake_ramp3_and_time1_rate
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, :fire, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.2)

    assert_in_delta 1.0, particle.ramp
    expected = Quake::Renderer::GLParticles::RAMP3[1] / 255.0
    assert_in_delta expected, particle.r
    assert_in_delta expected, particle.g
    assert_in_delta expected, particle.b
  end

  def test_fire_particles_expire_at_quake_ramp3_limit
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 5.9, :fire, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.02)

    assert_equal 0, particles.particle_count
  end

  def test_explosion_particles_use_quake_ramp1_and_time2_rate
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, :explosion, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.1)

    assert_in_delta 1.0, particle.ramp
    expected = Quake::Renderer::GLParticles::RAMP1[1] / 255.0
    assert_in_delta expected, particle.r
    assert_in_delta expected, particle.g
    assert_in_delta expected, particle.b
  end

  def test_explosion_particles_expand_velocity_like_quake
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 10.0, -5.0, 20.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, :explosion, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.25)

    assert_in_delta 20.0, particle.vx
    assert_in_delta(-10.0, particle.vy)
    assert_in_delta 30.0, particle.vz
  end

  def test_fire_particles_float_up_like_quake
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 0.0, 0.0, 20.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, :fire, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.25)

    assert_in_delta 30.0, particle.vz
  end

  def test_generic_gravity_particles_use_quake_slowgrav_rate
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, nil, 1.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.25)

    assert_in_delta(-10.0, particle.vz)
  end

  def test_particles_remain_opaque_until_quake_die_time
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 0.0, 0.0, 0.0,
      0.0, 0.0, 0.0, 1.0,
      0.2, 0.0, nil, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.1)

    assert_equal 1.0, particle.a
    assert_equal 1, particles.particle_count
  end

  def test_rocket_trail_emits_quake_fire_particles_every_three_units
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.rocket_trail(Vec3::ORIGIN, Vec3.new(10.0, 0.0, 0.0), type: 0)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 4, emitted.size
    assert emitted.all? { |particle| particle.ramp_type == :fire }
    assert emitted.all? { |particle| (0.0..3.0).cover?(particle.ramp) }
    allowed_colors = Quake::Renderer::GLParticles::RAMP3.first(4).map { |color| color / 255.0 }
    assert emitted.all? { |particle| allowed_colors.include?(particle.r) }
    assert emitted.all? { |particle| particle.life == 2.0 }
    assert emitted.all? { |particle| particle.vx.zero? && particle.vy.zero? && particle.vz.zero? }
    assert emitted.all? { |particle| (-3.0...6.0).cover?(particle.x) }
    assert emitted.all? { |particle| (-3.0...3.0).cover?(particle.y) }
    assert emitted.all? { |particle| (-3.0...3.0).cover?(particle.z) }
  end

  def test_rocket_trail_high_detail_type_steps_every_unit_like_quake
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.rocket_trail(Vec3::ORIGIN, Vec3.new(3.0, 0.0, 0.0), type: 128)

    assert_equal 3, particles.particle_count
  end

  def test_entity_particles_match_quake_brightfield_normals
    particles = Quake::Renderer::GLParticles.new(@palette)
    pos = Vec3.new(10.0, 20.0, 30.0)

    particles.stub(:rand, 0.0) do
      particles.entity_particles(pos, time: 0.0)
    end

    emitted = particles.instance_variable_get(:@particles)
    first = emitted.first
    normal = Quake::Renderer::GLAliasModel::ANORMS.first
    assert_equal Quake::Renderer::GLAliasModel::ANORMS.size, emitted.size
    assert_in_delta pos.x + normal[0] * 64.0 + 16.0, first.x
    assert_in_delta pos.y + normal[1] * 64.0, first.y
    assert_in_delta pos.z + normal[2] * 64.0, first.z
    assert_equal 0.01, first.life
    assert_equal :explosion, first.ramp_type
    assert_in_delta 0x6f / 255.0, first.r
  end

  def test_entity_particles_reuse_quake_random_avelocities
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.stub(:rand, 0.5) { particles.entity_particles(Vec3::ORIGIN, time: 1.0) }
    velocities = particles.instance_variable_get(:@entity_particle_avelocities)
    particles.stub(:rand, 0.0) { particles.entity_particles(Vec3::ORIGIN, time: 2.0) }

    assert_same velocities, particles.instance_variable_get(:@entity_particle_avelocities)
    assert_equal [1.28, 1.28, 1.28], velocities.first
  end

  def test_blood_rocket_trail_matches_quake_blood_colors_and_gravity
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.rocket_trail(Vec3::ORIGIN, Vec3.new(10.0, 0.0, 0.0), type: 2)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 4, emitted.size
    assert emitted.all? { |particle| (67.0 / 255.0..70.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| particle.ramp_type.nil? }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
    assert emitted.all? { |particle| particle.life == 2.0 }
    assert emitted.all? { |particle| particle.vx.zero? && particle.vy.zero? && particle.vz.zero? }
  end

  def test_blood_rocket_trail_uses_vanilla_quake_slowgrav_fallthrough
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.stub(:rand, 0.0) do
      particles.rocket_trail(Vec3::ORIGIN, Vec3.new(1.0, 0.0, 0.0), type: 2)
    end
    particle = particles.instance_variable_get(:@particles).first

    particles.update(0.25)

    assert_in_delta(-10.0, particle.vz)
  end

  def test_tracer_rocket_trail_alternates_quake_side_velocity_and_color
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.rocket_trail(Vec3::ORIGIN, Vec3.new(6.0, 0.0, 0.0), type: 3)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 2, emitted.size
    assert_equal [52.0 / 255.0, 52.0 / 255.0], emitted.map(&:r)
    assert emitted.all? { |particle| particle.life == 0.5 }
    assert_in_delta 0.0, emitted[0].vx
    assert_in_delta(-30.0, emitted[0].vy)
    assert_in_delta 0.0, emitted[1].vx
    assert_in_delta 30.0, emitted[1].vy
  end

  def test_explosion_emits_quake_particle_count_and_types
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.explosion(Vec3::ORIGIN)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 1024, emitted.size
    assert_equal 512, emitted.count { |particle| particle.ramp_type == :explosion }
    assert_equal 512, emitted.count { |particle| particle.ramp_type == :explosion2 }
  end

  def test_explosion_uses_quake_random_cube_velocity_and_initial_ramp
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.stub(:rand, 0.99) { particles.explosion(Vec3::ORIGIN) }
    particle = particles.instance_variable_get(:@particles).first

    assert_equal 3.0, particle.ramp
    assert_equal :explosion2, particle.ramp_type
    assert_equal [15, 15, 15], [particle.x, particle.y, particle.z]
    assert_equal [250, 250, 250], [particle.vx, particle.vy, particle.vz]
  end

  def test_run_particle_effect_count_1024_uses_quake_explosion_path
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.run_particle_effect(Vec3::ORIGIN, color: 20, count: 1024)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 1024, emitted.size
    assert_equal 512, emitted.count { |particle| particle.ramp_type == :explosion }
    assert_equal 512, emitted.count { |particle| particle.ramp_type == :explosion2 }
    assert emitted.all? { |particle| particle.life == 5.0 }
    assert emitted.all? { |particle| particle.gravity_scale == 0.0 }
  end

  def test_gunshot_default_count_matches_quake_temp_entity
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.gunshot(Vec3::ORIGIN)

    assert_equal 20, particles.particle_count
  end

  def test_blood_uses_quake_run_particle_effect_blood_palette
    particles = Quake::Renderer::GLParticles.new(@palette)
    pos = Vec3.new(10.0, 20.0, 30.0)

    particles.blood(pos, count: 12)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 12, emitted.size
    assert emitted.all? { |particle| (72.0 / 255.0..79.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| (0.0..0.4).cover?(particle.life) }
    assert emitted.all? { |particle| (2.0...18.0).cover?(particle.x) }
    assert emitted.all? { |particle| (12.0...28.0).cover?(particle.y) }
    assert emitted.all? { |particle| (22.0...38.0).cover?(particle.z) }
    assert emitted.all? { |particle| particle.vx.zero? }
    assert emitted.all? { |particle| particle.vy.zero? }
    assert emitted.all? { |particle| particle.vz.zero? }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
  end

  def test_lightning_blood_matches_quake_temp_entity_particle_effect
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.lightning_blood(Vec3::ORIGIN)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 50, emitted.size
    assert emitted.all? { |particle| (224.0 / 255.0..231.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| (0.0..0.4).cover?(particle.life) }
    assert emitted.all? { |particle| particle.vx.zero? }
    assert emitted.all? { |particle| particle.vy.zero? }
    assert emitted.all? { |particle| particle.vz.zero? }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
  end

  def test_run_particle_effect_matches_quake_color_life_offset_and_velocity
    particles = Quake::Renderer::GLParticles.new(@palette)
    dir = Vec3.new(1.0, -2.0, 3.0)
    pos = Vec3.new(10.0, 20.0, 30.0)

    particles.run_particle_effect(pos, dir: dir, color: 20, count: 30)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 30, emitted.size
    assert emitted.all? { |particle| (16.0 / 255.0..23.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| (0.0..0.4).cover?(particle.life) }
    assert emitted.all? { |particle| (2.0...18.0).cover?(particle.x) }
    assert emitted.all? { |particle| (12.0...28.0).cover?(particle.y) }
    assert emitted.all? { |particle| (22.0...38.0).cover?(particle.z) }
    assert emitted.all? { |particle| particle.vx == 15.0 }
    assert emitted.all? { |particle| particle.vy == -30.0 }
    assert emitted.all? { |particle| particle.vz == 45.0 }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
  end

  def test_run_particle_effect_aligns_color_to_quake_palette_group
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.run_particle_effect(Vec3::ORIGIN, color: 226, count: 20)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 20, emitted.size
    assert emitted.all? { |particle| (224.0 / 255.0..231.0 / 255.0).cover?(particle.r) }
  end

  def test_gunshot_uses_quake_run_particle_effect
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.gunshot(Vec3::ORIGIN, count: 10)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 10, emitted.size
    assert emitted.all? { |particle| (0.0 / 255.0..7.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| (0.0..0.4).cover?(particle.life) }
    assert emitted.all? { |particle| particle.vx.zero? }
    assert emitted.all? { |particle| particle.vy.zero? }
    assert emitted.all? { |particle| particle.vz.zero? }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
  end

  def test_teleport_splash_matches_quake_particle_grid
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.teleport_splash(Vec3::ORIGIN)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 896, emitted.size
    assert emitted.all? { |particle| (7.0 / 255.0..14.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| (0.2..0.34).cover?(particle.life) }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
    assert emitted.any? { |particle| particle.z < -20.0 }
    assert emitted.any? { |particle| particle.z > 28.0 }
  end

  def test_lava_splash_matches_quake_particle_grid
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.lava_splash(Vec3::ORIGIN)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 1024, emitted.size
    assert emitted.all? { |particle| (224.0 / 255.0..231.0 / 255.0).cover?(particle.r) }
    assert emitted.all? { |particle| (2.0..2.62).cover?(particle.life) }
    assert emitted.all? { |particle| particle.gravity_scale == 1.0 }
    assert emitted.all? { |particle| particle.vz.positive? }
  end

  def test_color_mapped_explosion_matches_quake_particle_count_and_colors
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.color_mapped_explosion(Vec3::ORIGIN, color_start: 10, color_length: 3)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 512, emitted.size
    assert_equal [:blob], emitted.map(&:ramp_type).uniq
    assert_equal [10, 11, 12, 10].map { |color| color / 255.0 },
                 emitted.first(4).map(&:r)
    assert emitted.all? { |particle| particle.life == 0.3 }
  end

  def test_color_mapped_explosion_uses_quake_integer_offsets_and_velocity
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.stub(:rand, 0.99) do
      particles.color_mapped_explosion(Vec3::ORIGIN, color_start: 10, color_length: 3)
    end
    particle = particles.instance_variable_get(:@particles).first

    assert_equal [15, 15, 15], [particle.x, particle.y, particle.z]
    assert_equal [250, 250, 250], [particle.vx, particle.vy, particle.vz]
  end

  def test_blob_particles_expand_velocity_like_quake
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 10.0, -5.0, 20.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, :blob, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.25)

    assert_in_delta 20.0, particle.vx
    assert_in_delta(-10.0, particle.vy)
    assert_in_delta 30.0, particle.vz
  end

  def test_blob_explosion_matches_quake_particle_count_types_and_colors
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.blob_explosion(Vec3::ORIGIN)
    emitted = particles.instance_variable_get(:@particles)

    assert_equal 1024, emitted.size
    assert_equal 512, emitted.count { |particle| particle.ramp_type == :blob }
    assert_equal 512, emitted.count { |particle| particle.ramp_type == :blob2 }
    assert emitted.select { |particle| particle.ramp_type == :blob }.all? { |particle| (66.0 / 255.0..71.0 / 255.0).cover?(particle.r) }
    assert emitted.select { |particle| particle.ramp_type == :blob2 }.all? { |particle| (150.0 / 255.0..155.0 / 255.0).cover?(particle.r) }
  end

  def test_blob_explosion_uses_quake_two_bucket_lifetime
    low = Quake::Renderer::GLParticles.new(@palette)
    high = Quake::Renderer::GLParticles.new(@palette)

    low.stub(:rand, 0.0) { low.blob_explosion(Vec3::ORIGIN) }
    high.stub(:rand, 0.99) { high.blob_explosion(Vec3::ORIGIN) }

    assert_equal [1.0], low.instance_variable_get(:@particles).map(&:life).uniq
    assert_equal [1.4], high.instance_variable_get(:@particles).map(&:life).uniq
  end

  def test_blob_explosion_uses_quake_integer_offsets_and_velocity
    particles = Quake::Renderer::GLParticles.new(@palette)

    particles.stub(:rand, 0.99) { particles.blob_explosion(Vec3::ORIGIN) }
    particle = particles.instance_variable_get(:@particles).first

    assert_equal [15, 15, 15], [particle.x, particle.y, particle.z]
    assert_equal [250, 250, 250], [particle.vx, particle.vy, particle.vz]
  end

  def test_blob2_particles_dampen_horizontal_velocity_like_quake
    particles = Quake::Renderer::GLParticles.new(@palette)
    particle = Quake::Renderer::GLParticles::Particle.new(
      0.0, 0.0, 0.0, 10.0, -5.0, 20.0,
      0.0, 0.0, 0.0, 1.0,
      1.0, 0.0, :blob2, 0.0
    )
    particles.instance_variable_get(:@particles) << particle

    particles.update(0.25)

    assert_in_delta 0.0, particle.vx
    assert_in_delta 0.0, particle.vy
    assert_in_delta 10.0, particle.vz
  end

  ParticleCamera = Struct.new(:position, :forward, :right, :up)

  def stub_gl_methods(methods)
    gl_singleton = GL.singleton_class
    originals = {}
    methods.each do |name, replacement|
      originals[name] = GL.method(name) if GL.respond_to?(name)
      gl_singleton.define_method(name, &replacement)
    end
    yield
  ensure
    methods.each_key do |name|
      if originals[name]
        original = originals[name]
        gl_singleton.define_method(name) { |*args| original.call(*args) }
      else
        gl_singleton.remove_method(name)
      end
    end
  end
end
