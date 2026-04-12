# Render water as bright magenta to see if water polygons are being drawn at all.
# Monkey-patches gl_water to render solid magenta instead of textured.

load_map "maps/e1m1.bsp"

water_renderer = @engine.instance_variable_get(:@water)
water_renderer.define_singleton_method(:render) do |alpha: 1.0|
  ws_list = instance_variable_get(:@water_surfaces)
  return if ws_list.empty?

  GL.Disable(GL::TEXTURE_2D)
  GL.Disable(GL::BLEND)
  GL.Color4f(1.0, 0.0, 1.0, 1.0) # bright magenta

  ws_list.each do |ws|
    ws[:faces].each do |face_data|
      GL.Begin(GL::TRIANGLE_FAN)
      face_data[:verts].each do |v|
        GL.Vertex3f(v.x, v.y, v.z)
      end
      GL.End
    end
  end

  GL.Color4f(1.0, 1.0, 1.0, 1.0)
  GL.Enable(GL::TEXTURE_2D)
end

noclip true
teleport 400, 1096, -240, yaw: 0, pitch: 89
ticks 5
screenshot "debug/shots/water_magenta.png"
