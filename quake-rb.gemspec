# frozen_string_literal: true

require_relative "lib/quake/version"

Gem::Specification.new do |s|
  s.name        = "quake-rb"
  s.version     = Quake::VERSION
  s.summary     = "Quake engine port in Ruby"
  s.description = "A port of the Quake (1996) engine to Ruby. Reads original " \
                  "BSP/MDL/PAK assets and renders them via OpenGL + SDL2."
  s.authors     = ["Chris Hasinski"]
  s.email       = ["krzysztof.hasinski@gmail.com"]
  s.homepage    = "https://github.com/khasinski/quake"
  s.license     = "GPL-2.0-only"

  s.files = Dir["lib/**/*", "bin/*", "README.md", "LICENSE"]
  s.executables = ["quake"]
  s.require_paths = ["lib"]

  s.required_ruby_version = ">= 3.1"

  s.add_dependency "opengl-bindings2", "~> 2.0"
  s.add_dependency "sdl2-bindings", "~> 0.2"

  s.add_development_dependency "minitest", "~> 5.0"
  s.add_development_dependency "rake", "~> 13.0"

  s.metadata = {
    "source_code_uri" => "https://github.com/khasinski/quake",
    "bug_tracker_uri" => "https://github.com/khasinski/quake/issues"
  }
end
