# Replace water texture with a bright checkerboard to verify warp works.

load_map "maps/e1m1.bsp"

# Create a bright 64x64 checkerboard texture and upload it
tm = @engine.instance_variable_get(:@tex_manager)
water_idx = nil
@engine.level.textures.each_with_index do |t, i|
  next unless t && t.name == "*water0"
  water_idx = i
end

if water_idx
  # Create a bright checkerboard RGBA texture
  size = 64
  rgba = String.new(capacity: size * size * 4)
  size.times do |y|
    size.times do |x|
      if ((x / 8) + (y / 8)).even?
        rgba << "\x00\x80\xFF\xFF" # blue
      else
        rgba << "\xFF\xFF\x00\xFF" # yellow
      end
    end
  end

  gl_id = tm.gl_textures[water_idx]
  GL.BindTexture(GL::TEXTURE_2D, gl_id)
  GL.TexImage2D(GL::TEXTURE_2D, 0, GL::RGBA, size, size, 0,
                GL::RGBA, GL::UNSIGNED_BYTE, rgba)
  GL.GenerateMipmap(GL::TEXTURE_2D)
  log "Replaced *water0 texture (gl_id=#{gl_id}) with checkerboard"
end

noclip true
teleport 800, 700, -286, yaw: 90, pitch: 45
ticks 5
screenshot "debug/shots/water_checker_close.png"

teleport 400, 800, -260, yaw: 90, pitch: 25
ticks 5
screenshot "debug/shots/water_checker_far.png"
