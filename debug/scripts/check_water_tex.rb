# Check water texture upload state.

load_map "maps/e1m1.bsp"

# Get the texture indices for water vs slime
@engine.level.textures.each_with_index do |t, i|
  next unless t
  if t.name.start_with?("*")
    log "tex #{i}: #{t.name} #{t.width}x#{t.height} pixels=#{!t.pixels.nil?}"
  end
end

# Check texture manager uploaded
tm = @engine.instance_variable_get(:@tex_manager)
log ""
log "GL textures uploaded:"
@engine.level.textures.each_with_index do |t, i|
  next unless t && t.name.start_with?("*")
  gl_id = tm.gl_textures[i]
  log "  #{t.name} (idx=#{i}): gl_id=#{gl_id.inspect}"
end

# Check water surfaces precomputed
water_renderer = @engine.instance_variable_get(:@water)
ws = water_renderer.instance_variable_get(:@water_surfaces)
log ""
log "Water surface groups: #{ws.size}"
ws.each_with_index do |w, i|
  faces = w[:faces]
  miptex = @engine.level.textures[w[:miptex_index]]
  log "  group #{i}: tex=#{miptex.name} miptex_idx=#{w[:miptex_index]} faces=#{faces.size}"
end
