# Dump original (un-subdivided) water faces from the BSP.

load_map "maps/e1m1.bsp"

water_faces = []
@engine.level.faces.each_with_index do |face, fi|
  texinfo = @engine.level.texinfo[face.texinfo_index]
  next if texinfo.nil?
  tex = @engine.level.textures[texinfo.miptex_index]
  next if tex.nil?
  next unless tex.name == "*water0"

  verts = []
  face.num_edges.times do |i|
    surfedge = @engine.level.surfedges[face.first_edge + i]
    if surfedge >= 0
      edge = @engine.level.edges[surfedge]
      verts << @engine.level.vertices[edge.v0]
    else
      edge = @engine.level.edges[-surfedge]
      verts << @engine.level.vertices[edge.v1]
    end
  end

  xs = verts.map(&:x)
  ys = verts.map(&:y)
  zs = verts.map(&:z)
  water_faces << { fi: fi, verts: verts.size, xr: [xs.min, xs.max], yr: [ys.min, ys.max], zr: [zs.min, zs.max] }
end

log "Total *water0 faces in BSP: #{water_faces.size}"
log ""
water_faces.each do |f|
  log "  face #{f[:fi]}: #{f[:verts]} verts, x=#{f[:xr].inspect} y=#{f[:yr].inspect} z=#{f[:zr].inspect}"
end

# Overall bounds
all_x = water_faces.flat_map { |f| f[:xr] }
all_y = water_faces.flat_map { |f| f[:yr] }
log ""
log "Overall x: #{all_x.min}..#{all_x.max}"
log "Overall y: #{all_y.min}..#{all_y.max}"
