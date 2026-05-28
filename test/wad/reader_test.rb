# frozen_string_literal: true

require_relative "../test_helper"

class WadReaderTest < Minitest::Test
  TYP_QPIC = 66

  def test_duplicate_cleaned_names_return_first_lump_like_quake
    wad = Quake::Wad::Reader.new(
      wad_data(
        lump("SAME", qpic_data(1, 1, "\x11")),
        lump("same", qpic_data(1, 1, "\x22"))
      )
    )

    assert_equal "\x11", wad.read_qpic("same").pixels
  end

  def test_rejects_non_wad2_magic_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Wad::Reader.new("WAD3" + [0, 12].pack("VV"))
    end

    assert_match(/doesn't have WAD2 id/, error.message)
  end

  def test_rejects_short_wad_data_like_quake
    error = assert_raises(RuntimeError) do
      Quake::Wad::Reader.new("WA")
    end

    assert_match(/doesn't have WAD2 id/, error.message)
  end

  def test_read_missing_lump_raises_like_quake
    wad = Quake::Wad::Reader.new(wad_data(lump("present", qpic_data(1, 1, "\x11"))))

    error = assert_raises(RuntimeError) { wad.read("missing") }
    assert_match(/W_GetLumpinfo: missing not found/, error.message)
  end

  def test_read_qpic_missing_lump_raises_like_quake
    wad = Quake::Wad::Reader.new(wad_data(lump("present", qpic_data(1, 1, "\x11"))))

    error = assert_raises(RuntimeError) { wad.read_qpic("missing") }
    assert_match(/W_GetLumpinfo: missing not found/, error.message)
  end

  private

  def wad_data(*lumps)
    body = lumps.map { |lump| lump.fetch(:data) }.join
    directory_offset = 12 + body.bytesize
    file_offset = 12

    directory = lumps.map do |lump|
      entry = [
        file_offset,
        lump.fetch(:data).bytesize,
        lump.fetch(:data).bytesize,
        lump.fetch(:type),
        0,
        0,
        0,
        lump.fetch(:name)
      ].pack("VVVCCCCa16")
      file_offset += lump.fetch(:data).bytesize
      entry
    end.join

    "WAD2" + [lumps.length, directory_offset].pack("VV") + body + directory
  end

  def lump(name, data, type: TYP_QPIC)
    { name: name, data: data, type: type }
  end

  def qpic_data(width, height, pixels)
    [width, height].pack("VV") + pixels
  end
end
