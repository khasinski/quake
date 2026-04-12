# Top-down view of water to clearly see the texture.

load_map "maps/e1m1.bsp"
noclip true

# Hover above water surface (water top z=-296), look straight down
teleport 400, 1096, -240, yaw: 0, pitch: 89
ticks 5
screenshot "debug/shots/water_topdown.png"

# Same but slime area (smaller leaf so closer)
# slime leaf: 144..320, 2640..2992, -176..-136
teleport 232, 2824, -100, yaw: 0, pitch: 89
ticks 5
screenshot "debug/shots/slime_topdown.png"

# Compare with regular floor texture from above
ps = @engine.entities.find { |e| e.classname == "info_player_start" }
teleport ps.position.x, ps.position.y, ps.position.z + 50, yaw: 0, pitch: 89
ticks 5
screenshot "debug/shots/floor_topdown.png"
