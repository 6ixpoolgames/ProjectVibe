<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the animation system's running changelog. Newest first. -->

# Animation changelog

Animation is this folder: `PawnAnimator`, `CharacterLook`, `AnimationSetup`, `ActionClip`, `AnimationPass` and `GameplayCues`.
Design: [docs/animation/ANIMATION_PROPOSAL.md](../../../docs/animation/ANIMATION_PROPOSAL.md). Overview: [README.md](README.md).

## Refactor candidates

Code that works but doesn't yet fit the project's goals. Each is marked `REFACTOR:` in the code. Sizes are rough: S an hour or two, M
a day, L more.

| What | Where | Why | Size |
|---|---|---|---|

## 2026-12-03

- **Check tools:** `tools/animation/clip_check.gd --record <folder> <fps>` records every clip frame by frame for
  `tools/vfx/make_previews.py` (MP4, GIF, contact sheet), and `--ik-compare` shows a character twice, foot IK off and on.
  `tools/animation/measure_ik.gd` times foot IK and head look on 300 characters: 19.4-19.6 µs a character for the foot IK,
  5.3-5.8 for the head look, about 25 for both. Note for every headless measure: with no window that can draw, Godot's main loop
  sleeps the low-processor time every frame (6.9 ms) whatever the mode, which hides any cost under it; the measure sets
  `OS.low_processor_usage_mode_sleep_usec = 0`. Earlier headless numbers taken under that floor read too low.

## 2026-12-02

- **The head look of a pawn drawn from snapshots** follows the look its server sends when the pawn has `replicate_look` on (`PawnAnimator._look_direction`), and its facing otherwise.

- **Foot roll.** On a slope that runs across the feet, each sole now rolls with it too: the ground's plane under a foot comes from
  four heights (heel, toe, and `FootIK.sole_half_width`, 4 cm, either side of the sole), and the foot is turned about its ankle to lie
  on it, toes included, within `FootIK.max_foot_tilt` (30°). This replaces the pitch-only tilt; flat ground is unchanged. One more
  pair of ground queries a foot. `animation_selftest`: on a 14° slope across the feet, contacts on the ground and the foot rolled
  14° (46). `tools/animation/foot_ik_slope.gd` takes `across`.
- **Animation standards** (`docs/animation/ANIMATION_STANDARDS.md`): the twelve principles of animation, adapted for a game the
  player controls, as the standard for clips we make ourselves, with a checklist for every clip (the owner's request).
- **Head look** (`HeadLook`). The neck, head and eyes turn where the pawn looks: three of Godot's `LookAtModifier3D`s, the neck taking
  40% (up to 30°), the head the rest (70° from the neck, 82° from the body; 40° up and down), the eyes 25°; eased over 0.15 s; axes
  from the rest pose, so any humanoid rig. `PawnAnimator` aims it each update at the controller's look direction (a pawn drawn from
  snapshots: its facing), fades it out under a full-body action, and runs it on `ik_up_to` tiers, not when dead. `CharacterLook.head_look`
  (on). Note: Godot's limit angle with symmetric limits is the whole range, so it's set to twice the turn each way.
  `animation_selftest`: the mannequin gets one; aimed 45° aside the head faces it (0° off); aimed behind it stops at 82° (44).
- **Foot IK on uneven ground.** On a terrain, each planted foot follows the ground under its contacts (moves by its height, tilts
  with the slope from heel to toe), and the hips drop, smoothed over `FootIK.hips_seconds` (0.08 s), by as much as the lower foot
  needs. `PawnAnimator` hands it the terrain's height (`_terrain_height`: the terrain built at that point, as `SpawnManager` picks it);
  ground further than `FootIK.max_step` (35 cm) is ignored. On flat ground nothing changes. `animation_selftest` checks a step (5 cm
  up, 8 cm down) and a 14° slope: every contact ends within 6 mm of its ground (41). Not measured yet: the cost of the four ground
  queries a character a frame in the mass battle. Check tool: `tools/animation/foot_ik_slope.gd` (a character on a slope, IK off and on).
- **Nightshade's rig has ground contacts too** (art workspace): her stilettos give a 24.0° heel; shared clips sank them up to 9.5 cm.
- **Foot IK** (`FootIK`; drafted by the animation lead for gameplay-net's review, the owner's call on flat-footed clips).
  - **Why:** shared clips sank a heeled character's boots 2 to 10 cm into the floor: retargeting knows nothing of heels, and her
    heeled foot angle was only in her own clips. Clips now go out flat-footed (the export takes the heel out) and every character's
    heel is added back here.
  - **How:** the rig's ground contacts (`heel_l/r`, `toe_l/r`) give the heel's pitch; each foot is tipped by it about the ankle, toes
    kept at their angle, contacts kept above the floor on the ground, then `TwoBoneIK3D` bends the legs. Added ahead of the spring bones.
  - **Dials:** `CharacterLook.foot_ik` (on by default; a rig without contacts gets nothing) and `AnimationSetup.ik_up_to` (near).
  - **Checked:** a flat-footed export with foot IK matches the courier's old heeled clips to 0.5° at the foot and 2 to 8 mm at the sole;
    shared clips keep both contacts on the floor. Cost about 22 µs a character in GDScript, 11 of it `TwoBoneIK3D` (300 characters).
    `animation_selftest` checks the mannequin gets none and a small two-legged rig ends with level contacts on the floor (39).
  - **Check tools** (`tools/animation/`): `clip_check.gd` (a character's clips as the game imports them: soles, height, knee gap,
    screenshots) and `heel_ik_check.gd` (the foot IK prototype: shared clips, the round trip, the cost).
