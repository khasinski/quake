# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/quake/entity"

class EntityParserTest < Minitest::Test
  def test_parses_simple_entity
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_player_start"
      "origin" "480 -352 88"
      "velocity" "10 20 30"
      "angle" "90"
      "flags" "512"
      "effects" "32"
      }
    ENT

    assert_equal 1, entities.size
    ent = entities.first
    assert_equal "info_player_start", ent.classname
    assert_in_delta 480.0, ent.position.x
    assert_in_delta(-352.0, ent.position.y)
    assert_in_delta 88.0, ent.position.z
    assert_equal Quake::Math::Vec3.new(10.0, 20.0, 30.0), ent.velocity
    assert_in_delta 0.0, ent.angle
    assert_equal Quake::Math::Vec3.new(0.0, 90.0, 0.0), ent.angles
    assert_equal 512, ent.flags
    assert_equal 32, ent.effects
  end

  def test_parser_rewrites_scalar_angle_to_angles_vector_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "trigger_push"
      "angle" "90"
      }
    ENT

    ent = entities.first
    assert_nil ent["angle"]
    assert_equal "0 90 0", ent["angles"]
    assert_in_delta 0.0, ent.forward_vector.x
    assert_in_delta 1.0, ent.forward_vector.y
    assert_in_delta 0.0, ent.forward_vector.z
  end

  def test_parser_applies_quake_light_key_hack
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "light"
      "light" "300"
      }
    ENT

    ent = entities.first
    assert_nil ent["light"]
    assert_equal "300", ent["light_lev"]
  end

  def test_parser_discards_utility_comment_keys_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_null"
      "_comment" "editor only"
      }
    ENT

    refute_includes entities.first.properties, "_comment"
  end

  def test_parser_discards_unknown_field_keys_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_null"
      "editor_color" "red"
      }
    ENT

    refute_includes entities.first.properties, "editor_color"
  end

  def test_parser_trims_trailing_key_spaces_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_null"
      "targetname " "door1"
      }
    ENT

    assert_equal "door1", entities.first.targetname
  end

  def test_parser_decodes_backslash_n_in_strings_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_null"
      "message" "line one\\nline two"
      }
    ENT

    assert_equal "line one\nline two", entities.first.message
  end

  def test_vector_fields_zero_fill_missing_components_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_player_start"
      "origin" "64 128"
      }
    ENT

    assert_equal Quake::Math::Vec3.new(64.0, 128.0, 0.0), entities.first.position
  end

  def test_vector_fields_ignore_extra_components_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "info_player_start"
      "velocity" "1 2 3 4"
      }
    ENT

    assert_equal Quake::Math::Vec3.new(1.0, 2.0, 3.0), entities.first.velocity
  end

  def test_parses_multiple_entities
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "worldspawn"
      "message" "Introduction"
      }
      {
      "classname" "info_player_start"
      "origin" "0 0 0"
      }
      {
      "classname" "func_door"
      "model" "*1"
      "angle" "0"
      "speed" "200"
      "targetname" "door1"
      }
    ENT

    assert_equal 3, entities.size
    assert_equal "worldspawn", entities[0].classname
    assert_equal "info_player_start", entities[1].classname
    assert_equal "func_door", entities[2].classname
  end

  def test_parser_accepts_compact_token_stream_like_quake_com_parse
    entities = Quake::EntityParser.parse(<<~ENT)
      { "classname" "worldspawn" "message" "Introduction" }
      { "classname" "info_player_start" "origin" "0 0 24" }
    ENT

    assert_equal 2, entities.size
    assert_equal "worldspawn", entities[0].classname
    assert_equal "Introduction", entities[0].message
    assert_equal "info_player_start", entities[1].classname
    assert_equal Quake::Math::Vec3.new(0.0, 0.0, 24.0), entities[1].position
  end

  def test_parser_rejects_non_brace_entity_start_like_quake
    error = assert_raises(RuntimeError) do
      Quake::EntityParser.parse('"classname" "worldspawn"')
    end

    assert_match(/ED_LoadFromFile: found classname when expecting {/, error.message)
  end

  def test_parser_rejects_eof_without_closing_brace_like_quake
    error = assert_raises(RuntimeError) do
      Quake::EntityParser.parse('{ "classname" "worldspawn"')
    end

    assert_match(/ED_ParseEntity: EOF without closing brace/, error.message)
  end

  def test_parser_rejects_closing_brace_without_value_like_quake
    error = assert_raises(RuntimeError) do
      Quake::EntityParser.parse('{ "classname" }')
    end

    assert_match(/ED_ParseEntity: closing brace without data/, error.message)
  end

  def test_parser_stops_at_nul_like_quake_com_parse
    entities = Quake::EntityParser.parse(
      "{ \"classname\" \"worldspawn\" }\0{ \"classname\" \"info_player_start\" }"
    )

    assert_equal 1, entities.size
    assert_equal "worldspawn", entities.first.classname
  end

  def test_parser_discards_empty_edicts_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      }
      {
      "_comment" "editor only"
      }
      {
      "classname" "worldspawn"
      }
    ENT

    assert_equal 1, entities.size
    assert_equal "worldspawn", entities.first.classname
  end

  def test_parser_discards_edicts_without_classname_like_quake
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "targetname" "orphan"
      }
      {
      "classname" "worldspawn"
      }
    ENT

    assert_equal 1, entities.size
    assert_equal "worldspawn", entities.first.classname
  end

  def test_brush_entity_detection
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "func_door"
      "model" "*1"
      }
      {
      "classname" "info_player_start"
      "origin" "0 0 0"
      }
    ENT

    assert entities[0].brush_entity?
    assert_equal 1, entities[0].model_index
    refute entities[1].brush_entity?
  end

  def test_forward_vector_uses_quake_angles_yaw_when_present
    ent = Quake::Entity.new(
      "classname" => "trigger_push",
      "angle" => "0",
      "angles" => "0 90 0"
    )

    assert_in_delta 0.0, ent.forward_vector.x
    assert_in_delta 1.0, ent.forward_vector.y
    assert_in_delta 0.0, ent.forward_vector.z
  end

  def test_forward_vector_uses_quake_angles_up_down_constants
    up = Quake::Entity.new("classname" => "trigger_push", "angles" => "0 -1 0")
    down = Quake::Entity.new("classname" => "trigger_push", "angles" => "0 -2 0")

    assert_equal Quake::Math::Vec3.new(0.0, 0.0, 1.0), up.forward_vector
    assert_equal Quake::Math::Vec3.new(0.0, 0.0, -1.0), down.forward_vector
  end

  def test_target_map
    entities = Quake::EntityParser.parse(<<~ENT)
      {
      "classname" "func_button"
      "target" "door1"
      }
      {
      "classname" "func_door"
      "targetname" "door1"
      }
    ENT

    target_map = Quake::EntityParser.build_target_map(entities)
    assert_equal 1, target_map["door1"].size
    assert_equal "func_door", target_map["door1"].first.classname
  end

  def test_forward_vector_cardinal_angles
    ent_0 = Quake::Entity.new("classname" => "test", "angle" => "0")
    assert_in_delta 1.0, ent_0.forward_vector.x
    assert_in_delta 0.0, ent_0.forward_vector.y

    ent_90 = Quake::Entity.new("classname" => "test", "angle" => "90")
    assert_in_delta 0.0, ent_90.forward_vector.x
    assert_in_delta 1.0, ent_90.forward_vector.y

    ent_up = Quake::Entity.new("classname" => "test", "angle" => "-1")
    assert_in_delta 1.0, ent_up.forward_vector.z

    ent_down = Quake::Entity.new("classname" => "test", "angle" => "-2")
    assert_in_delta(-1.0, ent_down.forward_vector.z)
  end

  def test_trigger_push_default_speed_matches_quakec
    ent = Quake::Entity.new("classname" => "trigger_push")

    assert_equal 1000.0, ent.speed
  end

  def test_trigger_monsterjump_uses_quake_default_speed_and_height
    ent = Quake::Entity.new("classname" => "trigger_monsterjump")

    assert_equal 200.0, ent.speed
    assert_equal 200.0, ent.height
  end

  def test_trigger_monsterjump_height_key_overrides_quake_default
    ent = Quake::Entity.new(
      "classname" => "trigger_monsterjump",
      "speed" => "320",
      "height" => "480"
    )

    assert_equal 320.0, ent.speed
    assert_equal 480.0, ent.height
  end

  def test_quake_zero_defaults_for_modeled_entity_fields
    door = Quake::Entity.new(
      "classname" => "func_door",
      "speed" => "0",
      "wait" => "0",
      "lip" => "0"
    )
    button = Quake::Entity.new(
      "classname" => "func_button",
      "speed" => "0",
      "wait" => "0",
      "lip" => "0"
    )
    counter = Quake::Entity.new(
      "classname" => "trigger_counter",
      "count" => "0"
    )

    assert_equal 100.0, door.speed
    assert_equal 3.0, door.wait
    assert_equal 8.0, door.lip

    assert_equal 40.0, button.speed
    assert_equal 1.0, button.wait
    assert_equal 4.0, button.lip

    assert_equal 2, counter.count
  end

  def test_path_corner_wait_defaults_to_zero_like_quake
    ent = Quake::Entity.new("classname" => "path_corner")

    assert_equal 0.0, ent.wait
  end

  def test_trap_shooter_wait_defaults_to_one_like_quake
    ent = Quake::Entity.new("classname" => "trap_shooter", "wait" => "0")

    assert_equal 1.0, ent.wait
  end

  def test_damageable_entity_takes_damage_and_marks_removed_when_killed
    ent = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "8"
    )

    assert ent.damageable?
    assert_equal 4.0, ent.take_damage(4)
    assert_equal 4.0, ent.health
    refute ent.removed?

    ent.take_damage(4)
    assert_equal 0.0, ent.health
    assert ent.removed?
    refute ent.damageable?
  end

  def test_monster_spawn_sets_quake_damage_aim
    ent = Quake::Entity.new("classname" => "monster_army")

    assert_equal 2, ent.instance_variable_get(:@takedamage)
    assert ent.damageable?
  end

  def test_monster_spawn_sets_quake_runtime_flags
    army = Quake::Entity.new("classname" => "monster_army")
    wizard = Quake::Entity.new("classname" => "monster_wizard")
    fish = Quake::Entity.new("classname" => "monster_fish")

    assert_equal Quake::Entity::FL_MONSTER, army.flags
    assert_equal Quake::Entity::FL_MONSTER | Quake::Entity::FL_FLY, wizard.flags
    assert_equal Quake::Entity::FL_MONSTER | Quake::Entity::FL_SWIM, fish.flags
  end

  def test_monster_spawn_preserves_authored_runtime_flags
    ent = Quake::Entity.new("classname" => "monster_army", "flags" => "512")

    assert_equal Quake::Entity::FL_MONSTER | 512, ent.flags
  end

  def test_non_monster_health_does_not_imply_quake_takedamage
    ent = Quake::Entity.new("classname" => "info_notnull", "health" => "8")

    assert_equal 0, ent.instance_variable_get(:@takedamage)
    refute ent.damageable?
  end

  def test_damageable_entity_death_marks_removed_without_engine_killed_cleanup
    ent = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "8",
      "effects" => "128"
    )
    ent.instance_variable_set(:@takedamage, 2)
    ent.instance_variable_set(:@touch, :monster_touch)

    ent.take_damage(8)

    assert ent.removed?
    assert_equal 2, ent.instance_variable_get(:@takedamage)
    assert_equal :monster_touch, ent.instance_variable_get(:@touch)
    assert_equal 128, ent.effects
  end

  def test_damageable_entity_respects_quake_takedamage_gate
    ent = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "8"
    )
    ent.instance_variable_set(:@takedamage, 0)

    refute ent.damageable?
    assert_equal 0.0, ent.take_damage(4)
    assert_equal 8.0, ent.health

    ent.instance_variable_set(:@takedamage, 2)
    assert ent.damageable?
    assert_equal 4.0, ent.take_damage(4)
    assert_equal 4.0, ent.health
  end

  def test_quake_takedamage_gate_does_not_require_positive_health
    ent = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "0",
      "takedamage" => "1"
    )

    assert ent.damageable?
    assert_equal 4.0, ent.take_damage(4)
    assert_equal(-4.0, ent.health)
    assert ent.removed?
    refute ent.damageable?
  end

  def test_damageable_entity_damage_is_ceiled_like_quake_t_damage
    ent = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "8"
    )

    assert_equal 2.0, ent.take_damage(1.25)
    assert_equal 6.0, ent.health
  end

  def test_damageable_entity_uses_quake_armor_save_fields
    ent = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "30",
      "takedamage" => "1",
      "armortype" => "0.6",
      "armorvalue" => "10"
    )

    assert_equal 4.0, ent.take_damage(10)
    assert_equal 26.0, ent.health
    assert_equal 4.0, ent.armorvalue
    assert_equal 0.6, ent.armortype
  end

  def test_damageable_entity_depleted_armor_clears_quake_armortype
    ent = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "30",
      "takedamage" => "1",
      "armortype" => "0.8",
      "armorvalue" => "5"
    )

    assert_equal 5.0, ent.take_damage(10)
    assert_equal 25.0, ent.health
    assert_equal 0.0, ent.armorvalue
    assert_equal 0.0, ent.armortype
  end

  def test_damageable_entity_godmode_saves_armor_before_quake_return
    ent = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "30",
      "takedamage" => "1",
      "flags" => "64",
      "armortype" => "0.6",
      "armorvalue" => "10"
    )

    assert_equal 0.0, ent.take_damage(10)
    assert_equal 30.0, ent.health
    assert_equal 4.0, ent.armorvalue
    assert_equal 0.6, ent.armortype
    refute ent.removed?
  end

  def test_damageable_entity_invulnerability_saves_armor_before_quake_return
    ent = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "30",
      "takedamage" => "1",
      "invincible_finished" => "12",
      "armortype" => "0.6",
      "armorvalue" => "10"
    )

    assert_equal 0.0, ent.take_damage(10, game_time: 12.0)
    assert_equal 30.0, ent.health
    assert_equal 4.0, ent.armorvalue
    assert_equal 0.6, ent.armortype
    refute ent.removed?
  end

  def test_damageable_entity_invulnerability_expires_like_quake
    ent = Quake::Entity.new(
      "classname" => "info_notnull",
      "health" => "30",
      "takedamage" => "1",
      "invincible_finished" => "12"
    )

    assert_equal 10.0, ent.take_damage(10, game_time: 12.01)
    assert_equal 20.0, ent.health
  end

  def test_damageable_entity_clamps_overkill_health_to_quake_minimum
    ent = Quake::Entity.new(
      "classname" => "monster_army",
      "health" => "8"
    )

    ent.take_damage(250)

    assert_equal(-99.0, ent.health)
    assert ent.removed?
  end

  def test_monster_spawn_defaults_supply_quake_model_and_health
    army = Quake::Entity.new("classname" => "monster_army")
    dog = Quake::Entity.new("classname" => "monster_dog")

    assert_equal "progs/soldier.mdl", army["model"]
    assert_equal 30.0, army.health
    assert army.damageable?

    assert_equal "progs/dog.mdl", dog["model"]
    assert_equal 25.0, dog.health
  end

  def test_explobox_spawn_defaults_supply_quake_model_and_health
    large = Quake::Entity.new("classname" => "misc_explobox")
    small = Quake::Entity.new("classname" => "misc_explobox2")

    assert_equal "maps/b_explob.bsp", large["model"]
    assert_equal 20.0, large.health
    assert large.damageable?

    assert_equal "maps/b_exbox2.bsp", small["model"]
    assert_equal 20.0, small.health
    assert small.damageable?
  end

  def test_pickup_spawn_defaults_supply_quake_models
    assert_equal "progs/g_nail.mdl", Quake::Entity.new("classname" => "weapon_nailgun")["model"]
    assert_equal "maps/b_bh25.bsp", Quake::Entity.new("classname" => "item_health")["model"]
    assert_equal "maps/b_bh10.bsp",
                 Quake::Entity.new("classname" => "item_health", "spawnflags" => "1")["model"]
    assert_equal "maps/b_bh100.bsp",
                 Quake::Entity.new("classname" => "item_health", "spawnflags" => "2")["model"]
    assert_equal "maps/b_shell0.bsp", Quake::Entity.new("classname" => "item_shells")["model"]
    assert_equal "maps/b_shell1.bsp",
                 Quake::Entity.new("classname" => "item_shells", "spawnflags" => "1")["model"]
    assert_equal "maps/b_nail0.bsp", Quake::Entity.new("classname" => "item_spikes")["model"]
    assert_equal "maps/b_nail1.bsp",
                 Quake::Entity.new("classname" => "item_spikes", "spawnflags" => "1")["model"]
    assert_equal "maps/b_rock0.bsp", Quake::Entity.new("classname" => "item_rockets")["model"]
    assert_equal "maps/b_rock1.bsp",
                 Quake::Entity.new("classname" => "item_rockets", "spawnflags" => "1")["model"]
    assert_equal "maps/b_batt0.bsp", Quake::Entity.new("classname" => "item_cells")["model"]
    assert_equal "maps/b_batt1.bsp",
                 Quake::Entity.new("classname" => "item_cells", "spawnflags" => "1")["model"]
    assert_equal "progs/armor.mdl", Quake::Entity.new("classname" => "item_armor2")["model"]
    assert_equal "progs/quaddama.mdl",
                 Quake::Entity.new("classname" => "item_artifact_super_damage")["model"]
    assert_equal "progs/w_s_key.mdl", Quake::Entity.new("classname" => "item_key1")["model"]
    assert_equal "progs/w_g_key.mdl", Quake::Entity.new("classname" => "item_key2")["model"]
    assert_equal "progs/end3.mdl",
                 Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "4")["model"]
    assert_equal "progs/end2.mdl",
                 Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "3")["model"]
    assert_equal "progs/end4.mdl",
                 Quake::Entity.new("classname" => "item_sigil", "spawnflags" => "12")["model"]
    assert_equal "maps/b_nail1.bsp",
                 Quake::Entity.new("classname" => "item_weapon", "spawnflags" => "12")["model"]
    assert_equal "maps/b_rock0.bsp",
                 Quake::Entity.new("classname" => "item_weapon", "spawnflags" => "7")["model"]
  end

  def test_armor_spawn_defaults_supply_quake_skins
    assert_equal 0, Quake::Entity.new("classname" => "item_armor1").skin
    assert_equal 1, Quake::Entity.new("classname" => "item_armor2").skin
    assert_equal 2, Quake::Entity.new("classname" => "item_armorInv").skin
  end

  def test_light_spawn_defaults_supply_quake_models_and_frame
    assert_equal "progs/s_light.spr", Quake::Entity.new("classname" => "light_globe")["model"]
    assert_equal "progs/flame.mdl", Quake::Entity.new("classname" => "light_torch_small_walltorch")["model"]

    large = Quake::Entity.new("classname" => "light_flame_large_yellow")
    small = Quake::Entity.new("classname" => "light_flame_small_yellow")
    white = Quake::Entity.new("classname" => "light_flame_small_white")

    assert_equal "progs/flame2.mdl", large["model"]
    assert_equal "progs/flame2.mdl", small["model"]
    assert_equal "progs/flame2.mdl", white["model"]
    assert_equal 1, large.frame
    assert_equal 0, small.frame
  end

  def test_viewthing_spawn_default_supplies_quake_player_model
    assert_equal "progs/player.mdl", Quake::Entity.new("classname" => "viewthing")["model"]
  end

  def test_misc_teleporttrain_spawn_default_supplies_quake_model_and_speed
    ent = Quake::Entity.new("classname" => "misc_teleporttrain")

    assert_equal "progs/teleport.mdl", ent["model"]
    assert_equal 100.0, ent.speed
  end

  def test_light_fluorospark_uses_quake_default_style
    ent = Quake::Entity.new("classname" => "light_fluorospark")
    explicit = Quake::Entity.new("classname" => "light_fluorospark", "style" => "7")

    assert_equal 10, ent.style
    assert_equal 7, explicit.style
  end

  def test_parses_real_bsp_entities
    pak_path = File.join(__dir__, "../data/id1/pak0.pak")
    skip "pak0.pak not found" unless File.exist?(pak_path)

    pak = Quake::Pak::Reader.new(pak_path)
    data = pak.read("maps/e1m1.bsp")
    pak.close
    level = Quake::Bsp::Reader.new(data).parse

    entities = Quake::EntityParser.parse(level.entities)
    refute_empty entities

    # Should have worldspawn
    assert entities.any? { |e| e.classname == "worldspawn" }
    # Should have player start
    assert entities.any? { |e| e.classname == "info_player_start" }
    # Should have some brush entities (doors, etc.)
    brush_ents = entities.select(&:brush_entity?)
    refute_empty brush_ents, "e1m1 should have brush entities"
  end
end
