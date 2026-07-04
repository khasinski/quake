# Renderer audit: Ruby GL renderer vs C references

Comparison of `lib/quake/renderer/*` (plus `camera.rb`, `window.rb`, `palette.rb` and the
render path in `game/engine.rb`) against the reference C implementations, primarily
TyrQuake (`ref/tyrquake/common/`), secondarily original id GLQuake (`ref/id-quake/WinQuake/`).

Audit date: 2026-07-03. Line numbers reflect the tree at commit `dc44bc8`.

Legend: **CRITICAL** = wrong image everywhere / core math wrong · **MODERATE** = clearly
visible in normal play · **MINOR** = edge case, cosmetic, or perf-only.

---

## 1. Projection / camera / global GL state

### 1.1 CRITICAL — FOV: horizontal fov passed as vertical fovy

- Ruby: `camera.rb:63-67` calls `GLU.Perspective(@fov, aspect, ...)` with `@fov = 90`
  used directly as the **vertical** FOV. There is no fov_x→fov_y conversion anywhere.
- C: `screen.c:544` (`CalcFov`) converts the horizontal `fov` cvar to a vertical FOV
  (`fov_y = 2*atan(height / (width/tan(fov_x/2)))`), and `gl_rmain.c:1315` passes
  `r_refdef.fov_y` to `MYgluPerspective(fov_y, aspect, 4, 6144)`.
- Effect: at 16:9, vertical FOV is 90° instead of ~58.7°, i.e. ~121° horizontal instead
  of 90°. The whole image is zoomed out / fisheye, and worsens as the window gets wider.
- Fix: `fov_y = 2*atan(tan(deg2rad(fov)/2) / aspect)` before calling `GLU.Perspective`.

### 1.2 MODERATE — modelview roll/pitch rotation order swapped

- Ruby: `camera.rb:79-81` rotates pitch (Y) then roll (X) then yaw (Z).
- C: `gl_rmain.c:1331-1333` rotates roll (X), pitch (Y), yaw (Z) — i.e. the roll and
  pitch calls are transposed relative to Ruby.
- Effect: wrong composite orientation whenever roll and pitch are both non-zero. Most
  visible on the 80° death roll (`view.c:765`) combined with any pitch; subtle during
  strafe roll + look up/down.

### 1.3 MINOR — no backface culling at all

- Ruby: `window.rb:47` enables only `DEPTH_TEST`; `GL_CULL_FACE` appears nowhere.
- C: `gl_rmain.c:1322-1345` — `glCullFace(GL_FRONT)` + `glEnable(GL_CULL_FACE)`
  (front-face because of the Quake axis flip).
- Effect: correctness rescued by the depth buffer, but every triangle is rasterized
  from both sides (overdraw), and single-sided geometry shows interior faces.

### 1.4 MINOR — far plane 4096 vs 6144, global depth func GL_LESS vs GL_LEQUAL

- Ruby: `camera.rb:16` `far: 4096.0`; no global `DepthFunc` (default `GL_LESS`),
  flipped to `LEQUAL` only locally for lightmap passes (`gl_textured.rb:134`).
- C: far plane 6144 (`gl_rmain.c:1315`, TyrQuake; id GLQuake used 4096) and global
  `glDepthFunc(GL_LEQUAL)` (`gl_rmain.c:1414`).
- Effect: large vistas clip ~2048 units nearer than TyrQuake; coplanar re-draws risk
  z-fighting under `LESS` (currently worked around locally).

### 1.5 MINOR — texture upload: no power-of-two resample, GL3 GenerateMipmap on a GL2 path

- Ruby: `gl_texture_manager.rb:68-75` uploads NPOT dimensions verbatim and relies on
  `GL.GenerateMipmap` (a GL3 entry point); same in `gl_alias_model.rb:405-409`.
- C: `gl_textures.c:175-213` resamples to power-of-two and builds mip levels manually.
- Effect: works on typical macOS GL2.1 drivers; on contexts without
  `ARB_texture_non_power_of_two` or `glGenerateMipmap`, textures sample white/black.

