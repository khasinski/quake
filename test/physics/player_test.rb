# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/physics/player"

class PlayerTest < Minitest::Test
  Vec3 = Quake::Math::Vec3

  module ::SDL
    SCANCODE_W = 26 unless const_defined?(:SCANCODE_W)
    SCANCODE_A = 4 unless const_defined?(:SCANCODE_A)
    SCANCODE_S = 22 unless const_defined?(:SCANCODE_S)
    SCANCODE_D = 7 unless const_defined?(:SCANCODE_D)
    SCANCODE_SPACE = 44 unless const_defined?(:SCANCODE_SPACE)
    SCANCODE_C = 6 unless const_defined?(:SCANCODE_C)
  end

  def test_water_move_without_input_accelerates_downward_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0, {}, nil)

    assert_equal Vec3.new(0.0, 0.0, -42.0), player.velocity
  end

  def test_water_move_forward_uses_quake_client_forward_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0, { SDL::SCANCODE_W => true }, nil)

    assert_equal Vec3.new(140.0, 0.0, 0.0), player.velocity
  end

  def test_water_move_up_uses_quake_client_up_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0, { SDL::SCANCODE_SPACE => true }, nil)

    assert_equal Vec3.new(0.0, 0.0, 140.0), player.velocity
  end

  def test_ground_wish_velocity_uses_quake_forward_command_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    wish_dir, wish_speed = player.send(:compute_wish_velocity, { SDL::SCANCODE_W => true })

    assert_equal Vec3.new(1.0, 0.0, 0.0), wish_dir
    assert_equal 200.0, wish_speed
  end

  def test_ground_wish_velocity_caps_diagonal_client_command_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    wish_dir, wish_speed = player.send(
      :compute_wish_velocity,
      { SDL::SCANCODE_W => true, SDL::SCANCODE_D => true }
    )

    assert_in_delta 0.496138938, wish_dir.x
    assert_in_delta(-0.868243142, wish_dir.y)
    assert_in_delta 0.0, wish_dir.z
    assert_equal 320.0, wish_speed
  end

  def test_noclip_move_uses_quake_forward_command_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:noclip_move, 0.1, { SDL::SCANCODE_W => true })

    assert_equal Vec3.new(20.0, 0.0, 0.0), player.position
    assert_equal Vec3.new(200.0, 0.0, 0.0), player.velocity
  end

  def test_noclip_move_caps_diagonal_client_command_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:noclip_move, 0.1, { SDL::SCANCODE_W => true, SDL::SCANCODE_D => true })

    assert_in_delta 15.876446, player.position.x
    assert_in_delta(-27.78378, player.position.y)
    assert_in_delta 0.0, player.position.z
  end

  def test_noclip_move_clears_velocity_without_input_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 50.0, 25.0)

    player.send(:noclip_move, 0.1, {})

    assert_equal Vec3::ORIGIN, player.position
    assert_equal Vec3::ORIGIN, player.velocity
  end

  def test_air_move_uses_configured_quake_world_gravity
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.gravity = 100.0
    player.velocity = Vec3.new(0.0, 0.0, 50.0)

    player.stub(:categorize_position, nil) do
      player.stub(:walk_move, nil) do
        player.update(0.1, nil, {})
      end
    end

    assert_equal 40.0, player.velocity.z
  end

  def test_air_accelerate_uses_quake_acceleration_with_thirty_unit_cap
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:air_accelerate, Vec3.new(1.0, 0.0, 0.0), 320.0, 0.1)

    assert_equal Vec3.new(30.0, 0.0, 0.0), player.velocity
  end

  def test_friction_doubles_at_ledge_like_quake_edgefriction
    player = Quake::Physics::Player.new(position: Vec3.new(10.0, 20.0, 30.0))
    player.velocity = Vec3.new(200.0, 0.0, 50.0)
    level = Object.new
    no_ground = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(26.0, 20.0, -28.0),
      plane_normal: nil,
      plane_dist: nil
    )
    traced = nil

    trace_edge = lambda do |_level, from, to, _brush_entities|
      traced = [from, to]
      no_ground
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_edge) do
      player.send(:apply_friction, 0.1, level)
    end

    assert_equal [Vec3.new(26.0, 20.0, 6.0), Vec3.new(26.0, 20.0, -28.0)], traced
    assert_equal Vec3.new(40.0, 0.0, 10.0), player.velocity
  end

  def test_categorize_position_requires_floor_normal_above_quake_threshold
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    level = Object.new
    slope = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(0.0, 0.0, -0.5),
      plane_normal: Vec3.new(0.0, 0.0, 0.7),
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, slope) do
      player.stub(:leaf_contents, Quake::Physics::CONTENTS_EMPTY) do
        player.send(:categorize_position, level)
      end
    end

    refute player.on_ground
    assert_equal Vec3::ORIGIN, player.position
  end

  def test_check_velocity_clamps_and_clears_nan_like_quake
    player = Quake::Physics::Player.new(position: Vec3.new(Float::NAN, 5.0, 6.0))
    player.velocity = Vec3.new(2500.0, -2501.0, Float::NAN)

    player.send(:check_velocity)

    assert_equal Vec3.new(0.0, 5.0, 6.0), player.position
    assert_equal Vec3.new(2000.0, -2000.0, 0.0), player.velocity
  end

  def test_wall_slide_zeros_tiny_components_like_quake_clipvelocity
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 0.05, 0.0)
    level = Object.new
    hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3::ORIGIN,
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    clear = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3::ORIGIN,
      plane_normal: nil,
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, clear) do
      player.send(:slide_along_wall, hit, 0.1, level)
    end

    assert_equal Vec3::ORIGIN, player.velocity
    assert_equal Vec3::ORIGIN, player.position
  end

  def test_wall_slide_clips_velocity_again_on_later_bump_like_quake_flymove
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 100.0, 0.0)
    level = Object.new
    first_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 0.0, 0.0),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    second_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 2.5, 0.0),
      plane_normal: Vec3.new(0.0, 1.0, 0.0),
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, second_hit) do
      player.send(:slide_along_wall, first_hit, 0.1, level)
    end

    assert_equal Vec3.new(5.0, 2.5, 0.0), player.position
    assert_equal Vec3::ORIGIN, player.velocity
  end

  def test_walk_move_clears_velocity_when_trapped_in_solid_like_quake
    player = Quake::Physics::Player.new(position: Vec3.new(1.0, 2.0, 3.0))
    player.velocity = Vec3.new(10.0, 20.0, 30.0)
    level = Object.new
    stuck = Quake::Physics::TraceResult.new(
      all_solid: true,
      start_solid: true,
      in_open: false,
      in_water: false,
      fraction: 0.0,
      end_pos: player.position,
      plane_normal: nil,
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, stuck) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal Vec3::ORIGIN, player.velocity
    assert_equal Vec3.new(1.0, 2.0, 3.0), player.position
  end

  def test_walk_move_does_not_step_up_while_airborne_and_dry_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 0.0, 0.0)
    player.on_ground = false
    player.water_level = 0
    level = Object.new
    contact = Vec3.new(5.0, 0.0, 0.0)
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: contact,
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    clear = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: contact,
      plane_normal: nil,
      plane_dist: nil
    )
    traces = []

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      traces.length == 1 ? wall_hit : clear
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal 1, traces.length
    assert_equal contact, player.position
    assert_equal Vec3::ORIGIN, player.velocity
  end

  def test_walk_move_step_down_includes_original_vertical_velocity_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 0.0, -50.0)
    player.on_ground = true
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 0.0, -2.5),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 0.0, -2.5),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 0.0, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_forward = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(10.0, 0.0, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(10.0, 0.0, -5.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, clear_forward, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal Vec3.new(10.0, 0.0, -7.5), traces.fetch(4).last
  end

  def test_walk_move_step_attempt_starts_from_original_origin_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 20.0, 0.0)
    player.on_ground = true
    level = Object.new
    contact = Vec3.new(5.0, 1.0, 0.0)
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: contact,
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, 0.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(0.0, 0.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_forward = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(10.0, 2.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(10.0, 2.0, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, clear_forward, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal [Vec3::ORIGIN, Vec3.new(0.0, 0.0, 18.0)], traces.fetch(2)
    assert_equal [Vec3.new(0.0, 0.0, 18.0), Vec3.new(10.0, 2.0, 18.0)], traces.fetch(3)
  end

  def test_walk_move_tries_quake_unstick_offsets_when_step_makes_no_progress
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 20.0, 0.0)
    player.on_ground = true
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 1.0, 0.0),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, 0.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(0.0, 0.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    stuck_forward = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.0,
      end_pos: Vec3.new(0.0, 0.0, 18.0),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    push_right = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(2.0, 0.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    retry_clear = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(12.0, 2.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(12.0, 2.0, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, stuck_forward, push_right, retry_clear, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal [Vec3.new(0.0, 0.0, 18.0), Vec3.new(2.0, 0.0, 18.0)], traces.fetch(4)
    assert_equal [Vec3.new(2.0, 0.0, 18.0), Vec3.new(12.0, 2.0, 18.0)], traces.fetch(5)
    assert_equal Vec3.new(12.0, 2.0, 0.0), player.position
    assert_equal Vec3.new(100.0, 20.0, 0.0), player.velocity
  end

  def test_walk_move_restores_no_step_slide_when_step_down_is_not_walkable_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 20.0, 0.0)
    player.on_ground = true
    level = Object.new
    contact = Vec3.new(5.0, 1.0, 0.0)
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: contact,
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, 0.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 1.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_forward = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(10.0, 2.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    steep_down = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(10.0, 2.0, 9.0),
      plane_normal: Vec3.new(0.0, 0.0, 0.5),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, clear_forward, steep_down]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal Vec3.new(5.0, 2.0, 0.0), traces.fetch(1).last
    assert_equal Vec3.new(5.0, 2.0, 0.0), player.position
    assert_equal Vec3.new(0.0, 20.0, 0.0), player.velocity
  end

  def test_walk_move_step_down_requires_floor_normal_above_quake_threshold
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 20.0, 0.0)
    player.on_ground = true
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 1.0, 0.0),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, 0.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 1.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_forward = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(10.0, 2.0, 18.0),
      plane_normal: nil,
      plane_dist: nil
    )
    threshold_down = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(10.0, 2.0, 9.0),
      plane_normal: Vec3.new(0.0, 0.0, 0.7),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, clear_forward, threshold_down]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal Vec3.new(5.0, 2.0, 0.0), player.position
    assert_equal Vec3.new(0.0, 20.0, 0.0), player.velocity
  end

  def test_walk_move_successful_step_uses_quake_forward_move_velocity
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 20.0, -50.0)
    player.on_ground = true
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 1.0, -2.5),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, -2.5),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 1.0, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_forward = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(10.0, 2.0, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(10.0, 2.0, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, clear_forward, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal Vec3.new(100.0, 20.0, 0.0), player.velocity
  end

  def test_walk_move_successful_step_clips_forward_move_velocity_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 20.0, -50.0)
    player.on_ground = true
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 1.0, -2.5),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, -2.5),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 1.0, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    step_wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(7.5, 1.5, 15.5),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(7.5, 1.5, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, step_wall_hit, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal Vec3.new(0.0, 20.0, 0.0), player.velocity
  end

  def test_walk_move_applies_quake_wall_friction_after_step_wall_hit
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN, yaw: 180.0)
    player.velocity = Vec3.new(100.0, 20.0, -50.0)
    player.on_ground = true
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(5.0, 1.0, -2.5),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    no_step_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 2.0, -2.5),
      plane_normal: nil,
      plane_dist: nil
    )
    clear_up = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(5.0, 1.0, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    step_wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(7.5, 1.5, 15.5),
      plane_normal: Vec3.new(1.0, 0.0, 0.0),
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(7.5, 1.5, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, step_wall_hit, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_in_delta 0.0, player.velocity.x
    assert_in_delta 10.0, player.velocity.y
    assert_in_delta 0.0, player.velocity.z
  end
end
