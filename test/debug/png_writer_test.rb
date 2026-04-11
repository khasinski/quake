# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/debug/png_writer"
require "tmpdir"

class PngWriterTest < Minitest::Test
  PngWriter = Quake::Debug::PngWriter

  def test_signature
    rgb = "\xff\x00\x00".b * 4 # 2x2 red
    png = PngWriter.encode(2, 2, rgb)
    assert_equal PngWriter::SIGNATURE, png[0, 8]
  end

  def test_writes_valid_png_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "test.png")
      width = 16
      height = 16

      # Build a simple checkerboard
      rgb = String.new(capacity: width * height * 3)
      height.times do |y|
        width.times do |x|
          if (x + y).even?
            rgb << "\xff\xff\xff".b
          else
            rgb << "\x00\x00\x00".b
          end
        end
      end

      PngWriter.write(path, width, height, rgb)

      assert File.exist?(path)
      assert File.size(path) > 8

      # Verify signature
      data = File.binread(path, 8)
      assert_equal PngWriter::SIGNATURE, data
    end
  end

  def test_flip_rows
    # 2x2 image: top row red, bottom row blue
    rgb = "\xff\x00\x00\xff\x00\x00".b + "\x00\x00\xff\x00\x00\xff".b
    flipped = PngWriter.flip_rows(rgb, 2, 2)
    # After flip: top row blue, bottom row red
    assert_equal "\x00\x00\xff\x00\x00\xff".b, flipped[0, 6]
    assert_equal "\xff\x00\x00\xff\x00\x00".b, flipped[6, 6]
  end

  def test_encode_size
    rgb = "\x80".b * (10 * 10 * 3)
    png = PngWriter.encode(10, 10, rgb)
    # Should be much smaller than raw data due to zlib
    assert png.bytesize < rgb.bytesize + 200
    # Should at least have signature + header + data + IEND
    assert png.bytesize > 50
  end
end
