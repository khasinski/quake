# Spawn at the player start, take a screenshot, dump state.

load_map "maps/e1m1.bsp"

# Settle for a few frames so physics + visibility cache stabilize
ticks 5

screenshot "debug/shots/spawn.png"
dump_state
