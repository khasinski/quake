# Find platform positions by inspecting the brush models directly.

load_map "maps/e1m1.bsp"

# Player start
ps = @engine.player.position
log "player_start = [#{ps.x}, #{ps.y}, #{ps.z}]"
log ""

# Examine all func_plats including their model bounds
@engine.entities.each do |ent|
  next unless ent.classname == "func_plat"
  model = @engine.level.models[ent.model_index]
  next unless model
  log "func_plat:"
  log "  ent.position: [#{ent.position.x}, #{ent.position.y}, #{ent.position.z}]"
  log "  model.mins:   [#{model.mins.x}, #{model.mins.y}, #{model.mins.z}]"
  log "  model.maxs:   [#{model.maxs.x}, #{model.maxs.y}, #{model.maxs.z}]"
  log "  state:        #{ent.state}"
end
log ""

# Examine doors targeted by buttons
%w[t1 t2 t9].each do |tn|
  e = @engine.entities.find { |x| x.targetname == tn }
  next unless e
  model = @engine.level.models[e.model_index] if e.model_index
  log "#{tn}: classname=#{e.classname} pos=[#{e.position.x}, #{e.position.y}, #{e.position.z}]"
  if model
    log "  mins=[#{model.mins.x}, #{model.mins.y}, #{model.mins.z}]"
    log "  maxs=[#{model.maxs.x}, #{model.maxs.y}, #{model.maxs.z}]"
  end
end
