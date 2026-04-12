# Dump water polygon vertex bounds.

load_map "maps/e1m1.bsp"

water_renderer = @engine.instance_variable_get(:@water)
ws_list = water_renderer.instance_variable_get(:@water_surfaces)

# Find the *water0 group
water_group = ws_list.find do |ws|
  @engine.level.textures[ws[:miptex_index]].name == "*water0"
end

if water_group
  log "*water0 has #{water_group[:faces].size} subdivided polygons"

  # Bounds across all polys
  all_x = []
  all_y = []
  all_z = []
  water_group[:faces].each do |face|
    face[:verts].each do |v|
      all_x << v.x
      all_y << v.y
      all_z << v.z
    end
  end

  log "Vertex bounds:"
  log "  x: #{all_x.min} to #{all_x.max}"
  log "  y: #{all_y.min} to #{all_y.max}"
  log "  z: #{all_z.min} to #{all_z.max}"

  log ""
  log "First 5 polygons:"
  water_group[:faces].first(5).each_with_index do |face, i|
    xs = face[:verts].map(&:x)
    ys = face[:verts].map(&:y)
    zs = face[:verts].map(&:z)
    log "  poly #{i}: #{face[:verts].size} verts, x=#{xs.min}..#{xs.max} y=#{ys.min}..#{ys.max} z=#{zs.min}..#{zs.max}"
  end
end

# Also: how many faces are in the water leaf area?
log ""
log "Water surfaces with z > -300 (top water surface):"
top_count = 0
water_group[:faces].each do |face|
  z = face[:verts].first.z
  top_count += 1 if z > -300
end
log "  #{top_count} polygons"
