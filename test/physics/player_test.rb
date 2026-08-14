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
    SCANCODE_LSHIFT = 225 unless const_defined?(:SCANCODE_LSHIFT)
    SCANCODE_RSHIFT = 229 unless const_defined?(:SCANCODE_RSHIFT)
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

  def test_water_move_down_uses_quake_client_up_speed
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0, { SDL::SCANCODE_C => true }, nil)

    assert_equal Vec3.new(0.0, 0.0, -140.0), player.velocity
  end

  def test_water_move_ignores_jump_key_like_quake_default_binds
    # Default Quake binds map space to +jump, not +moveup: cmd.upmove
    # stays 0 in SV_WaterMove and the no-input drift (-60) applies.
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0, { SDL::SCANCODE_SPACE => true }, nil)

    assert_equal Vec3.new(0.0, 0.0, -42.0), player.velocity
  end

  def test_holding_jump_while_swimming_sets_quakec_swim_velocity
    # QuakeC PlayerJump: waterlevel >= 2 forces velocity_z = 100 in water
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.water_level = 2
    player.water_type = Quake::Physics::CONTENTS_WATER
    player.velocity = Vec3.new(0.0, 0.0, -30.0)

    player.stub(:categorize_position, nil) do
      player.stub(:walk_move, nil) do
        player.update(0.1, nil, { SDL::SCANCODE_SPACE => true })
      end
    end

    assert_in_delta 100.0, player.velocity.z
  end

  def test_holding_jump_while_swimming_in_slime_and_lava_uses_quakec_speeds
    # QuakeC PlayerJump: 80 in slime, 50 in lava (else branch)
    { Quake::Physics::CONTENTS_SLIME => 80.0,
      Quake::Physics::CONTENTS_LAVA => 50.0 }.each do |contents, expected|
      player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
      player.water_level = 2
      player.water_type = contents

      player.stub(:categorize_position, nil) do
        player.stub(:walk_move, nil) do
          player.update(0.1, nil, { SDL::SCANCODE_SPACE => true })
        end
      end

      assert_in_delta expected, player.velocity.z
    end
  end

  def test_check_stuck_restores_last_good_origin_like_quake
    # SV_CheckStuck: a startsolid origin falls back to v.oldorigin
    player = Quake::Physics::Player.new(position: Vec3.new(10.0, 0.0, 0.0))
    level = Object.new
    good = Vec3.new(10.0, 0.0, 0.0)

    solid_at = lambda do |_level, p1, _p2, _ents, **_kw|
      stuck = p1 != good
      Quake::Physics::TraceResult.new(
        all_solid: stuck, start_solid: stuck, in_open: !stuck,
        in_water: false, fraction: 1.0, end_pos: p1,
        plane_normal: nil, plane_dist: nil
      )
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, solid_at) do
      # First pass at a good spot records oldorigin
      player.send(:check_stuck, level)
      # Now the player is moved into solid; check_stuck restores it
      player.position = Vec3.new(50.0, 0.0, 0.0)
      player.send(:check_stuck, level)
    end

    assert_equal good, player.position
  end

  def test_check_stuck_nudges_within_quake_search_box
    # SV_CheckStuck: scan i,j in -1..1 and z in 0..17 for a free spot
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.instance_variable_set(:@old_origin, nil)
    level = Object.new
    free = Vec3.new(-1.0, -1.0, 1.0)

    solid_except = lambda do |_level, p1, _p2, _ents, **_kw|
      stuck = p1 != free
      Quake::Physics::TraceResult.new(
        all_solid: stuck, start_solid: stuck, in_open: !stuck,
        in_water: false, fraction: 1.0, end_pos: p1,
        plane_normal: nil, plane_dist: nil
      )
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, solid_except) do
      player.send(:check_stuck, level)
    end

    assert_equal free, player.position
  end

  def test_mouse_pitch_clamps_to_quake_mlook_range
    # IN_MouseMove (in_win.c): pitch clamps to 80 down / -70 up
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.send(:rotate, 0, 0) # consume ignored mouse deltas
    player.send(:rotate, 0, 0)

    40.times { player.send(:rotate, 0, 50) }
    assert_in_delta 80.0, player.pitch

    40.times { player.send(:rotate, 0, -50) }
    assert_in_delta(-70.0, player.pitch)
  end

  def test_speed_key_doubles_forward_command_up_to_quake_maxspeed
    # CL_BaseMove: +speed scales cl_forwardspeed by cl_movespeedkey (2.0),
    # and SV_AirMove clamps the wish speed to sv_maxspeed (320)
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    _dir, wish_speed = player.send(
      :compute_wish_velocity,
      { SDL::SCANCODE_W => true, SDL::SCANCODE_LSHIFT => true }
    )

    assert_in_delta 320.0, wish_speed
  end

  def test_speed_key_doubles_swim_command_speeds
    # CL_BaseMove: +speed also scales sidemove/upmove while swimming
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)

    player.send(:water_move, 0.1, Vec3::ORIGIN, 0.0,
                { SDL::SCANCODE_W => true, SDL::SCANCODE_RSHIFT => true }, nil)

    # wish 400 caps at sv_maxspeed 320; * 0.7 water factor = 224 wishspeed,
    # accel = min(10 * 224 * 0.1, 224) = 224 toward +x
    assert_in_delta 224.0, player.velocity.x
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

    traced_hull = nil

    trace_edge = lambda do |_level, from, to, _brush_entities, opts = {}|
      traced = [from, to]
      traced_hull = opts[:hull_num]
      no_ground
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_edge) do
      player.send(:apply_friction, 0.1, level)
    end

    assert_equal [Vec3.new(26.0, 20.0, 6.0), Vec3.new(26.0, 20.0, -28.0)], traced
    # SV_UserFriction uses SV_TraceLine: a point trace through hull 0
    assert_equal 0, traced_hull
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

  def test_fly_move_zeros_tiny_components_like_quake_clipvelocity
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

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, hit) do
      player.send(:fly_move, 0.1, level)
    end

    assert_equal Vec3::ORIGIN, player.velocity
    assert_equal Vec3::ORIGIN, player.position
  end

  def test_fly_move_clips_velocity_again_on_later_bump_like_quake_flymove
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
    traces = []
    results = [first_hit, second_hit]

    trace_move = lambda do |_level, _from, _to, _brush_entities, _opts = {}|
      traces << true
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:fly_move, 0.1, level)
    end

    assert_equal Vec3.new(5.0, 2.5, 0.0), player.position
    assert_equal Vec3::ORIGIN, player.velocity
  end

  def test_fly_move_slides_along_crease_between_two_walls_like_quake
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 0.0, -50.0)
    level = Object.new
    sq = ::Math.sqrt(0.5)
    # Wedge corner: two walls whose single-plane clips each violate the
    # other plane, forcing the crease (cross product) case.
    first_wall = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.0,
      end_pos: Vec3::ORIGIN,
      plane_normal: Vec3.new(-sq, sq, 0.0),
      plane_dist: nil
    )
    second_wall = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.0,
      end_pos: Vec3::ORIGIN,
      plane_normal: Vec3.new(-sq, -sq, 0.0),
      plane_dist: nil
    )
    clear = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(0.0, 0.0, -5.0),
      plane_normal: nil,
      plane_dist: nil
    )
    traces = []
    results = [first_wall, second_wall, clear]

    trace_move = lambda do |_level, _from, _to, _brush_entities, _opts = {}|
      traces << true
      results.fetch(traces.length - 1)
    end

    clip = nil
    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      clip = player.send(:fly_move, 0.1, level)
    end

    # crease dir = cross(n0, n1) = (0, 0, 1): velocity slides down the crease
    assert_in_delta 0.0, player.velocity.x
    assert_in_delta 0.0, player.velocity.y
    assert_in_delta(-50.0, player.velocity.z)
    assert_equal Quake::Physics::Player::CLIP_WALL,
                 clip & Quake::Physics::Player::CLIP_WALL
  end

  def test_fly_move_stops_dead_when_clipped_against_original_velocity
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(100.0, 0.0, 0.0)
    level = Object.new
    sq = ::Math.sqrt(0.5)
    first_wall = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.0,
      end_pos: Vec3::ORIGIN,
      plane_normal: Vec3.new(-sq, sq, 0.0),
      plane_dist: nil
    )
    second_wall = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.0,
      end_pos: Vec3::ORIGIN,
      plane_normal: Vec3.new(-sq, -sq, 0.0),
      plane_dist: nil
    )
    traces = []
    results = [first_wall, second_wall]

    trace_move = lambda do |_level, _from, _to, _brush_entities, _opts = {}|
      traces << true
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:fly_move, 0.1, level)
    end

    # Horizontal velocity has no component along the vertical crease:
    # dot(velocity, primal_velocity) <= 0 stops the player dead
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
    stuck_forward_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(0.0, 0.0, 18.0),
      plane_normal: nil,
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
    results = [wall_hit, no_step_slide, clear_up, stuck_forward, stuck_forward_slide,
               push_right, retry_clear, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities, _opts = {}|
      traces << [from, to]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_move) do
      player.send(:walk_move, 0.1, level)
    end

    assert_equal [Vec3.new(0.0, 0.0, 18.0), Vec3.new(2.0, 0.0, 18.0)], traces.fetch(5)
    assert_equal [Vec3.new(2.0, 0.0, 18.0), Vec3.new(12.0, 2.0, 18.0)], traces.fetch(6)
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
    step_wall_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(7.5, 2.5, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(7.5, 2.5, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, step_wall_hit, step_wall_slide, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities, _opts = {}|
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
    step_wall_slide = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(7.5, 2.5, 15.5),
      plane_normal: nil,
      plane_dist: nil
    )
    down_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(7.5, 2.5, 0.0),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )
    traces = []
    results = [wall_hit, no_step_slide, clear_up, step_wall_hit, step_wall_slide, down_hit]

    trace_move = lambda do |_level, from, to, _brush_entities, _opts = {}|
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

  def test_jump_adds_270_to_vertical_velocity_like_quakec_playerjump
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(0.0, 0.0, 50.0)
    player.on_ground = true

    player.stub(:categorize_position, nil) do
      player.stub(:walk_move, nil) do
        player.update(0.1, nil, { SDL::SCANCODE_SPACE => true })
      end
    end

    # QuakeC PlayerJump: self.velocity_z = self.velocity_z + 270
    assert_equal 320.0, player.velocity.z
    refute player.on_ground
  end

  def test_categorize_position_has_no_upward_velocity_ground_gate
    # NQ has no QuakeWorld-style "vz > 180 means airborne" rule
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.velocity = Vec3.new(0.0, 0.0, 200.0)
    level = Object.new
    floor_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(0.0, 0.0, -0.5),
      plane_normal: Vec3.new(0.0, 0.0, 1.0),
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, floor_hit) do
      player.stub(:leaf_contents, Quake::Physics::CONTENTS_EMPTY) do
        player.send(:categorize_position, level)
      end
    end

    assert player.on_ground
  end

  def test_check_water_jump_sets_flag_movedir_and_225_up_velocity
    player = Quake::Physics::Player.new(position: Vec3.new(10.0, 20.0, 30.0))
    player.water_level = 2
    player.velocity = Vec3.new(60.0, 0.0, -10.0)
    level = Object.new
    waist_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(22.0, 20.0, 38.0),
      plane_normal: Vec3.new(-1.0, 0.0, 0.0),
      plane_dist: nil
    )
    eye_clear = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 1.0,
      end_pos: Vec3.new(34.0, 20.0, 62.0),
      plane_normal: nil,
      plane_dist: nil
    )
    traces = []
    results = [waist_hit, eye_clear]

    trace_line = lambda do |_level, from, to, _brush_entities, opts = {}|
      traces << [from, to, opts[:hull_num]]
      results.fetch(traces.length - 1)
    end

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, trace_line) do
      player.send(:check_water_jump, level)
    end

    # Waist probe: origin + 8 up, 24 forward; eye probe: origin + maxs_z (32)
    assert_equal [Vec3.new(10.0, 20.0, 38.0), Vec3.new(34.0, 20.0, 38.0), 0], traces.fetch(0)
    assert_equal [Vec3.new(10.0, 20.0, 62.0), Vec3.new(34.0, 20.0, 62.0), 0], traces.fetch(1)
    assert player.water_jump
    assert_equal 225.0, player.velocity.z
    # self.movedir = trace_plane_normal * -50
    assert_equal Vec3.new(50.0, 0.0, 0.0), player.water_jump_movedir
    assert_equal 2.0, player.water_jump_time
  end

  def test_check_water_jump_requires_open_space_at_eye_level
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.water_level = 2
    level = Object.new
    wall_hit = Quake::Physics::TraceResult.new(
      all_solid: false,
      start_solid: false,
      in_open: true,
      in_water: false,
      fraction: 0.5,
      end_pos: Vec3.new(12.0, 0.0, 8.0),
      plane_normal: Vec3.new(-1.0, 0.0, 0.0),
      plane_dist: nil
    )

    Quake::Physics::HullTrace.stub(:trace_world_and_entities, wall_hit) do
      player.send(:check_water_jump, level)
    end

    refute player.water_jump
    assert_equal 0.0, player.velocity.z
  end

  def test_water_jump_move_forces_horizontal_velocity_from_movedir
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.water_jump = true
    player.water_jump_movedir = Vec3.new(50.0, 10.0, 0.0)
    player.water_jump_time = 1.0
    player.water_level = 2
    player.velocity = Vec3.new(-5.0, -5.0, 100.0)

    player.send(:water_jump_move)

    # SV_WaterJump: velocity x/y come from movedir every frame
    assert_equal Vec3.new(50.0, 10.0, 100.0), player.velocity
    assert player.water_jump
  end

  def test_water_jump_move_clears_flag_once_out_of_water
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.water_jump = true
    player.water_jump_movedir = Vec3.new(50.0, 10.0, 0.0)
    player.water_jump_time = 1.0
    player.water_level = 0
    player.velocity = Vec3.new(0.0, 0.0, 100.0)

    player.send(:water_jump_move)

    refute player.water_jump
    assert_equal 0.0, player.water_jump_time
    # C still forces x/y on the clearing frame
    assert_equal Vec3.new(50.0, 10.0, 100.0), player.velocity
  end

  def test_water_jump_move_clears_flag_after_safety_time
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.water_jump = true
    player.water_jump_movedir = Vec3.new(50.0, 10.0, 0.0)
    player.water_jump_time = -0.01
    player.water_level = 2

    player.send(:water_jump_move)

    refute player.water_jump
  end

  def test_ground_wish_velocity_scales_forward_by_third_of_pitch
    player = Quake::Physics::Player.new(position: Vec3::ORIGIN)
    player.send(:rotate, 0, 0) # consume ignored mouse deltas
    player.send(:rotate, 0, 0)
    player.instance_variable_set(:@pitch, 60.0)

    wish_dir, wish_speed = player.send(:compute_wish_velocity, { SDL::SCANCODE_W => true })

    # SV_AirMove: AngleVectors with pitch = -v_angle/3, wishvel z zeroed;
    # forward wishspeed scales by cos(60/3 degrees)
    assert_in_delta 1.0, wish_dir.x
    assert_in_delta 0.0, wish_dir.y
    assert_in_delta 200.0 * ::Math.cos(20.0 * ::Math::PI / 180.0), wish_speed
  end
end
