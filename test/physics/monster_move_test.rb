# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/physics/monster_move"

# Tests for the sv_move.c port (SV_CheckBottom, SV_movestep, SV_StepDirection,
# SV_NewChaseDir, SV_CloseEnough, SV_MoveToGoal, PF_changeyaw, PF_walkmove,
# PF_droptofloor) against a stubbed flat-floor world.
class MonsterMoveTest < Minitest::Test
  Vec3 = Quake::Math::Vec3
  MonsterMove = Quake::Physics::MonsterMove
  TraceResult = Quake::Physics::TraceResult

  FL_ONGROUND = MonsterMove::FL_ONGROUND
  FL_FLY = MonsterMove::FL_FLY

  class Mover
    attr_accessor :origin, :mins, :maxs, :flags, :angles_y, :ideal_yaw,
                  :yaw_speed, :enemy, :goalentity

    def initialize(origin: Vec3.new(0.0, 0.0, 24.0),
                   mins: Vec3.new(-16.0, -16.0, -24.0),
                   maxs: Vec3.new(16.0, 16.0, 40.0))
      @origin = origin
      @mins = mins
      @maxs = maxs
      @flags = 0
      @angles_y = 0.0
      @ideal_yaw = 0.0
      @yaw_speed = 20.0
      @enemy = nil
      @goalentity = nil
    end
  end

  # World with a solid floor at z = floor_z that only extends over x <= edge_x.
  class FlatWorld
    attr_accessor :floor_z, :edge_x, :rand_value

    def initialize(floor_z: 0.0, edge_x: Float::INFINITY)
      @floor_z = floor_z
      @edge_x = edge_x
      @rand_value = 0.5
    end

    def random = @rand_value

    def point_contents(point)
      if point.z < floor_z && point.x <= edge_x
        Quake::Physics::CONTENTS_SOLID
      else
        Quake::Physics::CONTENTS_EMPTY
      end
    end

    def trace_point(p1, p2)
      clip(p1, p2, floor_z)
    end

    def trace_box(mover, p1, p2)
      clip(p1, p2, floor_z - mover.mins.z)
    end

    private

    def clip(p1, p2, plane)
      over_floor = p1.x <= edge_x
      if !over_floor || (p1.z >= plane && p2.z >= plane)
        open(p2)
      elsif p1.z < plane && p2.z < plane
        TraceResult.new(all_solid: true, start_solid: true, in_open: false,
                        in_water: false, fraction: 1.0, end_pos: p2,
                        plane_normal: nil, plane_dist: nil)
      elsif p1.z >= plane
        frac = (p1.z - plane) / (p1.z - p2.z)
        TraceResult.new(all_solid: false, start_solid: false, in_open: true,
                        in_water: false, fraction: frac,
                        end_pos: p1 + (p2 - p1) * frac,
                        plane_normal: Vec3.new(0.0, 0.0, 1.0),
                        plane_dist: plane)
      else
        TraceResult.new(all_solid: false, start_solid: true, in_open: true,
                        in_water: false, fraction: 1.0, end_pos: p2,
                        plane_normal: nil, plane_dist: nil)
      end
    end

    def open(end_pos)
      TraceResult.new(all_solid: false, start_solid: false, in_open: true,
                      in_water: false, fraction: 1.0, end_pos: end_pos,
                      plane_normal: nil, plane_dist: nil)
    end
  end

  def test_anglemod_wraps_into_0_360
    assert_in_delta 10.0, MonsterMove.anglemod(370.0)
    assert_in_delta 350.0, MonsterMove.anglemod(-10.0)
    assert_in_delta 0.0, MonsterMove.anglemod(720.0)
  end

  def test_hull_selection_matches_sv_hullforentity
    assert_equal 0, MonsterMove.hull_for_size(Vec3::ORIGIN, Vec3::ORIGIN)
    # soldier/zombie/wizard: 32-wide box -> hull 1
    assert_equal 1, MonsterMove.hull_for_size(Vec3.new(-16.0, -16.0, -24.0),
                                              Vec3.new(16.0, 16.0, 40.0))
    # dog/demon/shambler: 64-wide box -> hull 2
    assert_equal 2, MonsterMove.hull_for_size(Vec3.new(-32.0, -32.0, -24.0),
                                              Vec3.new(32.0, 32.0, 64.0))
  end

  def test_change_yaw_clamps_to_yaw_speed
    m = Mover.new
    m.angles_y = 0.0
    m.ideal_yaw = 90.0
    m.yaw_speed = 20.0
    MonsterMove.change_yaw(m)
    assert_in_delta 20.0, m.angles_y
  end

  def test_change_yaw_turns_through_the_shorter_arc
    m = Mover.new
    m.angles_y = 350.0
    m.ideal_yaw = 30.0
    m.yaw_speed = 20.0
    MonsterMove.change_yaw(m)
    assert_in_delta 10.0, m.angles_y
  end

  def test_change_yaw_negative_direction
    m = Mover.new
    m.angles_y = 30.0
    m.ideal_yaw = 350.0
    m.yaw_speed = 20.0
    MonsterMove.change_yaw(m)
    assert_in_delta 10.0, m.angles_y
  end

  def test_check_bottom_true_on_solid_floor
    world = FlatWorld.new
    m = Mover.new
    assert MonsterMove.check_bottom(m, world)
  end

  def test_check_bottom_false_over_an_edge
    # Floor ends at x = 0; monster centered past the edge has no support.
    world = FlatWorld.new(edge_x: -100.0)
    m = Mover.new
    refute MonsterMove.check_bottom(m, world)
  end

  def test_walk_move_requires_ground_fly_or_swim
    world = FlatWorld.new
    m = Mover.new
    refute MonsterMove.walk_move(m, 0.0, 8.0, world)
    m.flags |= FL_ONGROUND
    assert MonsterMove.walk_move(m, 0.0, 8.0, world)
    assert_in_delta 8.0, m.origin.x
    assert_in_delta 24.0, m.origin.z # stays planted on the floor
  end

  def test_move_step_refuses_to_walk_off_an_edge
    world = FlatWorld.new(edge_x: 4.0)
    m = Mover.new
    m.flags |= FL_ONGROUND
    refute MonsterMove.move_step(m, Vec3.new(16.0, 0.0, 0.0), world)
    assert_in_delta 0.0, m.origin.x # no move is done
    assert_in_delta 24.0, m.origin.z
  end

  def test_fly_move_step_adjusts_toward_enemy_height
    world = FlatWorld.new
    m = Mover.new(origin: Vec3.new(0.0, 0.0, 200.0))
    m.flags |= FL_FLY
    m.enemy = Mover.new(origin: Vec3.new(0.0, 0.0, 100.0))
    # dz = 100 > 40 -> descend 8 while moving
    assert MonsterMove.move_step(m, Vec3.new(8.0, 0.0, 0.0), world)
    assert_in_delta 8.0, m.origin.x
    assert_in_delta 192.0, m.origin.z
  end

  def test_step_direction_reverts_move_when_not_facing
    world = FlatWorld.new
    m = Mover.new
    m.flags |= FL_ONGROUND
    m.angles_y = 180.0
    m.yaw_speed = 10.0 # can only turn 10 deg; wants 0 -> delta 170
    assert MonsterMove.step_direction(m, 0.0, 8.0, world)
    assert_in_delta 0.0, m.origin.x # step withheld until turned far enough
    # PF_changeyaw: move of exactly -180 wraps to +180, clamped to +10
    assert_in_delta 190.0, m.angles_y
  end

  def test_step_direction_takes_step_when_facing
    world = FlatWorld.new
    m = Mover.new
    m.flags |= FL_ONGROUND
    m.angles_y = 0.0
    assert MonsterMove.step_direction(m, 0.0, 8.0, world)
    assert_in_delta 8.0, m.origin.x
  end

  def test_drop_to_floor_lands_and_sets_onground
    world = FlatWorld.new
    m = Mover.new(origin: Vec3.new(0.0, 0.0, 100.0))
    assert MonsterMove.drop_to_floor(m, world)
    assert_in_delta 24.0, m.origin.z
    assert_equal FL_ONGROUND, m.flags & FL_ONGROUND
  end

  def test_drop_to_floor_fails_over_the_void
    world = FlatWorld.new(edge_x: -100.0)
    m = Mover.new(origin: Vec3.new(0.0, 0.0, 100.0))
    refute MonsterMove.drop_to_floor(m, world)
    assert_in_delta 100.0, m.origin.z
  end

  def test_close_enough_uses_expanded_abs_boxes
    m = Mover.new
    goal = Mover.new(origin: Vec3.new(40.0, 0.0, 24.0),
                     mins: Vec3.new(-8.0, -8.0, -8.0),
                     maxs: Vec3.new(8.0, 8.0, 8.0))
    refute MonsterMove.close_enough(m, goal, 8.0)
    assert MonsterMove.close_enough(m, goal, 16.0)
  end

  def test_move_to_goal_returns_early_when_close_to_goal_with_enemy
    world = FlatWorld.new
    m = Mover.new
    m.flags |= FL_ONGROUND
    m.enemy = Mover.new(origin: Vec3.new(30.0, 0.0, 24.0))
    m.goalentity = m.enemy
    assert MonsterMove.move_to_goal(m, 20.0, world)
    assert_in_delta 0.0, m.origin.x # close enough: no bump-around
  end

  def test_move_to_goal_steps_toward_ideal_yaw
    world = FlatWorld.new
    world.rand_value = 0.0 # (rand & 3) == 0 -> take the straight step
    m = Mover.new
    m.flags |= FL_ONGROUND
    m.goalentity = Mover.new(origin: Vec3.new(500.0, 0.0, 24.0))
    m.ideal_yaw = 0.0
    assert MonsterMove.move_to_goal(m, 8.0, world)
    assert_in_delta 8.0, m.origin.x
  end

  def test_new_chase_dir_faces_goal_on_open_floor
    world = FlatWorld.new
    world.rand_value = 0.0
    m = Mover.new
    m.flags |= FL_ONGROUND
    goal = Mover.new(origin: Vec3.new(500.0, 0.0, 24.0))
    MonsterMove.new_chase_dir(m, goal, 8.0, world)
    assert m.origin.x.positive? # made progress in some +x direction
  end
end
