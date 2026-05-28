# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../lib/quake/renderer/gl_texture_manager"

class GLTextureManagerTest < Minitest::Test
  def test_upload_texture_uses_glquake_default_mipmap_filter
    manager = Quake::Renderer::GLTextureManager.new(nil, FakePalette.new)
    texture = Quake::Bsp::MipTex.new(
      name: "brick",
      width: 2,
      height: 2,
      offsets: [0, 0, 0, 0],
      pixels: "\x01\x02\x03\x04".b,
      anim_total: 0,
      anim_min: 0,
      anim_max: 0,
      anim_next: nil,
      alternate_anims: nil
    )
    params = []

    stub_gl_methods(
      GenTextures: ->(_count, buf) { buf.replace([123].pack("V")) },
      BindTexture: ->(_target, _texture) {},
      TexImage2D: ->(*_args) {},
      TexParameteri: ->(_target, param, value) { params << [param, value] },
      GenerateMipmap: ->(_target) {}
    ) do
      assert_equal 123, manager.send(:upload_texture, texture)
    end

    assert_includes params, [GL::TEXTURE_MIN_FILTER, GL::LINEAR_MIPMAP_NEAREST]
    assert_includes params, [GL::TEXTURE_MAG_FILTER, GL::LINEAR]
  end

  def test_upload_texture_keeps_palette_index_255_opaque_like_glquake_alpha_false
    palette = RecordingPalette.new
    manager = Quake::Renderer::GLTextureManager.new(nil, palette)
    texture = Quake::Bsp::MipTex.new(
      name: "brick",
      width: 2,
      height: 2,
      offsets: [0, 0, 0, 0],
      pixels: "\xfc\xfd\xfe\xff".b,
      anim_total: 0,
      anim_min: 0,
      anim_max: 0,
      anim_next: nil,
      alternate_anims: nil
    )

    stub_gl_methods(
      GenTextures: ->(_count, buf) { buf.replace([123].pack("V")) },
      BindTexture: ->(_target, _texture) {},
      TexImage2D: ->(*_args) {},
      TexParameteri: ->(_target, _param, _value) {},
      GenerateMipmap: ->(_target) {}
    ) do
      manager.send(:upload_texture, texture)
    end

    assert_equal [nil], palette.transparent_indices
  end

  def test_bind_uses_quake_texture_animation_time
    manager = Quake::Renderer::GLTextureManager.new(
      FakeLevel.new([
        miptex(anim_total: 20, anim_min: 0, anim_max: 10, anim_next: 1),
        miptex(anim_total: 20, anim_min: 10, anim_max: 20, anim_next: 0)
      ]),
      FakePalette.new
    )
    manager.gl_textures[0] = 100
    manager.gl_textures[1] = 101
    bound = []

    stub_gl_methods(BindTexture: ->(_target, texture) { bound << texture }) do
      manager.bind(0, time: 0.9)
      manager.bind(0, time: 1.0)
      manager.bind(0, time: 2.0)
    end

    assert_equal [100, 101, 100], bound
  end

  def test_bind_uses_alternate_animation_chain_when_entity_frame_is_nonzero
    manager = Quake::Renderer::GLTextureManager.new(
      FakeLevel.new([
        miptex(anim_total: 0, anim_min: 0, anim_max: 0, anim_next: nil, alternate_anims: 2),
        nil,
        miptex(anim_total: 10, anim_min: 0, anim_max: 10, anim_next: 2)
      ]),
      FakePalette.new
    )
    manager.gl_textures[0] = 100
    manager.gl_textures[2] = 102
    bound = []

    stub_gl_methods(BindTexture: ->(_target, texture) { bound << texture }) do
      manager.bind(0, alternate: false)
      manager.bind(0, alternate: true)
    end

    assert_equal [100, 102], bound
  end

  class FakePalette
    def indexed_to_rgba(pixels, transparent_index: nil)
      pixels.each_byte.flat_map { |idx| [idx, idx, idx, 255] }.pack("C*")
    end
  end

  class RecordingPalette
    attr_reader :transparent_indices

    def initialize
      @transparent_indices = []
    end

    def indexed_to_rgba(pixels, transparent_index: nil)
      @transparent_indices << transparent_index
      pixels.each_byte.flat_map { |idx| [idx, idx, idx, 255] }.pack("C*")
    end
  end

  FakeLevel = Data.define(:textures)

  def miptex(anim_total:, anim_min:, anim_max:, anim_next:, alternate_anims: nil)
    Quake::Bsp::MipTex.new(
      name: "+0anim",
      width: 1,
      height: 1,
      offsets: [0, 0, 0, 0],
      pixels: "\x00".b,
      anim_total: anim_total,
      anim_min: anim_min,
      anim_max: anim_max,
      anim_next: anim_next,
      alternate_anims: alternate_anims
    )
  end

  def stub_gl_methods(methods)
    gl_singleton = GL.singleton_class
    originals = {}
    methods.each do |name, replacement|
      originals[name] = GL.method(name) if GL.respond_to?(name)
      gl_singleton.define_method(name, &replacement)
    end
    yield
  ensure
    methods.each_key do |name|
      if originals[name]
        original = originals[name]
        gl_singleton.define_method(name) { |*args| original.call(*args) }
      else
        gl_singleton.remove_method(name)
      end
    end
  end
end
