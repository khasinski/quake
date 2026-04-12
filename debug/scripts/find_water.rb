# Find water/lava/slime areas in the map by inspecting BSP leafs.

load_map "maps/e1m1.bsp"

water_leafs = []
slime_leafs = []
lava_leafs = []

@engine.level.leafs.each_with_index do |leaf, idx|
  case leaf.contents
  when -3 # CONTENTS_WATER
    water_leafs << [idx, leaf]
  when -4 # CONTENTS_SLIME
    slime_leafs << [idx, leaf]
  when -5 # CONTENTS_LAVA
    lava_leafs << [idx, leaf]
  end
end

log "WATER leafs: #{water_leafs.size}"
water_leafs.first(3).each do |idx, leaf|
  log "  leaf #{idx}: mins=[#{leaf.mins.x},#{leaf.mins.y},#{leaf.mins.z}] " \
      "maxs=[#{leaf.maxs.x},#{leaf.maxs.y},#{leaf.maxs.z}]"
end

log ""
log "SLIME leafs: #{slime_leafs.size}"
slime_leafs.first(3).each do |idx, leaf|
  log "  leaf #{idx}: mins=[#{leaf.mins.x},#{leaf.mins.y},#{leaf.mins.z}] " \
      "maxs=[#{leaf.maxs.x},#{leaf.maxs.y},#{leaf.maxs.z}]"
end

log ""
log "LAVA leafs: #{lava_leafs.size}"
lava_leafs.first(3).each do |idx, leaf|
  log "  leaf #{idx}: mins=[#{leaf.mins.x},#{leaf.mins.y},#{leaf.mins.z}] " \
      "maxs=[#{leaf.maxs.x},#{leaf.maxs.y},#{leaf.maxs.z}]"
end
