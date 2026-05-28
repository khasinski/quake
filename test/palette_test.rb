# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/quake/palette"

class PaletteTest < Minitest::Test
  def test_indexed_to_rgba_is_opaque_by_default_like_quake_solid_uploads
    palette = Quake::Palette.new(palette_data)

    assert_equal [255, 0, 1, 255], palette.indexed_to_rgba("\xff".b).bytes
  end

  def test_indexed_to_rgba_uses_transparency_only_when_requested
    palette = Quake::Palette.new(palette_data)

    assert_equal [255, 0, 1, 0], palette.indexed_to_rgba("\xff".b, transparent_index: 255).bytes
  end

  private

  def palette_data
    data = String.new(capacity: 768)
    256.times do |i|
      data << i << ((i + 1) & 255) << ((i + 2) & 255)
    end
    data
  end
end
