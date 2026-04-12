# View water from very close to clearly see the texture animation.

load_map "maps/e1m1.bsp"
noclip true

# Stand at water surface level, look across
teleport 400, 800, -290, yaw: 90, pitch: 0
ticks 5
screenshot "debug/shots/water_eye.png"

# Closer to the water, looking at it from above at a low angle
teleport 400, 800, -288, yaw: 0, pitch: 30
ticks 5
screenshot "debug/shots/water_glance.png"

# Just inches above water, looking very low angle
teleport 400, 800, -295, yaw: 90, pitch: 5
ticks 5
screenshot "debug/shots/water_skim.png"
