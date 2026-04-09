# frozen_string_literal: true

require "ffi"

module Quake
  module Sound
    # Low-level FFI bindings to SDL2_mixer for WAV playback.
    module MixerLib
      extend FFI::Library
      ffi_lib "/opt/homebrew/lib/libSDL2_mixer.dylib"

      MIX_DEFAULT_FORMAT = 0x8010 # AUDIO_S16LSB

      attach_function :Mix_OpenAudio, [:int, :uint16, :int, :int], :int
      attach_function :Mix_CloseAudio, [], :void
      attach_function :Mix_AllocateChannels, [:int], :int
      attach_function :Mix_LoadWAV_RW, [:pointer, :int], :pointer
      attach_function :Mix_FreeChunk, [:pointer], :void
      attach_function :Mix_PlayChannelTimed, [:int, :pointer, :int, :int], :int
      attach_function :Mix_Volume, [:int, :int], :int
      attach_function :Mix_HaltChannel, [:int], :int
    end

    # High-level sound manager: loads WAVs from PAK, plays them by name.
    class Mixer
      MAX_CHANNELS = 16

      def initialize(pak)
        @pak = pak
        @chunks = {} # sound_path -> FFI pointer
        @open = false
      end

      def open
        result = MixerLib.Mix_OpenAudio(22050, MixerLib::MIX_DEFAULT_FORMAT, 2, 1024)
        if result < 0
          puts "Warning: Could not open audio"
          return
        end
        MixerLib.Mix_AllocateChannels(MAX_CHANNELS)
        @open = true
        puts "Audio initialized (#{MAX_CHANNELS} channels)"
      end

      def close
        @chunks.each_value { |chunk| MixerLib.Mix_FreeChunk(chunk) }
        @chunks.clear
        MixerLib.Mix_CloseAudio if @open
        @open = false
      end

      # Play a sound from the PAK. path is relative (e.g. "items/health1.wav").
      # Returns channel number or -1 on failure.
      def play(path, volume: 128, loop_count: 0)
        return -1 unless @open

        full_path = path.start_with?("sound/") ? path : "sound/#{path}"
        chunk = load_chunk(full_path)
        return -1 unless chunk

        MixerLib.Mix_Volume(-1, volume)
        MixerLib.Mix_PlayChannelTimed(-1, chunk, loop_count, -1)
      end

      def loaded?
        @open
      end

      private

      def load_chunk(path)
        return @chunks[path] if @chunks.key?(path)

        data = @pak.read(path)
        unless data
          @chunks[path] = nil
          return nil
        end

        # Create SDL_RWops from memory and load as WAV
        rw = sdl_rw_from_mem(data)
        chunk = MixerLib.Mix_LoadWAV_RW(rw, 1) # 1 = free RW after load
        if chunk.null?
          @chunks[path] = nil
          return nil
        end

        @chunks[path] = chunk
        chunk
      end

      def sdl_rw_from_mem(data)
        # Use SDL's RWFromMem
        ptr = FFI::MemoryPointer.new(:uint8, data.bytesize)
        ptr.put_bytes(0, data)

        # Keep reference to prevent GC
        @mem_refs ||= []
        @mem_refs << ptr

        SDL.RWFromMem(ptr, data.bytesize)
      end
    end
  end
end
