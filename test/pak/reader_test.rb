# frozen_string_literal: true

require "tempfile"
require_relative "../test_helper"

class PakReaderTest < Minitest::Test
  PAK_PATH = File.join(__dir__, "../../data/id1/pak0.pak")

  def setup
    skip "pak0.pak not found" unless File.exist?(PAK_PATH)
    @pak = Quake::Pak::Reader.new(PAK_PATH)
  end

  def teardown
    @pak&.close
  end

  def test_lists_files
    files = @pak.list
    refute_empty files
    assert files.any? { |f| f.include?("maps/") }
  end

  def test_reads_palette
    data = @pak.read("gfx/palette.lmp")
    assert_equal 768, data.bytesize
  end

  def test_reads_bsp
    data = @pak.read("maps/e1m1.bsp")
    # BSP version 29 header
    version = data[0, 4].unpack1("l<")
    assert_equal 29, version
  end

  def test_read_missing_file_raises
    assert_raises(RuntimeError) { @pak.read("nonexistent/file.dat") }
  end

  def test_lookup_is_case_sensitive_like_quake_pack_search
    assert_raises(RuntimeError) { @pak.read("GFX/PALETTE.LMP") }
  end
end

class PakReaderValidationTest < Minitest::Test
  def test_rejects_pack_directory_over_quake_file_limit
    error = assert_raises(RuntimeError) do
      with_pak("PACK" + [12, 2049 * 64].pack("V2")) do |path|
        Quake::Pak::Reader.new(path)
      end
    end

    assert_match(/has 2049 files/, error.message)
  end

  private

  def with_pak(data)
    Tempfile.create(["quake-test", ".pak"]) do |file|
      file.binmode
      file.write(data)
      file.flush
      yield file.path
    end
  end
end