### Verified correct in this area

Quake axis-flip rotations (`Rotatef(-90,X)`, `Rotatef(90,Z)`), near plane 4.0, palette
expansion (no gamma, alpha handled per-texture), render order (world → brush → alias →
projectiles → beams → particles → viewmodel → polyblend → HUD), view bob
(`cl_bob 0.02` / cycle 0.6 / up 0.5 with the exact `V_CalcBob` formula), view roll
(`side*value/speed`, dead roll 80), damage kick (`v_kickroll/pitch 0.6`, 0.5 s decay),
punchangle, idle sway, pitch drift, eye height 22 + 1/32 nudge, `V_BoundOffsets`.

---

## 2. World / brush models / lightmaps

### 2.1 MODERATE — dynamic lights never touch world/brush lightmaps

- Ruby: `gl_lightmap.rb:268-298` sums only static samples × lightstyle values; there is
  no `R_AddDynamicLights` / `R_MarkLights` equivalent. `engine.rb` builds
  `@dynamic_lights` but consumes them only for alias-model shading
  (`engine.rb:3335-3349`).
- C: `gl_rsurf.c:83-139` (`R_AddDynamicLights`, `(rad-dist)*256` per luxel),
  `r_light.c:73-134` (`R_MarkLights`), `gl_rsurf.c:888-896` (submodel marking).
- Effect: muzzle flashes, rockets, and explosions do not light up walls/floors/doors.
  Rooms stay statically lit during firefights — one of the most missed Quake effects.

### 2.2 MODERATE — lightmap texcoords shifted by half a luxel

- Ruby: `gl_lightmap.rb:141-146` reduces to `(raw_s - texmins + 16*light_s + 16)/2048`
  — the half-luxel centering is applied twice (`+8.0` in `ls`, plus `+0.5` texel in
  atlas space).
- C: `gl_rsurf.c:1213-1223` — `s -= texturemins; s += light_s*16; s += 8; s /= 2048`,
  i.e. `+8`, once.
- Effect: lighting misregistered ~0.5 luxel (≈8 world units) from geometry on every
  lit surface; also affects brush models (shared helper).

### 2.3 MINOR — brush-model pitch rotates the wrong way

- Ruby: `gl_brush_model.rb:38-42` applies `Rotatef(-angles.x, 0,1,0)` with no
  compensating negation.
- C: `gl_rmain.c:878` negates pitch first (`angles_bug[PITCH] = -angles[PITCH]`, the
  famous "stupid quake bug" compensation) before `R_RotateForEntity`, netting `+pitch`.
