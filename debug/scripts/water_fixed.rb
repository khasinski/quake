# Test water with opaque rendering (alpha=1.0, matching GLQuake default).

load_map "maps/e1m1.bsp"
noclip true

teleport 800, 700, -286, yaw: 90, pitch: 45
ticks 10
screenshot "debug/shots/water_fixed_close.png"

teleport 400, 800, -260, yaw: 90, pitch: 25
ticks 10
screenshot "debug/shots/water_fixed_far.png"

teleport 400, 1096, -298, yaw: 90, pitch: 0
ticks 10
screenshot "debug/shots/water_fixed_surface.png"
