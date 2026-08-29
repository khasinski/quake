# The QuakeC VM

`quake-rb` runs the original `progs.dat` — id's compiled QuakeC game program, shipped
inside `pak0.pak` — rather than reimplementing Quake's game logic in Ruby. Doors,
triggers, items, weapons, damage, and the monster AI all come from the same bytecode the
1996 engine executed.

The shareware `progs.dat` is version 6, CRC 5927: 20940 statements, 2091 functions,
218 entity fields (195 words per edict), 88 KB of strings, and 65 distinct builtins.

## Layout

```
lib/quake/progs/
  types.rb      opcodes, etype codes, reserved global offsets, Statement/Def/Function
  program.rb    progs.dat image: lumps, string blob, initial globals, name lookups
  edicts.rb     edict storage -- one flat Array of field words, ED_Alloc / ED_Free
  vm.rb         PR_ExecuteProgram: the 66-opcode interpreter, call stack, string table
  builtins.rb   the NetQuake builtin table (#1 makevectors .. #78 setspawnparms)
lib/quake/server/
  world.rb        world.c   -- areanode tree, SV_LinkEdict, SV_TouchLinks, SV_Move
  physics.rb      sv_phys.c -- SV_Physics, the MOVETYPE handlers, SV_RunThink, SV_Impact
  monster_move.rb sv_move.c -- SV_movestep, SV_StepDirection, SV_NewChaseDir, SV_CheckBottom
  client_move.rb  sv_user.c -- SV_ClientThink: player input to client-edict velocity
  server.rb       sv_main.c -- SV_SpawnServer, ED_LoadFromFile, clients, the builtin host
  services.rb     the boundary between the server and this engine's sound/particles/console
```

`Quake::Server::Server` owns everything: it loads the program, allocates the edicts,
spawns a map through the QuakeC spawn functions, and steps the world. Everything the
server needs from the outside — a sound, a particle burst, a console line, a level change
— goes through a `Services` object, which is a working no-op by default and can be
subclassed by the engine.

## Representation

The C engine reinterprets the same four bytes as float, int, entity, string or pointer.
Ruby has no such union, so a few deliberate choices make the port work:

- **Globals** are one Ruby `Array` holding a `Float` or an `Integer` per word. Each word's
  initial type comes from the type the compiler recorded in the globaldef lump; untyped
  words are function locals and temporaries, which QuakeC always writes before reading.
- **Entity fields** live in a single flat `Array` shared by every edict, with edict *N*
  owning the slice at `N * entityfields`. This is exactly the C layout, which is what lets
  `OP_ADDRESS` hand QuakeC a plain integer pointer.
- **An `entity` value is the edict index**, not a byte offset from `sv.edicts`. Nothing in
  the QuakeC program does arithmetic on entity values, so the encoding is free; index 0 is
  still the world, so `OP_NOT_ENT` ("is world") is unchanged.
- **A pointer is a byte offset** into the field array, as in the original, and is
  bounds- and alignment-checked before every `OP_STOREP_*`. The C engine checks nothing
  here; an out of range pointer write is one of Quake's classic crashes.
- **A string** is a byte offset into the immutable strings lump when `>= 0`, and
  `-index - 1` into a runtime string table when negative, matching the behavior the C
  VM needs from `PR_SetString` without depending on process pointer values.

Faithfulness is the point, so id's bugs are ported too, each with a comment: the `215`
that should be `225` in `SV_NewChaseDir`'s diagonal table, `SV_CheckWaterTransition`
assigning `contents` to `waterlevel`, the unnormalised crease vector in `SV_FlyMove`,
`OP_NE_S` returning a raw `strcmp` sign, and `OP_DONE` copying three words.

## Running it

The headless runner spawns a map through `progs.dat` and steps the server with no window,
renderer or sound:

```sh
bundle exec ruby -Ilib bin/quake-progs e1m1 --frames 300
```

```
spawned e1m1: 164 edicts, 33 inhibited, 101 models, 104 sounds (0.08 s)
total_monsters=23 total_secrets=6
runner entered the game
ran 300 frames in 1.87 s (160.5 frames/s, 6.23 ms/frame), sv.time=16.20
164 live edicts after simulation
```

Options: `--frames N`, `--dt SECONDS`, `--skill N`, `--deathmatch`, `--no-client`,
`--list REGEXP`, `--trace` (print every statement executed), `--basedir DIR`.

That run is the real game: worldspawn precaches its 101 models and 104 sounds, 33
entities are inhibited by the skill flags, 23 monsters drop to the floor and start their
stand and walk animations, and a soldier that gets line of sight on the player opens fire
and kills him.

## Speed

On a tight QuakeC loop the interpreter sustains roughly 4.3M statements per second
without YJIT, but a whole server frame is a different matter. On this machine, e1m3
over 400 frames with 286 live edicts measured:

| | ms per frame | server frames/s |
|---|---|---|
| plain Ruby | 13.03 | 76.8 |
| `ruby --yjit` | 3.55 | 281.4 |

Quake's server runs at 72 Hz, a 13.9 ms budget, so the QuakeC side fits that server
budget here even without YJIT. Numbers move with the Ruby build and the machine, so
re-measure locally with the runner rather than trusting these.

Profiling puts the remaining cost in the interpreter loop and in `Physics::HullTrace`,
which allocates a `Math::Vec3` per plane test. Moving the trace path onto plain float
triples is the obvious next win, and it would speed up the legacy renderer path too.

## What is not there yet

- **Netcode.** `sound`, `particle`, `lightstyle` and the `Write*` builtins reach the
  renderer and mixer directly instead of a client. `checkclient` does run the real PVS
  test, so monster sight is correct.
- **Savegames.** `DEF_SAVEGLOBAL` is parsed but nothing writes a `.sav` yet.
- **Rotating brush models.** NetQuake does not have them; `SetMinMaxSize`'s
  rotation path is dead code in the original too.
- **Demo playback**, which needs the protocol layer the messaging builtins would feed.
