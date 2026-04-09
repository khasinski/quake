# frozen_string_literal: true

require "sdl2"
require "opengl"
require "glu"

module Quake
  class Window
    DEFAULT_WIDTH  = 1280
    DEFAULT_HEIGHT = 720
    TITLE = "RubyQuake"

    attr_reader :width, :height

    def initialize(width: DEFAULT_WIDTH, height: DEFAULT_HEIGHT)
      @width = width
      @height = height

      SDL.load_lib("/opt/homebrew/lib/libSDL2.dylib")
      SDL.Init(SDL::INIT_VIDEO)

      SDL.GL_SetAttribute(SDL::GL_CONTEXT_MAJOR_VERSION, 2)
      SDL.GL_SetAttribute(SDL::GL_CONTEXT_MINOR_VERSION, 1)
      SDL.GL_SetAttribute(SDL::GL_DOUBLEBUFFER, 1)
      SDL.GL_SetAttribute(SDL::GL_DEPTH_SIZE, 24)

      @window = SDL.CreateWindow(
        TITLE,
        SDL::WINDOWPOS_CENTERED_MASK,
        SDL::WINDOWPOS_CENTERED_MASK,
        width, height,
        SDL::WINDOW_OPENGL | SDL::WINDOW_SHOWN
      )

      @context = SDL.GL_CreateContext(@window)
      SDL.GL_MakeCurrent(@window, @context)
      SDL.GL_SetSwapInterval(1) # vsync

      GL.load_lib
      GLU.load_lib

      GL.Viewport(0, 0, width, height)
      GL.Enable(GL::DEPTH_TEST)
      GL.ClearColor(0.0, 0.0, 0.0, 1.0)

      SDL.SetRelativeMouseMode(SDL::TRUE)
    end

    def swap
      SDL.GL_SwapWindow(@window)
    end

    def poll_events
      @event ||= SDL::Event.new
      while SDL.PollEvent(@event.to_ptr) != 0
        yield @event
      end
    end

    def aspect_ratio
      @width.to_f / @height
    end

    def close
      SDL.GL_DeleteContext(@context)
      SDL.DestroyWindow(@window)
      SDL.Quit
    end
  end
end
