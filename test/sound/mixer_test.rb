# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/sound/mixer"

class SoundMixerTest < Minitest::Test
  def test_mixer_library_names_can_be_overridden
    old = ENV["QUAKE_SDL2_MIXER"]
    ENV["QUAKE_SDL2_MIXER"] = "/tmp/libcustom_mixer.dylib"

    assert_equal ["/tmp/libcustom_mixer.dylib"], Quake::Sound::MixerLib.library_names
  ensure
    ENV["QUAKE_SDL2_MIXER"] = old
  end

  def test_mixer_library_names_include_portable_candidates
    old = ENV["QUAKE_SDL2_MIXER"]
    ENV.delete("QUAKE_SDL2_MIXER")

    names = Quake::Sound::MixerLib.library_names

    assert names.any? { |name| name.include?("SDL2_mixer") }
    refute_equal ["/opt/homebrew/lib/libSDL2_mixer.dylib"], names
  ensure
    ENV["QUAKE_SDL2_MIXER"] = old
  end
end