- **Review fixes** (code review 2026-12-02, docs/reviews/CODE_REVIEW_2026-12-02.md).
  - **Level of detail:** only this machine's own player is always near (`decides_own_input`), not every player on a host. The pass uses each animator's own setup.
  - **Held poses:** a held pose plays on its clip's slot: a new `held_upper` layer, filtered like the upper slot, so guarding while walking keeps the legs walking.
  - **Cues:**
    - a run whose start moves by up to `CORRECTION_TICKS` (6) is the same run, so a correction fires no second start;
    - a toggled "until removed" effect's cues are keyed by when it came, so guarding twice cues twice;
    - a looping clip fires its markers every loop;
    - footsteps fire near and mid only, and aren't remembered (`GameplayCues.fire(..., remember = false)`).
  - **Looks:** `set_look` rebuilds a bound animator's character, which the sample's `--look` uses.
  - **Not changed:** far tiers sample cues every few frames by design, and a remote pawn's ability state is already at its drawn tick (it follows snapshots there).

## 2026-12-01

- **A stepped ability's clip stretches over its steps,** not its cap. A swing's `ends_at` is `max_steps_ticks`, so a STRETCH clip played slowly and was cut off in the windup. Its steps' own lengths, one after another, stand for its run now (`_planned_ticks`; found by the VFX lead).
- **The dash plays its clip:** `DashDefinition` names `Dash` on the full body, stretched over its two phases (art's hand-keyed courier clip, launch on frame 5). The mannequin and Nightshade, with no Dash of their own, map it to the library's `Roll` (`clip_names`). `animation_selftest` checks it (36).

- **Spring bones on characters** (VFX's `CharacterSpringBones`, moved here from the samples now the animator takes it in, as VFX
  planned).
  - **What it does:** a look with `spring_bones` on (the default) gets hair, skirt, scarf, satchel and jiggle physics for the parts
    its rig has. `CharacterSpringBones.chains_of` finds them; the mannequin has none, so it gets none.
  - **Cost:** it simulates on near pawns only (`AnimationSetup.spring_bones_up_to`). Measured with the mass battle as couriers: the
    pass went from about 2.5 to 2.7 to 3.1 ms.
  - **Nightshade:** `nightshade_look.tres` added, art's rig like the courier's, not committed.
  - **Unchanged:** `character_physics_sample` uses it as before.
- **Animation v0 built** (the owner agreed the proposal and asked gameplay-net to build the shared state machine, leaving the tuning to
  art and VFX).

  **New classes:**
  - `PawnAnimator`: the pawn's part. It builds the character, works out the animation variables from replicated state, drives the
    tree, fires cues and markers, and answers sockets.
  - `CharacterLook`: the model, clip speeds, markers, socket stand-ins, height and paper-doll parts.
  - `AnimationSetup`: the shared humanoid graph (locomotion blend space, air, held, full-body and upper-body slots with times from
    ticks) and its dials, level of detail and shadows included.
  - `ActionClip`: which clip an action plays and how.
  - `AnimationPass`: one pass a frame, with tiers by distance.
  - `GameplayCues`: cues out to VFX, each once per key, none while re-simulating.

  **New fields elsewhere:**
  - `AbilityDefinition`: `animation`, `start_cue`, `end_cue`.
  - `AbilityStep`: `animation`, and `length_from_marker` (a step timed by a clip's marker, read from data, so the server agrees). It
    comes with `Step.has_length`, which `StepTimeline` now asks.
  - `Effect`: `held_animation`, `applied_cue`, `removed_cue`.
  - `StatusManager.peek_entries`.
  - `PawnDefinition.look` and `Faction.look`.

  **Content:**
  - `resources/animation/humanoid_setup.tres`.
  - `mannequin_look.tres`: Quaternius's CC0 mannequin and shared library, committed, used by the tests.
  - `courier_look.tres`: art's rigged courier, not committed, kept in `assets/vfx/samples/characters/` as for the retarget sample, with
    its own clips plus the shared library.
  - Looks take shared, retargeted clip libraries (`clip_scenes`) and map an ability's clip name to their own (`clip_names`).
  - The upper-body filter is built from the clips' track paths, so the humanoid profile's names and the VRoid rig's both work.
  - The bolt attack plays `CastMissile` on the upper body, with `cue.ability.bolt.cast` and `cue.ability.bolt.release`.
  - The guard stance holds `ShieldHold`, with `cue.status.guard` and `cue.status.guard.end`.
  - `unit_body.tscn` has a `PawnAnimator`.
  - The arena samples take `--look=<name>`.

  **Measured:** with about 380 pawns, animating costs 2 to 2.8 ms a frame. Drawing is the cost and follows surface count:
  - mannequins: 540 draw calls;
  - couriers: 18k draw calls, and 9.5k with shadows only up to the mid tier, which is now the default (README).

  **Fits VFX's manager, which landed the same day:**
  - socket nodes are named as `VfxManager` finds them;
  - the animator sets the `body_height` meta it scales by;
  - stand-in bones use the humanoid profile's names (`RightHand`...).

  **Found on the way:** Godot 4 hands out packed arrays by reference, so the status check keeps a copy.
