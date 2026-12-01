<!-- Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md. -->

# VFX

Plays visual effects for gameplay moments on the machines that draw, the same on every machine and in every replay. Gameplay says what happened (an ability started, a hit landed); this system decides how it looks. That's Unreal's GameplayCue pattern.

**Status:** partly built, tier 0. Cues from abilities work with no code. Not built yet:
- cues from status effects,
- the cue section in snapshots for server-only facts such as hits (gameplay-net's part),
- cue tags,
- a millisecond budget alongside the count caps.

The design is in [docs/vfx/VFX_PROPOSAL.md](../../../docs/vfx/VFX_PROPOSAL.md), and the rules for making effects in [docs/vfx/VFX_STANDARDS.md](../../../docs/vfx/VFX_STANDARDS.md).

## Pieces

| Class | What it is |
|---|---|
| `VfxManager` | A GameMode module (`GameMode.get_module(VfxManager)`). Plays cues, keys them, handles rollback and replay seeking, keeps the budgets, binds sockets, warms effects up, and watches abilities for their cues. |
| `VfxCueDefinition` | A resource describing what one cue looks like: the effect file, the socket, the budget class, held or one-shot, whether it follows the pawn, whether it wraps the body, and an offset. |
| `VfxBudget` | A budget class: the most live at once, the furthest distance drawn, what gives when it's full, and a priority. |
| `VfxInstance` | One cue playing: its key, tick, seed and effect node. |
| `VfxCueSet` | Which ability (by name) and which cue tag (`GameplayCues`) plays which cues. |
| `VfxEffectComponent` | An effect that's part of a scene, such as a projectile's look (its points steered along the flight) or its impact. |

The effects themselves are drawn by the forked maneki-vfx runtime (`addons/maneki_vfx/`). Effect files live in `assets/vfx/`, and the tools for making and previewing them in `tools/vfx/`.

## Recipes

**An ability with an effect, no code:** make a `VfxCueDefinition`. Set its effect (say `courier_missile_cast.vfx.json`) and its socket (`palm_r`). Add it to the VfxManager's `ability_cues` under the ability's name. Whenever that ability starts, on any machine, the cue plays from the tick it started. A held cue (`held` on, for an effect with a sustain loop, such as a shield) is released when the ability's run ends.

**The base abilities:** `assets/vfx/abilities/base_ability_cues.tres` gives every pawn's `Dash`, `Parry` (a flash plus a held guard), `HeavyAttack` and `HeavySmash` (telegraphs) their effects. It loads when `cue_sets` is empty. A game adds its own `VfxCueSet`s to `cue_sets`, and they win over the base set. Its effects are made by `assets/vfx/abilities/make_ability_fx.py`, whose ability timings come from the abilities' definitions. To see them, open `assets/scenes/samples/vfx_abilities_sample.tscn`.

**A gameplay cue tag:** the animation system sends tags through `GameplayCues.hub().fired`: an ability's `start_cue`, a clip marker's cue, a status effect's. Map a tag to a cue in a set's `tags` (or the manager's `tag_cues`), and it plays from the action's start tick. The base set plays the courier's missile cast on the right palm for `cue.ability.bolt.cast`.

**A projectile's look:** put a `VfxEffectComponent` scene in the `ProjectileDefinition`'s `visual_scene` with `steer_points` on, and another in its `impact_scene`. The bolt flies `assets/vfx/courier/courier_missile_dart.tscn` and lands with `courier_missile_hit.tscn`. These play outside the manager for now (no budgets or replay keys; see the refactor table).

**A cue from code:**
```gdscript
var vfx: VfxManager = GameMode.get_module(VfxManager)
var shield := vfx.play(shield_cue, pawn, started_at_tick)   # a held cue
...
vfx.release(shield)                                          # its outro plays, then it ends
vfx.play(impact_cue, pawn, hit_tick, hit_point, hit_index)   # an impact left in the world; the salt tells apart two hits in a tick
```
Pass the tick the moment happened on, not the current tick. A cue that arrives late then starts part way through, and its key matches on every machine.

**Effects on bodies of different sizes:** turn on `wraps_body`, and set each pawn's height (metres to the top of the skull) as its `body_height` meta. The effect is scaled by height over 1.60 m.

**Effects on twos:** `VfxManager.frame_rate` (12) makes every effect animate at 12 frames a second, held between: the hand-drawn look, and about a third of the CPU cost. An effect that should stay smooth sets its own `frame_rate` (say 60). Projectiles still fly smoothly, since the component moves the whole effect every frame.

## How it behaves

- **Once per key:** a cue's key is its pawn's network entity id (offline, a hash of its name), the definition, the start tick and the salt. Playing the same key again returns the cue already playing. A key that played and finished stays remembered for 1800 ticks, so watching an ability that already started plays nothing new.
- **Rollback:** a re-run tick never starts an effect. A cue that started after the tick a rollback went back to must be played again during the re-run, or still match the ability's start tick; otherwise it was predicted wrongly and fades out over `fade_seconds`.
- **Replay:** `seek_to_tick(tick)` ends cues that start after the tick and moves the rest to the frame they'd be on.
- **Seeds:** each effect's particles are seeded from its key through `DeterministicRandom`, so every machine draws the same thing.
- **Budgets:** hero (12, any distance), combat (32 within 60 m, ends its oldest when full), ambient (16 within 30 m, skips new cues) and footstep (12 within 20 m, skips). Overall cap: `max_live_total` (96), lowest priority first. Measured cost: 0.06–0.18 ms of frame time per playing effect (`tools/vfx/measure.sh`).
- **Sockets:**
  - A node named like the socket under the pawn comes first.
  - Then a bone of that name.
  - Then the stand-in bone from `socket_stand_ins` (the palms use the middle-finger bones until the rig has palm sockets).

  If the effect declares a point of the socket's name, that point follows the socket. Otherwise the whole effect sits on it.
- **Facing:**
  - An effect that follows a Pawn rides its `Visual/Model`, which turns with the pawn's facing and is smoothed between ticks; the Pawn's root never turns.
  - An effect left in the world starts turned to the pawn's yaw.
  - Effects face −Z, the pawn's front.
- **Where nothing draws** (`draws` off: headless runs, a dedicated server), cues are still keyed, counted and ended on time, but no effect is made.
- **Warm-up:** effects listed in `warm_up` compile when the module starts. A first spawn otherwise costs 40–160 ms.

## Tests

`bash tools/run_tests.sh vfx` runs `vfx_selftest`. It covers keying, seeds, re-run ticks, rollback confirmation, budgets, late starts, held cues, seeking, and, with drawing on, sockets, body scaling and world placement.
