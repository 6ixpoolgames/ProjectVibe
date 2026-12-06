# VFX: changelog

Newest first. The effect files, tools and fork have their own changelogs: `docs/vfx/CHANGELOG.md` and `tools/vfx/CHANGELOG.md`.

## Refactor candidates

Code that works but doesn't yet fit the project's goals. Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M
a day, L more.

| What | Where | Why | Size |
|---|---|---|---|
| Projectile effects outside the manager | `VfxEffectComponent` | Not in VfxManager's budgets or keyed for replays. Projectiles should go through the manager once it plays effects for entities other than pawns | M |

## 2026-12-06: one-shots on drawn pawns timed on the drawn tick

- On a client, a pawn it only draws (one that follows snapshots) is shown at `NetworkSession.render_tick`, behind the client's
  predicted tick by its lead and the interpolation delay. VfxManager measured one-shots against the predicted tick, so short ones
  on such pawns were skipped as already over or started part way through (found by the net-coder's survey for bandwidth R2).
- New `VfxManager.tick_for(source)`: the drawn tick for such a pawn, else the driver's. A cue's default start, the "already
  over" check, the elapsed time an effect starts at and the end of an undrawn one now use it, as PawnAnimator's clips do.
- Test: `vfx_selftest` plays a one-shot on a drawn pawn that is over on the predicted tick but not on the drawn one.

## 2026-12-02: graphics quality presets

- **`VfxQuality`:** the effects' graphics quality, with presets Ultra, High, Medium and Low set from the measurements (`docs/vfx/VFX_QUALITY_PROPOSAL.md`).
  - Lights: all effects, hero cues only, or none.
  - Dropped roles: none, or ambient and smoke (plus distortion at Low).
  - Glow sprites at 0.7 on Low.
  - Distance falloff and max live effects scale down.
- **`VfxManager.quality`** and **`set_quality()`**. Effects are built at the current quality. Effects built without lights are pooled apart from those with lights.
- **The runtime leaves out what a quality drops** when it builds an effect (the fork, FORK.md), honouring each layer's `keep` and `drop_below`.
- `vfx_selftest` checks the presets, the overrides and that core layers stay.

## 2026-12-02: beams drawn in their shaders

- Straight and sagging beams are placed by their vertex shaders from their two ends (the fork, FORK.md). A moving projectile's beams cost four values per change instead of a strip rebuild.
- `measure_cpu.gd`, per copy per frame:
  - Eldritch bolt: 383 to 194 µs every frame, 71 on twos.
  - Missile dart: 211 to 122 µs, 47 on twos.
- **What remains on the CPU for projectiles:** resolving their followed points, lights and the core's per-frame bookkeeping. That's A, gameplay-net's C++ port.

## 2026-12-02: pooling

- **`VfxManager.pool_per_effect`** (16): an effect that ends (finished, faded or cut) leaves the tree and waits in its file's pool. The next cue of that file reuses it instead of building one (0.4 to 2 ms saved). On reuse, its seed, frame steps, size, held state and GPU layers' placement are reset.
- The pool is freed with the manager (`_exit_tree`, or when the module is removed).
- Effects now go back to the pool rather than freeing themselves (`autofree` off; `finished` recycles them, deferred out of the update pass).

## 2026-12-02: shared materials; spawn measured cold and warm

- Copies of a GPU-driven layer share one material; their clocks are per node (the fork, FORK.md).
- **Spawning wasn't slow:** `measure_cpu.gd` had been averaging the first copy, which compiles the effect's shaders (100 to 400 ms, once a session), into every spawn. It now reports the first spawn and warm spawns apart. Warm spawns are 0.35 to 2 ms (the impact 2 ms, the dash 0.56). `VfxManager` warms up its cue set's effects when it starts, so players don't pay the first spawn.

## 2026-12-02: route B, step 4: held effects and turning layers on the GPU

- The guard and the shield keep their held clock in their shaders, and spinning seals turn in theirs (the fork, FORK.md).
- `measure_cpu.gd`, per copy per frame:
  - Guard: 49 to 19 µs.
  - Shield: 149 to 58 µs.
  - Eldritch cast: 149 to 122 µs.
- Effect files' dates are read once a second, not on every spawn: about 0.45 ms less per spawn in debug builds.
- `tools/vfx/compare_gpu.sh` renders effects on both paths and compares them pixel by pixel. The guard, shield, impact, cast, dash and telegraph all match within 4 levels.

## 2026-12-02: route B, step 3: particle bursts on the GPU clock

- Bursts that only depend on time keep their clock, emission and opacity in their shaders (the fork, FORK.md).
- `measure_cpu.gd`, per copy per frame, against the original:
  - Eldritch impact: 140 to 64 µs every frame (21 on twos).
  - Dash: 65 to 17 µs (10 on twos).
  - Missile impact: 80 to 54 µs (19 on twos).
- **Left on the CPU:**
  - Following layers, lights and beams (the bolt, the dart, the cast): A's per-frame C++ path (gameplay-net).
  - Sustained effects (guard, shield), whose held clock isn't on the GPU yet: a later B step.

## 2026-12-02: route B, step 2: layers that only depend on time run on the GPU

- Sprites and shells that don't follow anything are driven by their shaders, from a global effects clock (the fork, FORK.md). The core places them once and then skips them.
- Measured with `measure_cpu.gd`, per copy per frame:
  - Eldritch impact: 140 to 96 µs every frame, 37 to 25 µs on twos.
  - Dash: 65 to 41 µs.
  - Heavy telegraph: 39 to 22 µs.
- What's left is particle bursts' per-frame values, lights, and beams and following layers. Bursts are next for B; the rest is A's (gameplay-net, `native/src/vfx/`).

## 2026-12-02: route B, step 1: material curves on the GPU

- The owner's plan: the effects' time curves move into their shaders (B, vfx), and whatever stays on the CPU goes to C++ (A, gameplay-net, `native/src/vfx/`).
- **Step 1:** material curves are compiled into the generated shaders (the fork, FORK.md), so a layer's material update costs about 1.3 µs (three values: time, life, opacity). Before, it was 4 to 31 µs. The impact's rune ring layer went from 47 to 17 µs per redraw.
- **Next:** layer placement curves (size, rotation, opacity) and the clock itself into the shaders, so layers that only depend on time need no per-frame CPU work at all.

## 2026-12-02: effects on twos; cheaper projectiles

- **`VfxManager.frame_rate`** (12 by default): effects animate at 12 frames a second, each held until the next, for the hand-drawn look (as in Arcane). An effect redraws only on its steps, and each effect's steps are offset by its seed so they don't all land on one frame. 0 draws every frame; an effect's own `frame_rate` wins.
- **`VfxEffectComponent`:** the whole effect rides the projectile every frame, so the bolt flies smoothly. Its shape points (the tails) move only on each step. `frame_rate` -1 takes the manager's.
- **The eldritch blast's cast follows its caster,** so its seal floats at the muzzle in her facing frame through jumps and turns. It had been left where the cast started; the in-game check caught it.
- **CPU cost per effect per frame,** measured with 50 copies alive (the fork's update in GDScript; particles move on the GPU):

  | Effect | Before | Redraws batched | At 12 fps |
  |---|---|---|---|
  | Eldritch bolt (steered) | 1.65 ms | 0.41 ms | 0.15 ms |
  | Missile dart (steered) | 0.80 ms | 0.31 ms | 0.11 ms |
  | Eldritch impact (12 layers) | 0.14 ms | 0.14 ms | 0.04 ms |
  | Dash | 0.06 ms | 0.06 ms | 0.02 ms |

  The steered effects' beams were also cut to one segment each (their shape is in the material).

## 2026-12-02: code review fixes (docs/reviews/CODE_REVIEW_2026-12-02.md)

- **Rollback (fix-first #3):** `_on_rollback` read `after_rollback`'s second argument as the tick it went back to. TickDriver sends `(from_tick, to_tick)`, the tick it went back to and the last it re-ran, and sends it after the re-run. So mispredicted cues never faded, and the test passed only because it called the handler with the arguments swapped. Now cues that started after `from_tick` stand if the re-run played them again (`VfxInstance.replayed`) or the watcher finds their ability's start again, the ability's run having ended or not. The rest fade. Tag cues aren't re-checked (`VfxInstance.rechecked`): GameplayCues never sends them again. The test now calls it in TickDriver's order.
- **The clock going back** outside a rollback (a load, a match reset) seeks every cue to the new tick, as a replay seek does. Nothing called `seek_to_tick` before.
- **Restarts:** the watcher also compares its abilities' start ticks, so a restart or a corrected start that leaves `readiness_version` alone is seen.
- **The key prune** runs at most every quarter of `KEY_MEMORY_TICKS`, not every frame once there are more than 256 keys.
- **Sockets:** a pawn with a `PawnAnimator` gets its sockets from `PawnAnimator.get_socket` (made once, kept). Other sources try the socket's name, then `socket_stand_ins`, which list the humanoid profile's bones before the VRoid ones.
- **A socketed effect fades:** its attachment is freed when the effect is gone, not at once (which cut it).
- **The hero budget** is used: the local player's own combat cues go in it.
- **Warm-up** draws a frame before its viewport goes (the fork, `FORK.md`).
- **Samples:** `--record` stops with an error when it can't write the file.
- **Kept as is:** headless servers still key and count cues, so `cue_played` listeners and tests see them; nothing is drawn there.

## 2026-12-01: cue tags, the magic missile on the ranged attack

- **VfxManager listens to `GameplayCues.fired`.** `VfxCueSet.tags` (and the manager's `tag_cues`) map a cue tag to cues, played from the tag's `started_at`, salted by the rest of its key. The base set maps `cue.ability.bolt.cast` to the courier's missile cast on `palm_r`.
- **`VfxEffectComponent`:** an effect as part of a scene. Steered points (`head`, `tail`, `tail_far`) follow a projectile's path by distance, so a fast shot keeps the dart's shape (by time, the bolt's tail stretched 5 m). Impacts free themselves when their effect ends.
- **The bolt** (`abilities/bolt.tres`, gameplay-net's file, with their knowledge) flies the courier's dart and lands with her hit, replacing the yellow box.
- **The sample:** `vfx_abilities_sample -- --look=courier` draws the pawn as the courier on the real PawnAnimator; the loop adds a jump and the missile.
- **Timing:** gameplay-net moved the bolt's windup to 22 ticks, so the dart leaves on the cast clip's release marker, at the cast's flash.

## 2026-12-01: spring-bone physics for the rigged characters

- **`CharacterSpringBones`** (`assets/scripts/samples/`, kept with the samples until the pawn's animation hooks take it in) puts a `SpringBoneSimulator3D` on a rigged character, with chains for the bust and backside (jiggle), skirt, satchel, scarf tails and hair. Each kind has its own feel, and colliders sit down the body.
- **`character_physics_sample`:** sprint, dead stop, jump and roll, to see it. `--only`, `--close` and `--no-physics` give close-ups and a before/after.

## 2026-12-01: rigged characters, a shared animation library

- **The Quaternius Universal Animation Library** (CC0, 43 clips) is in `assets/3d/animations/`, with bone maps onto Godot's humanoid profile for the library and for our VRoid characters. Any clip plays on any rigged character (see that folder's README).
- **`character_retarget_sample`:** the courier and Nightshade play the shared clips side by side, the roll firing the dash's effect. Their exports are art's, in an ignored folder.
- **`vfx_abilities_sample`:** the Kenney knight plays its own clips.
- **The preview's reference figure** is the rigged courier, with real socket bones.

## 2026-12-01: effects for the base abilities

- **The base cue set** (`assets/vfx/abilities/base_ability_cues.tres`, a `VfxCueSet`) maps four abilities to effects:
  - `Dash` to its dash,
  - `Parry` to a flash plus a held guard,
  - `HeavyAttack` to a wedge telegraph,
  - `HeavySmash` to a lane telegraph.

  VfxManager loads it when `cue_sets` is empty, so every pawn with those abilities shows them with nothing set up, and warms their effects up.
- **An ability can play several cues** (an array): the parry's flash and its held guard.
- **Facing:**
  - A Pawn's root never turns; only `Visual/Model` does, smoothed between ticks. So effects that follow a pawn now ride that node.
  - Effects left in the world take the pawn's yaw, so a telegraph points where the pawn faced.
- **Duck-typed `ability_manager`,** so the watcher can be tested with stand-ins.
- **A real-pawn test:**
  - a faction pawn driven by its AI controller plays the dash, the parry flash and the held guard,
  - the guard is released when the button is,
  - the heavy attack plays its telegraph, left in the world,
  - nothing plays twice.
- **`vfx_abilities_sample`** (`assets/scenes/samples/`), a test bed: the simple pawn runs the four abilities in a loop. `-- --record <folder>` writes frames for `make_previews.py`.

## 2026-12-01: VfxManager (proposal step 3)

- **`VfxManager`,** a GameMode module, added to `project_base/game_mode/modules`. It plays cues:
  - keyed by entity, definition, start tick and salt,
  - never started on re-run ticks,
  - predicted cues a rollback took away fade out,
  - seeded from the key,
  - starting part way through when they arrive late, and seekable for replays,
  - capped by budget classes and an overall cap,
  - bound to sockets (named node, bone, or stand-in bone),
  - scaled to the body for body-wrapping effects,
  - warmed up at start.

  Ability cues need no code: the manager watches each pawn's abilities (only when its `readiness_version` moves) and plays the mapped cue from the ability's replicated `started_at`.
- **A code-made definition** is keyed by its settings, never its instance id, which differs between machines and would change keys and seeds. Two definitions made in code with the same effect had shared a key.
- **Where nothing draws,** one-shots end on the tick their effect's duration gives, so headless runs and servers don't keep them.
- **`VfxCueDefinition`, `VfxBudget`, `VfxInstance`;** tests in `tests/vfx_selftest`.
