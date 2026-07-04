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

    def initialize(width: DEFAULT_WIDTH, height: DEFAULT_HEIGHT, visible: true)
      @width = width
      @height = height
      @visible = visible

      SDL.load_lib("/opt/homebrew/lib/libSDL2.dylib")
      SDL.Init(SDL::INIT_VIDEO)

      SDL.GL_SetAttribute(SDL::GL_CONTEXT_MAJOR_VERSION, 2)
      SDL.GL_SetAttribute(SDL::GL_CONTEXT_MINOR_VERSION, 1)
      SDL.GL_SetAttribute(SDL::GL_DOUBLEBUFFER, 1)
      SDL.GL_SetAttribute(SDL::GL_DEPTH_SIZE, 24)

      window_flags = SDL::WINDOW_OPENGL
      window_flags |= visible ? SDL::WINDOW_SHOWN : SDL::WINDOW_HIDDEN

      @window = SDL.CreateWindow(
        TITLE,
        SDL::WINDOWPOS_CENTERED_MASK,
        SDL::WINDOWPOS_CENTERED_MASK,
        width, height,
        window_flags
      )

      @context = SDL.GL_CreateContext(@window)
      SDL.GL_MakeCurrent(@window, @context)
      SDL.GL_SetSwapInterval(visible ? 1 : 0) # vsync only for visible

      GL.load_lib
      GLU.load_lib

      GL.Viewport(0, 0, width, height)
      GL.Enable(GL::DEPTH_TEST)
      GL.DepthFunc(GL::LEQUAL) # R_Clear
      # Quake's axis flip reverses winding, so front faces are culled (R_SetupGL)
      GL.CullFace(GL::FRONT)
      GL.ClearColor(0.0, 0.0, 0.0, 1.0)

      SDL.SetRelativeMouseMode(SDL::TRUE) if visible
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
