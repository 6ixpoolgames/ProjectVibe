# VFX: changelog

Newest first. The effect files, tools and fork have their own changelogs: `docs/vfx/CHANGELOG.md` and `tools/vfx/CHANGELOG.md`.

## Refactor tags

| Where | What and why |
|---|---|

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
