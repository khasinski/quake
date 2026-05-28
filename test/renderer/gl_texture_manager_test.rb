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

  class FakePalette
    def indexed_to_rgba(pixels)
      pixels.each_byte.flat_map { |idx| [idx, idx, idx, 255] }.pack("C*")
    end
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
