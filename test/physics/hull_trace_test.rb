# frozen_string_literal: true

require_relative "../test_helper"

class HullTraceTest < Minitest::Test
  Vec3 = Quake::Math::Vec3
  HullTrace = Quake::Physics::HullTrace
  ClipNode = Quake::Bsp::ClipNode
  Plane = Quake::Bsp::Plane

  def test_hull_for_box_matches_quake_clipnode_setup
    hull = HullTrace.hull_for_box(
      Vec3.new(-16.0, -24.0, -32.0),
      Vec3.new(16.0, 32.0, 64.0)
    )

    assert_equal 0, hull.first_clipnode
    assert_equal 5, hull.last_clipnode
    assert_equal [0, 1, 2, 3, 4, 5], hull.clipnodes.map(&:plane_index)
    assert_equal [[-1, 1], [2, -1], [-1, 3], [4, -1], [-1, 5], [-2, -1]],
                 hull.clipnodes.map(&:children)
    assert_equal [0, 0, 1, 1, 2, 2], hull.planes.map(&:type)
    assert_equal [16.0, -16.0, 32.0, -24.0, 64.0, -32.0],
                 hull.planes.map(&:dist)
  end

  def test_point_contents_empty_space
    # Simple tree: one node with plane at x=0
    # children[0] (x>0) = CONTENTS_EMPTY (-1)
    # children[1] (x<0) = CONTENTS_SOLID (-2)
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 0.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-1, -2])]

    result = HullTrace.point_contents(clipnodes, planes, 0, Vec3.new(10.0, 0.0, 0.0))
    assert_equal(-1, result) # CONTENTS_EMPTY
  end

  def test_point_contents_solid
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 0.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-1, -2])]

    result = HullTrace.point_contents(clipnodes, planes, 0, Vec3.new(-10.0, 0.0, 0.0))
    assert_equal(-2, result) # CONTENTS_SOLID
  end

  def test_point_contents_uses_plane_type_axis_like_quake
    planes = [Plane.new(normal: Vec3.new(0.0, 1.0, 0.0), dist: 5.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-1, -2])]

    result = HullTrace.point_contents(clipnodes, planes, 0, Vec3.new(10.0, 0.0, 0.0))

    assert_equal(-1, result)
  end

  def test_point_contents_rejects_bad_node_number_like_quake
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 0.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-1, -2])]

    error = assert_raises(RuntimeError) do
      HullTrace.point_contents(clipnodes, planes, 1, Vec3::ORIGIN)
    end

    assert_equal "SV_HullPointContents: bad node number", error.message
  end

  def test_trace_clear_path
    # Open space on both sides
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 100.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-1, -1])]

    result = HullTrace.trace(clipnodes, planes, 0,
                             Vec3.new(0.0, 0.0, 0.0),
                             Vec3.new(50.0, 0.0, 0.0))

    assert_in_delta 1.0, result.fraction
    assert_in_delta 50.0, result.end_pos.x
  end

  def test_trace_hits_wall
    # Wall at x=50: front (x>50) is solid, back (x<50) is empty
    # Player walks from x=0 (empty) toward x=100, should hit wall at x~50
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 50.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-2, -1])] # front=solid, back=empty

    result = HullTrace.trace(clipnodes, planes, 0,
                             Vec3.new(0.0, 0.0, 0.0),
                             Vec3.new(100.0, 0.0, 0.0))

    assert result.fraction < 1.0, "should hit the wall"
    assert result.end_pos.x <= 50.0, "should stop at or before wall"
  end

  def test_trace_uses_plane_type_axis_like_quake
    planes = [Plane.new(normal: Vec3.new(0.0, 1.0, 0.0), dist: 50.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-2, -1])]

    result = HullTrace.trace(
      clipnodes, planes, 0, Vec3::ORIGIN, Vec3.new(100.0, 0.0, 0.0)
    )

    assert result.fraction < 1.0
  end

  def test_trace_rejects_bad_node_number_like_quake
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 50.0, type: 0)]
    clipnodes = [ClipNode.new(plane_index: 0, children: [-1, -1])]

    error = assert_raises(RuntimeError) do
      HullTrace.trace(
        clipnodes, planes, 1, Vec3::ORIGIN, Vec3.new(100.0, 0.0, 0.0)
      )
    end

    assert_equal "SV_RecursiveHullCheck: bad node number", error.message
  end

  def test_trace_with_real_data
    level = load_level
    skip "pak0.pak not found" unless level

    start_pos = find_player_start(level)
    model = level.models[0]
    hull_index = model.head_nodes[1]

    # Player start should be in empty space
    contents = HullTrace.point_contents(
      level.clipnodes, level.planes, hull_index, start_pos
    )
    assert_equal(-1, contents, "player start should be in empty space")
  end

  def test_player_move_with_real_data
    level = load_level
    skip "pak0.pak not found" unless level

    start_pos = find_player_start(level)

    # Small move should succeed (player start has open space around it)
    forward = Vec3.new(1.0, 0.0, 0.0)
    result = HullTrace.trace_world_and_entities(level, start_pos, start_pos + forward, nil)

    # Should have moved (maybe not full distance if wall, but at least some)
    refute_equal 0.0, result.fraction, "player should be able to move from start"
  end

  def test_func_illusionary_does_not_block_world_entity_trace_like_quake
    level = level_with_solid_submodel
    wall = Quake::Entity.new("classname" => "func_wall", "model" => "*1")
    illusionary = Quake::Entity.new("classname" => "func_illusionary", "model" => "*1")

    blocked = HullTrace.trace_world_and_entities(
      level, Vec3::ORIGIN, Vec3.new(100.0, 0.0, 0.0), [wall], hull_num: 0
    )
    clear = HullTrace.trace_world_and_entities(
      level, Vec3::ORIGIN, Vec3.new(100.0, 0.0, 0.0), [illusionary], hull_num: 0
    )

    assert blocked.fraction < 1.0
    assert_in_delta 1.0, clear.fraction
  end

  def test_world_entity_trace_records_quake_trace_ent_for_brush_hit
    level = level_with_solid_submodel
    wall = Quake::Entity.new("classname" => "func_wall", "model" => "*1")

    result = HullTrace.trace_world_and_entities(
      level, Vec3::ORIGIN, Vec3.new(100.0, 0.0, 0.0), [wall], hull_num: 0
    )

    assert result.fraction < 1.0
    assert_same wall, result.entity
  end

  private

  def level_with_solid_submodel
    planes = [Plane.new(normal: Vec3.new(1.0, 0.0, 0.0), dist: 50.0, type: 0)]
    clipnodes = [
      ClipNode.new(plane_index: 0, children: [-1, -1]),
      ClipNode.new(plane_index: 0, children: [-2, -1])
    ]
    # Render-node mirror of the clipnodes: hull 0 (point) traces build their
    # clipnodes from nodes/leafs, like Quake's Mod_MakeHull0.
    # Node child < 0 encodes leaf -(child + 1).
    nodes = [
      node_with_children([-1, -1]), # world: leaf 0 (empty) on both sides
      node_with_children([-2, -1])  # submodel: leaf 1 (solid) in front
    ]
    leafs = [
      leaf_with_contents(Quake::Physics::CONTENTS_EMPTY),
      leaf_with_contents(Quake::Physics::CONTENTS_SOLID)
    ]
    models = [
      Quake::Bsp::Model.new(
        mins: Vec3::ORIGIN,
        maxs: Vec3::ORIGIN,
        origin: Vec3::ORIGIN,
        head_nodes: [0, 0, 0, 0],
        vis_leafs: 0,
        first_face: 0,
        num_faces: 0
      ),
      Quake::Bsp::Model.new(
        mins: Vec3::ORIGIN,
        maxs: Vec3.new(100.0, 100.0, 100.0),
        origin: Vec3::ORIGIN,
        head_nodes: [1, 1, 1, 1],
        vis_leafs: 0,
        first_face: 0,
        num_faces: 0
      )
    ]
    Quake::Bsp::Level.new(
      vertices: [],
      edges: [],
      faces: [],
      surfedges: [],
      planes: planes,
      nodes: nodes,
      leafs: leafs,
      clipnodes: clipnodes,
      texinfo: [],
      models: models,
      marksurfaces: [],
      entities: "",
      visibility: "",
      lighting: "",
      textures: []
    )
  end

  def node_with_children(children)
    Quake::Bsp::Node.new(
      plane_index: 0, children: children,
      mins: Vec3::ORIGIN, maxs: Vec3::ORIGIN,
      first_face: 0, num_faces: 0
    )
  end

  def leaf_with_contents(contents)
    Quake::Bsp::Leaf.new(
      contents: contents, vis_offset: -1,
      mins: Vec3::ORIGIN, maxs: Vec3::ORIGIN,
      first_marksurface: 0, num_marksurfaces: 0, ambient_levels: [0, 0, 0, 0]
    )
  end

  def load_level
    pak_path = File.join(__dir__, "../../data/id1/pak0.pak")
    return nil unless File.exist?(pak_path)

    pak = Quake::Pak::Reader.new(pak_path)
    data = pak.read("maps/e1m1.bsp")
    pak.close
    Quake::Bsp::Reader.new(data).parse
  end

  def find_player_start(level)
    if level.entities =~ /"classname"\s+"info_player_start".*?"origin"\s+"([^"]+)"/m
      coords = $1.split.map(&:to_f)
      Vec3.new(coords[0], coords[1], coords[2])
    else
      Vec3.new(0.0, 0.0, 0.0)
    end
  end
end
