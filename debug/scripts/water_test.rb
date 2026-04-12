# Teleport above water and screenshot.
# Largest water leaf in e1m1: x=-192..992, y=448..1744, z=-336..-296

load_map "maps/e1m1.bsp"
noclip true # so we can fly anywhere

# Hover above the water surface (top is at z=-296)
teleport 400, 1096, -200, yaw: 90, pitch: 30
ticks 5
screenshot "debug/shots/water_above.png"
dump :"player.position", :"player.water_level"

# Now look DOWN at the water
teleport 400, 1096, -200, yaw: 0, pitch: 60
ticks 5
screenshot "debug/shots/water_down.png"

# Submerge in water
teleport 400, 1096, -310, yaw: 0, pitch: 0
ticks 5
screenshot "debug/shots/water_under.png"
dump :"player.position", :"player.water_level"

# At the water surface looking across
teleport 400, 1096, -298, yaw: 90, pitch: 0
ticks 5
screenshot "debug/shots/water_surface.png"
dump :"player.water_level"
