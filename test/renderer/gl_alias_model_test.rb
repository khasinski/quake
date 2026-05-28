# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/mdl/types"
require_relative "../../lib/quake/renderer/gl_alias_model"

class GLAliasModelTest < Minitest::Test
  def test_alias_texcoord_matches_quake_front_seam
    stvert = Quake::Mdl::STVert.new(on_seam: Quake::Mdl::ALIAS_ONSEAM, s: 8, t: 4)
    tri = Quake::Mdl::Triangle.new(faces_front: 1, vertex_indices: [0, 1, 2])

    s, t = Quake::Renderer::GLAliasModel.alias_texcoord(stvert, tri, skin_width: 64, skin_height: 32)

    assert_in_delta 8.5 / 64.0, s
    assert_in_delta 4.5 / 32.0, t
  end

  def test_alias_texcoord_matches_quake_back_seam
    stvert = Quake::Mdl::STVert.new(on_seam: Quake::Mdl::ALIAS_ONSEAM, s: 8, t: 4)
    tri = Quake::Mdl::Triangle.new(faces_front: 0, vertex_indices: [0, 1, 2])

    s, t = Quake::Renderer::GLAliasModel.alias_texcoord(stvert, tri, skin_width: 64, skin_height: 32)

    assert_in_delta 40.5 / 64.0, s
    assert_in_delta 4.5 / 32.0, t
  end

  def test_alias_texcoord_matches_quake_back_non_seam
    stvert = Quake::Mdl::STVert.new(on_seam: 0, s: 8, t: 4)
    tri = Quake::Mdl::Triangle.new(faces_front: 0, vertex_indices: [0, 1, 2])

    s, = Quake::Renderer::GLAliasModel.alias_texcoord(stvert, tri, skin_width: 64, skin_height: 32)

    assert_in_delta 8.5 / 64.0, s
  end
end