- Effect: any pitched brush entity rotates inverted, and becomes inconsistent with the
  Ruby back-face `modelorg` math (which matches C's un-negated `AngleVectors`). Rare in
  stock maps (brush ents are almost always yaw-only).

### 2.4 MINOR — faces without light samples render fullbright instead of black

- Ruby: `gl_lightmap.rb:110` skips faces with `light_offset < 0`; they keep the pass-1
  REPLACE diffuse → fullbright.
- C: `gl_rsurf.c:168-186` leaves `blocklights = 0` → stored as 255 → surface renders dark.

### 2.5 MINOR — no frustum culling, no recursive front-to-back world traversal

- Ruby: world surfaces come as a flat PVS marksurface set (`gl_textured.rb:65-90`);
  brush ents have no bounds test (`gl_brush_model.rb:29-48`). `Plane#signbits` exists
  but is unused.
- C: `R_CullBox` on nodes (`gl_rsurf.c:967`) and brush models (`gl_rmain.c:855`);
  `R_RecursiveWorldNode` gives front-to-back order and world back-face rejection
  (`gl_rsurf.c:953-1042`).
- Effect: perf only (overdraw); image correct via depth buffer.

### Verified correct in this area

Lightstyle scaling (`(char-'a')*22`, default 256, `(time*10)` frame), lightmap
bound/invert/shift (`255 - (sum>>7).clamp`), 128×128 atlas + first-fit AllocBlock,
`smax/tmax = (extent>>4)+1`, texture animation chains incl. alternate anims and entity
frame, brush back-face test (`SURF_PLANEBACK` + `BACKFACE_EPSILON`), brush `modelorg`
transform, s/t texinfo math, PVS decompression and solid-leaf fallback. The two-pass
lightmap blend (light stored in alpha, `REPLACE` + `SRC_ALPHA/ONE_MINUS_SRC_ALPHA`) is
mathematically equivalent to C's `GL_ZERO/GL_ONE_MINUS_SRC_COLOR` multiply — but only
because lightmap RGB is guaranteed zero; fragile invariant, deserves a comment.

---

## 3. Textures / world surface routing

### 3.1 MODERATE — fence textures (`{` prefix) not transparent

- Ruby: `gl_texture_manager.rb:61` uploads all world miptex with
  `transparent_index: nil`; `gl_textured.rb:186-192` special-cases `sky*`, `*`,
  `trigger`, `clip` but not `{`.
- C: `qpic.c:164` + `gl_textures.c:257` upload `{` textures with palette index 255 as
  alpha-0.
- Effect: grates, ladders, and other masked textures render with opaque backgrounds.

---

## 4. Alias models (monsters, items, viewmodel)

### 4.1 MODERATE — shading dot table re-derived incorrectly (models too dark on back-facing normals)

- Ruby: `gl_alias_model.rb:274-286` computes `1 + dot(normal, shadevector)/√2` live.
- C: `gl_rmain.c:292-296,510` uses the precomputed `anorm_dots.h` table
  (`r_avertexnormal_dots[16][256]`). Numerical comparison of all 16×162 entries: 1252
  of 2592 differ (max error 0.693). The table equals `1+dot` only for `dot ≥ 0`; for
  `dot < 0` it uses `1 + 0.3·dot` (floor ≈ 0.70) instead of `1 + dot` (floor 0).
- Effect: every model surface facing away from the shade azimuth is much darker /
  higher contrast than GLQuake — affects roughly half the normals on every monster,
  item, and weapon.
- Fix: embed `anorm_dots.h`, or apply the 0.3 negative-dot scale.

### 4.2 MODERATE — R_LightPoint trace only 2048 units down instead of 8194

- Ruby: `engine.rb:3356` `finish = point - Vec3(0,0,2048)`.
- C: `r_light.c:279` `end[2] = point[2] - (8192+2)`.
- Effect: entities more than 2048 units above the nearest floor sample nothing and go
  black. Also feeds the viewmodel base light.

### 4.3 MODERATE — no `syncbase`: identical models animate in lockstep

- Ruby: frame-group timing (`gl_alias_model.rb:195-204`) and skin-group timing
  (`:213-220`) use raw game time with no per-entity phase.
- C: `gl_rmain.c:609,640` use `cl.time + currententity->syncbase` (random per-entity
  phase).
- Effect: all torches/flames flicker in perfect unison — noticeable "clone" look.

### 4.4 MODERATE — frame-group intervals treated as uniform

- Ruby: `gl_alias_model.rb:200-202` uses `intervals.first` and
  `(time/interval) % count`.
- C (TyrQuake): `Mod_FindInterval` (`r_model.c:27-44`) treats intervals as cumulative
  timestamps — pose durations may be non-uniform.
- Effect: any framegroup with unequal intervals paces wrongly. (id GLQuake has the
  same simplification, so this matches the secondary reference but not the primary.)

### 4.5 MODERATE — player skin translation and min-light clamp implemented but never wired

- Ruby: `gl_alias_model.rb:229-240,258-260,418-440` support `client_index:` /
  `player_colors:` (shirt/pants translation, min-8 light clamp), but the entity loop
  (`engine.rb:323-334`) never passes them.
- C: always active for player entities (`gl_rmain.c:801-808,884-901`).
- Effect: MP players lose colored skins and can go fully black in shadow.

### 4.6 MINOR — remaining gaps

- Viewmodel gating misses `chase_active`/`envmap` (Ruby covers health ≤ 0 and
  invisibility; `engine.rb:439-455` vs `gl_rmain.c:1032-1058`).
- `r_fullbright` cvar branch absent (`gl_rmain.c:511-512`).
- Skin-group selection hardcodes `(time*10) & 3` (matches id GLQuake, not TyrQuake's
  interval-aware `Mod_FindInterval`).
- `r_shadows` (`GL_AliasDrawShadow`) not ported (default-off cvar).
- Optional `scale:` render param multiplies the already-baked `scale_origin` offset
  (`gl_alias_model.rb:370`) — wrong if ever used with `scale != 1`; inert today.
- Translated player skins uploaded without mipmaps (`:436-437`) unlike base skins.

### Verified correct in this area

Onseam texcoord handling (`s += skinwidth/2` for back-facing, `(s+0.5)/w`), eyes.mdl
double-scale + `z-30`, scale/scale_origin baking, transform order (pitch negation done
caller-side — fragile but net-correct), viewmodel `DepthRange(0, 0.3)`, viewmodel
forward bob `bob*0.4`, `ShadeModel(SMOOTH)` + `MODULATE` state discipline, flame/torch
fullbright hack, dynamic-light contribution to model ambient (`engine.rb:3339-3347` ==
`R_AliasCalcLight`), invalid-frame clamp to 0.

---

## 5. Particles

### 5.1 MODERATE — depth mask not disabled while drawing particles

- Ruby: `gl_particles.rb:83-104` enables blend but never touches the depth mask.
- C: `r_part.c:762` `glDepthMask(GL_FALSE)` before the draw loop, restored at `:815`.
- Effect: particles write depth; overlapping blended particles occlude each other and
  punch holes into later geometry — hard edges/flicker on every explosion and trail.

### 5.2 MINOR — remaining gaps

- `GL_ALPHA_TEST` not saved/disabled around the draw (`r_part.c:756-758,817-818`) —
  state-dependent hard edges.
- Gravity hardcoded 800 (`gl_particles.rb:11`) instead of `sv_gravity` — diverges only
  on low-grav maps/mods.
- Ramp-expired particles removed one frame earlier than C (`die = -1` draws one last
  frame in C). Negligible.

### Verified correct in this area

Everything else, verified in detail: ramp tables (incl. ramp3 zero-padding), all
pt_* physics (incl. the pt_blob2 xy-only damping quirk), dvel/grav/ramp rates,
explosion (1024, ±16/±256, odd/even split), lava splash, teleport splash (incl. the
i/j/k vs j/i/k axis-mismatch quirk), all 7 rocket-trail types (incl. tracer
pre/post-increment ordering), R_RunParticleEffect (`color & ~7`, count 1024 →
explosion), blob explosion, entity particles (162 anorms, forward*16), billboard math
(`vup/vright * 1.5`), distance scale (`1 + dist*0.004`), 8×8 dot texture with
transpose, blend mode and filters.

---

## 6. Water / sky / warp

### 6.1 MINOR — sky alpha-layer transparent texels get a flat wrong-layer color

- Ruby: `gl_sky.rb:127-151` fills transparent texels of the alpha (cloud) layer with
  the average RGB of the *solid* layer.
- C (TyrQuake): `qpic.c:153-166` + `QPic32_AlphaFix` bleed each transparent texel from
  its non-transparent 8-neighbours in the same layer (id GLQuake leaves them black).
- Effect: subtle colored fringe on cloud silhouettes under GL_LINEAR filtering.

### 6.2 Doc nit

- `gl_sky.rb:9-11` class comment says left=solid/right=alpha; the code (correctly, per
  `gl_warp.c:412,424`) does the opposite. Comment is inverted, code is right.

### Verified correct in this area

Subdivision (SUBDIVIDE 128 == the `gl_subdivide_size` cvar default; the C comment
saying "64" is itself wrong), midpoint snap + `<8` rejects, polygon split, turbsin
values, full warp formula (`s = os + turbsin[(ot*0.125+t)*TURBSCALE & 255]; s /= 64`),
TURBSCALE, water alpha blend state, sky scroll speeds (8/16 with `& ~127` wrap), sky
direction math (`dz*3`, `6*63/len`, `/128`), two-pass solid+alpha sky blending.
Multitexture paths and skyboxes are absent by design (two-pass fallback is valid).

---

## 7. HUD / status bar / view blends

### 7.1 MODERATE — HUD stretched to window width instead of centered 320px

- Ruby: `gl_hud.rb:67-77` `Ortho(0,320,0,200)` over the full viewport — everything
  scales/stretches with the window.
- C: `GL_Set2D` uses native pixels (`gl_draw.c:888-895`); sbar drawn 1:1 centered via
  `(vid.width-320)>>1` (`sbar.c:284-293`) with `Draw_TileClear` side fill.
- Effect: distorted HUD aspect on non-4:3 windows. Arguably an intentional
  "virtual 320×200" choice, but it is not what the reference does.

### 7.2 Missing features (MINOR–MODERATE)

- Crosshair (`screen.c:1395-1400`) — absent.
- Intermission/finale overlays (`Sbar_IntermissionOverlay`, `sbar.c:1193-1248`) —
  no end-of-level stats screen.
- Solo scoreboard text (`Sbar_SoloScoreboard`, `sbar.c:491-517`) — death/scores view
  shows a blank bar instead of monsters/secrets/time.
- `viewsize`/`sb_lines` not honored (`screen.c:600-605`) — HUD can't be shrunk/hidden.
- Multiplayer frags / deathmatch overlays — absent (out of scope for SP).
- Console background, menus, centerprint, `Draw_TileClear` — absent.

### 7.3 Cosmetic nits

- Small ibar ammo digits 4px left of reference (missing the `+4` from
  `Sbar_DrawCharacter`, `sbar.c:318-327` vs `gl_hud.rb:187`).
- HUD pics use NEAREST filtering (C: charset NEAREST, sbar pics LINEAR).
- Charset remap makes genuine index-255 pixels transparent too (`gl_hud.rb:381-383`).
- Weapon flash gated on `gettime > 0`, suppressing C's brief start-of-map flash.

### Verified correct in this area

All cshift colors/percents (contents, quad/suit/ring/pent, bonus, damage incl.
armor-dependent color and `count = blood*0.5+armor*0.5` min 10 clamp 150), the exact
`V_CalcBlend` accumulation, layer order, decay rates (bonus 100/s, damage 150/s), pain
face timer 0.2 s, polyblend quad state, `Sbar_DrawNum` (24px digits, right-justify,
red numbers, 666-invuln), all element X positions (armor 24, face 112, health 136,
ammo 224/248, weapons i*24, items 192+16i, sigils 288+8i), face bucketing and powerup
face precedence, weapon flash cycle, QPic parsing and index-255 pic transparency.

---

## Suggested fix priority

1. **FOV conversion** (1.1) — single biggest always-on visual defect.
2. **anorm_dots shading table** (4.1) — every model shaded wrong.
3. **Particle depth mask** (5.1) — every explosion/trail artifacts.
4. **Dynamic lights on lightmaps** (2.1) — biggest missing "feel" feature.
5. **Fence-texture transparency** (3.1).
6. **Half-luxel lightmap shift** (2.2) and **LightPoint 8194 trace** (4.2).
7. **Roll/pitch order** (1.2), **syncbase** (4.3), **frame-group intervals** (4.4).
8. Fidelity/perf batch: `GL_CULL_FACE`, far 6144, global `LEQUAL`, HUD centering,
   brush pitch sign, no-samples-face black, crosshair + intermission overlays.

---

## Fix status (2026-07-03)

All findings above were addressed the same day. Verified by the full test suite
and headless screenshots (`bin/quake-debug`, `debug/shots/audit_*.png`).

**Fixed:**

- 1.1 FOV — `Camera#fov_y` converts horizontal fov via the `CalcFov` formula.
- 1.2 roll/pitch order — `camera.rb` now rotates roll, pitch, yaw like `R_SetupGL`.
- 1.3 backface culling — `CullFace(GL_FRONT)` + per-frame `Enable(CULL_FACE)`
  in the 3D pass, disabled for 2D. NOTE: alias triangles keep the original
  MDL winding — `BuildTris` emits strip vertices in stored order, so the
  visible side is GL-back-facing just like world polys. (An earlier fix
  wrongly reversed the winding based on a misread of `gl_mesh.c`'s m1/m2
  continuation variables, which rendered every alias model inside-out —
  dark, wrong silhouette; corrected 2026-07-04 after a side-by-side
  screenshot comparison against `tyr-glquake`.)
- 1.4 far plane 6144 and global `DepthFunc(GL_LEQUAL)` (local LEQUAL/LESS
  flips in the lightmap passes removed).
- 2.1 dynamic lights — `GLLightmap#update` takes `dynamic_lights:`; ports of
  `R_MarkLights` (BSP-tree face marking) and `R_AddDynamicLights`
  ((rad-dist)*256 per luxel), with previously-lit faces re-baked back.
- 2.2 half-luxel shift — the `+8` centering is applied once.
- 2.3 brush pitch — net `+pitch` ("stupid quake bug" compensation).
- 2.4 no-samples faces — get an all-zero lightmap (black) when the map has a
  lighting lump.
- 2.5 frustum culling — `Camera#frustum_planes` (`R_SetFrustum`,
  Rodrigues-rotated view planes) + `R_CullBox` p-vertex test for brush
  entities. World stays PVS-only (cached per leaf; perf-neutral in Ruby).
- 3.1 fence textures — `{` miptex upload with index-255 alpha; drawn with
  `GL_ALPHA_TEST` (`GREATER, 0.666`, Quakespasm `SURF_DRAWFENCE` semantics);
  fences skip the lightmap multiply pass. Note TyrQuake itself has no fence
  support — this follows Quakespasm.
- 4.1 anorm_dots — exact table imported as `renderer/anorm_dots.rb`
  (generated from `anorm_dots.h`; the live formula was wrong for dot < 0).
- 4.2 LightPoint trace — 8194 units.
- 4.3 syncbase — per-entity random phase for `ST_RAND` models
  (`Engine#entity_sync_base`).
- 4.4/skin groups — `Mod_FindInterval` cumulative-interval lookup for frame
  groups and skin groups.
- 5.1/5.2 particles — `glDepthMask(FALSE)` around the draw; alpha test
  disabled (nothing else in the codebase enables it, so no save/restore).
- 6.1 sky — faithful `QPic32_AlphaFix` neighbour bleed; 6.2 comment fixed.
- 7.1 HUD — aspect-correct virtual width (height 200), 320px sbar centered
  via `sbar_x` like `(vid.width-320)>>1`.
- 7.2 — crosshair (`+` at view center), solo scoreboard text
  (monsters/secrets/time/level name), intermission overlay
  (`gfx/complete.lmp`, `gfx/inter.lmp` from the pak + big numbers), all wired
  through `Engine#hud_stats`.
- 7.3 — ammo-digit `+4`, sbar pics LINEAR (charset stays NEAREST), charset
  transparency via index 0 without the 255 remap, weapon-flash gate removed.
- Bonus: vertical weapon bob (`view->origin[2] += bob`) added to the
  viewmodel origin (finding 4 note 13 in the alias section).

**Not applicable / intentionally left:**

- 1.5 NPOT upload + `GL.GenerateMipmap` — left as-is; works on the target
  macOS GL 2.1 stack. Revisit only if porting to stricter drivers.
- 4.5 player skin translation wiring — single-player port, no other-player
  entities exist to translate; renderer support remains available.
- Viewmodel `chase_active`/`envmap` gates, `r_fullbright`, `r_shadows`,
  `viewsize`/`sb_lines` — the corresponding features/cvar system don't exist
  in this port.
- Multiplayer frag overlays, console/menu drawing, multitexture paths,
  skybox — out of scope by design (unchanged from the audit's assessment).
- World recursive front-to-back traversal — intentionally not ported; PVS +
  depth buffer keep the image correct, and the per-leaf cache is faster in
  Ruby than re-walking the tree each frame.

---

## Follow-up fixes (2026-07-04)

Issues found after playtesting the audit fixes:

- **Viewmodel pitch sign** — the gun did not pitch with the view (huge gun
  when looking down, gone when looking up). `CalcGunAngle` sets viewent
  pitch to `-viewpitch` and `R_RotateForEntity` negates it again, so the
  renderer must receive `+viewpitch`; `gl_viewmodel.rb` passed the opposite
  sign. The old wide (buggy) FOV had masked it.
- **Hor+ FOV (fov_adapt)** — pure `CalcFov` (Vert-) crops the vertical view
  on 16:9 and pushes the gun below the frame. Like Quakespasm's default
  `fov_adapt`, `fov 90` is now the 4:3 horizontal FOV: `fov_y` stays at its
  4:3 value (~74°) and the horizontal FOV widens with aspect.
- **Double weapon bob** — the camera position already carries the vertical
  bob (they cancel in C); the extra `+bob` on the gun origin was removed.
- **viewsize / sb_lines** — `+`/`-` adjust viewsize 100–120 (100 = sbar +
  inventory bar, 110 = sbar only [default], 120 = no bar). Sub-100 sizes
  (shrunk 3D viewport) are not supported.
- **EF_BRIGHTFIELD nil bug (pre-existing, big perf hit)** — `nil & 1` is
  `false` in Ruby and `false != 0` is true, so every entity without an
  `effects` key spawned 162 brightfield particles per frame (the stray
  yellow dots; the 2048-slot particle pool ran permanently full).
- **Performance** — 16.5 → ~34 fps headless at 640×360 on e1m1 (~38 with
  `--yjit`); baseline HEAD measured the same 16.5, so the audit fixes had
  cost nothing. Wins: the brightfield fix, precomputed per-pose alias
  meshes (texcoords/positions/winding baked once), cached lightmap UVs in
  the world/brush light passes, and a memoized `R_LightPoint`
  (invalidated when lightstyle values change).
- **Pitch drift with mouse look (pre-existing)** — the view auto-centered
  while running forward. With +mlook Quake calls `V_StopPitchDrift` every
  frame (in_win.c) and the `laststop == cl.time` guard keeps drift off;
  mouse look is always active in this port, so `sync_camera` now does the
  same.
- **Platform riders crushed (pre-existing)** — `platform_blocked` ran
  right after the plat moved but with the player's pre-carry position, so
  a rider registered as blocking every frame (1 dmg + direction reversal).
  Riders standing on top (vs the plat's pre-move position) are now exempt,
  matching SV_PushMove semantics; a player genuinely under a descending
  plat still takes crush damage.

---

## Gameplay audit round 2 (2026-07-04)

A second audit pass compared the game logic against the QuakeC sources
(`ref/id-quake/qw-qc/*.qc`) and NQ server code (`sv_user.c`, `sv_phys.c`).
Numeric fidelity was already high (all weapon damage/spread/cooldowns,
armor ratios, pickup amounts/caps, brush-entity defaults matched exactly).
Fixed findings:

- **Items deleted at spawn (pre-existing, critical)** — `droptofloor`
  traced the player hull (bottom −24) from the item origin, starting
  embedded in the floor → `all_solid` → every item removed 0.2 s after
  map load as "bonus item fell out of level". Pickups never worked in
  live play. `trace_entity_floor` now applies `SV_ClipMoveToEntity`'s
  hull-alignment offset (`clip_mins − ent.mins`).
- **trigger_hurt disabled for minutes (pre-existing, high)** — hurt_touch
  stored an absolute re-arm time where the cooldown code expects a
  duration, so lava/slime hurt roughly once per level. Now re-arms after
  1 s like the QC.
- **SP spawn selection** — `SelectSpawnPoint` semantics: deathmatch spots
  only in deathmatch, `info_player_start2` on episode return, else
  `info_player_start` (spawns were randomized in single player).
- **Movement physics** — edge-friction probe is a point trace (hull 0 via
  a `Mod_MakeHull0` port) instead of the player box; full `SV_FlyMove`
  (5-plane accumulation, crease slide via cross product) replaces the
  simplified 3-iteration clip, and the post-step forward move slides too;
  jump is additive (+270); the QW-only `vz>180` airborne gate removed;
  1/3-pitch wishspeed scaling; **water jump** implemented (CheckWaterJump
  + SV_WaterJump — climbing out of water works now).
- **On-screen text** — console-notify lines (4 lines, 3 s,
  Con_DrawNotify) and centerprint (2 s, centered at 35%) rendering; QC
  pickup sprints ("You got the nailgun", "You receive 25 health",
  backpack itemization) and powerup wearing-off warnings wired through.
- **Items** — FL_ITEM +15 unit x/y touch-box expansion (SV_LinkEdict).
- **Weapons/projectiles** — traces no longer collide with SOLID_TRIGGER
  pickups (rockets exploded on backpacks, nails were absorbed); grenades
  reflect off bbox entities (backoff 1.5, approximated face normal); the
  `rj` rocket-jump modifier applies to self-damage momentum.
- **Brush entities** — buttons fire on brush contact instead of a 64-unit
  sphere around the center. The contact box is expanded by 40 units (not
  the pure 16-unit player half-width): this port's wall collision holds
  the player slightly off flush surfaces and a strict window made
  wall-mounted buttons (e.g. the e1m1 elevator call button) unreliable.
  `wait -1` buttons pop back out immediately (faithful QC `button_wait`
  quirk); `trigger_push` also pushes grenades.
- **Vertical doors as elevators** — Quake's rising elevators (e.g. e1m1's
  t1 column) are vertical `func_door`s, but rider carrying only covered
  `func_plat`, so riding up dealt blocked damage (2/frame) and reversed
  the lift. Doors moving vertically now join the rider snap and the
  riders-on-top blocked exemption (SV_PushMove carries riders for every
  pusher).
- **Rider snap embedded the player (pre-existing)** — `snap_to_platform`
  set the player *origin* to the surface (+0.5), sinking the 24-unit-deep
  hull into the lift (camera rode 24 too low, `on_ground` stayed false,
  and the on-top windows had to compensate). The snap now places the
  origin 24 above the surface and all on-top windows use origin
  semantics; riders stay grounded with correct eye height.
- **Fire on Ctrl + muzzle flash** — Ctrl (Quake's classic `+attack`
  default) now fires alongside LMB; note macOS SDL can translate
  Ctrl+click into a right click, which made "Ctrl to fire" appear dead.
  Firing also spawns the `CL_MuzzleFlash` dynamic light (radius
  200 + rand·32, 0.1 s, 18 units ahead), which visibly lights the world
  thanks to the round-1 dynamic lightmaps.
- **Viewmodel pitch wobble** — the viewsize weapon fudge (+2 for
  viewsize 100) is applied along the view's up axis instead of world Z.
  The literal C world-Z offset makes the gun swing down/shrink as the
  view pitches (measured: our gun tip dropped 38 px from level to
  pitch 80 at 640×480, fully explained by the world-Z fudge model),
  while side-by-side captures of `tyr-glquake` show its gun nearly
  view-locked (~20 px over a larger pitch range, transient gun-lag from
  `CalcGunAngle` not implemented here). With the view-up fudge the gun
  tip is pixel-identical at pitch 0 and 80.

Noted, intentionally left: monsters take no trigger_hurt damage (monsters
are QW-style spawn stubs), `SV_CheckStuck` frame-level unstick and the
`SV_RecursiveHullCheck` solid-recovery loop (rare degenerate cases),
teleporter re-fire window clock unification (latent only), item respawn
in SP (correct for the QW reference this port follows).
