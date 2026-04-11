# Test elevator behavior in e1m1 - sit on platform and ride up.

load_map "maps/e1m1.bsp"

plat_x = -544
plat_y = 2656
top_at_bottom = -119

teleport plat_x, plat_y, top_at_bottom + 2, yaw: 0
ticks 5
screenshot "debug/shots/elev_00_landed.png"
dump :"player.position", :"player.on_ground"

@engine.entities.each do |e|
  next unless e.classname == "func_plat"
  log "  func_plat state=#{e.state} pos.z=#{e.position.z}"
end

log ""
log "Riding (no input)..."
30.times do |i|
  ticks 5
  plat = @engine.entities.find { |e| e.classname == "func_plat" }
  log "  t=#{(i + 1) * 5}: player.z=#{@engine.player.position.z.round(2)} plat.z=#{plat.position.z.round(2)} plat.state=#{plat.state} on_ground=#{@engine.player.on_ground}"
end

screenshot "debug/shots/elev_final.png"
dump :"player.position", :"player.on_ground"
