# Render water fully opaque with REPLACE texture mode to see the raw texture.

load_map "maps/e1m1.bsp"

water_renderer = @engine.instance_variable_get(:@water)

# Override render to use opaque + REPLACE env mode
original_render = water_renderer.method(:render)
water_renderer.define_singleton_method(:render) do |alpha: 1.0|
  ws_list = instance_variable_get(:@water_surfaces)
  return if ws_list.empty?

  GL.Disable(GL::BLEND)
  GL.Enable(GL::TEXTURE_2D)
  GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::REPLACE)

  tm = instance_variable_get(:@texture_manager)
  ts = instance_variable_get(:@turbsin)
  t = instance_variable_get(:@time)
  tscale = Quake::Renderer::GLWater::TURBSCALE

  ws_list.each do |ws|
    tm.bind(ws[:miptex_index])
    ws[:faces].each do |face_data|
      GL.Begin(GL::TRIANGLE_FAN)
      face_data[:verts].each_with_index do |v, i|
        os, ot = face_data[:texcoords][i]
        s = os + ts[((ot * 0.125 + t) * tscale).to_i & 255]
        s /= 64.0
        tt = ot + ts[((os * 0.125 + t) * tscale).to_i & 255]
        tt /= 64.0
        GL.TexCoord2f(s, tt)
        GL.Vertex3f(v.x, v.y, v.z)
      end
      GL.End
    end
  end

  GL.TexEnvi(GL::TEXTURE_ENV, GL::TEXTURE_ENV_MODE, GL::MODULATE)
  GL.Color4f(1.0, 1.0, 1.0, 1.0)
end

noclip true

# Close-up from above, 10 units above water surface
teleport 800, 700, -286, yaw: 90, pitch: 45
ticks 5
screenshot "debug/shots/water_opaque_close.png"

# From further back
teleport 400, 800, -250, yaw: 90, pitch: 30
ticks 5
screenshot "debug/shots/water_opaque_far.png"
