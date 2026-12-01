<!-- Written by Claude (claude-opus-5-5), 2026-12-01: a proposal for hooking the pawn to an animation state machine and to VFX cues,
for the owner to review before anything is built. Not yet reviewed by the art/animation or VFX sessions. -->

# Animation and VFX hooks on the pawn: proposal

**Status:** agreed (the owner, 2026-12-01: every recommendation; gameplay-net builds the shared state machine, art and VFX tune it). v0 built the same day: [animation/README.md](../../assets/scripts/animation/README.md). The VFX side (cues, markers, sockets) was agreed in
[VFX_PROPOSAL.md](../vfx/VFX_PROPOSAL.md); this fits the pawn to it. Art/animation and VFX should review it before building.

**What it covers:** roadmap item 6 (animation v0), on the pawn: the character models art is making, an animation state machine
driving them from gameplay, and the hooks VFX's cues fire from. Not the clips themselves, the effects themselves, or the design studio.

**Standard terms used:**
- **Unreal:** the Anim Blueprint (a state machine fed by variables read from the character), montages played in slots, anim
  notifies, sockets.
- **Godot:** `AnimationTree` with an `AnimationNodeStateMachine`, blend spaces, `OneShot` nodes, bone filters, `AnimationLibrary`,
  `BoneAttachment3D`.

## Today

**The pawn's look is toys:**
- `ToyWaddle` rocks a Kenney model by how fast the drawn model moves, so pawns drawn from snapshots waddle too.
- `FloatingSword` swings beside the pawn. It finds `MeleeAttackAbility` and `ParryAbility` by class (a REFACTOR row: abilities
  should report a pose instead).
- **One placing pass:** `VisualPlacer` places every pawn's `Visual` once a frame, in C++ (`VisualPlacement`), after smoothing.
- **No display (a server, tests):** visuals build nothing (`RunEnvironment.runs_visuals`).

**What gameplay knows, and where:**
- **Abilities** keep `started_at` and `ends_at` as tick deadlines, and their steps' state. These roll back, and reach clients in
  snapshots, so a remote pawn's ability is known on every machine.
- **Signals are local.** `ability_started` and `step_started` fire only where the ability runs (the authority and a predicting
  client), not on a client drawing someone else's pawn.
- **Everything else replicated:** status effects (tags), velocity, `grounded`, look direction, Health (and death).

**Art** (`art/PRIMER.md`, the courier's workflow notes):
- **Characters:** paper-doll anime characters on one shared VRoid rig (`J_Bip_*` bones), each with its own proportions.
- **Clips:** baked per character in Blender: `Idle`, `Walk`, `Run`, `CastMissile` (release on frame 11), and `ShieldRaise`,
  `ShieldHold`, `ShieldLower`. They play in place, with no root motion. There are no turn, jump, hit or death clips yet.
- **Export:** each character is exported to `.glb` with every action as a clip; glTF carries no markers.
- **Already agreed with VFX:** a sidecar per character (`<name>.clips.json`: each clip's length, whether it loops, its named
  markers, and its ground speed) that an import script turns into animation markers. Sockets `palm_l`, `palm_r`, `foot_l`, `foot_r`,
  `chest`, `head_top` and `weapon` are added to the rig as bones or empties (declared in the hub's `BC_RIG.md`; not on the rig yet).

**VFX** (agreed, being built): a `VfxManager` GameMode module playing **cues** (`cue.*` tags):
- **Two sources:** cues are (a) derived locally from replicated state, or (b) sent in a snapshot section for server-only facts.
- **Each plays once:** keyed by (entity, cue, start tick), never while re-simulating, seeded from `DeterministicRandom`.
- **Who owns timing:** the animation owns *when* (markers), the ability *what fires*, and the effect only its own timeline.

## Proposal

### 1. One part on the pawn: the `PawnAnimator`

A visual-only pawn part under `Visual`, beside or replacing the toy scripts (Unreal's Anim Blueprint instance):
- **What it does:** builds the character's scene (from the definition, §6) and drives its `AnimationTree`.
- **What it reads:** the pawn's replicated state (§2), each rendered frame. It never runs on a machine without a display; it
  writes nothing simulated, so it needs no rollback.
- **What it offers:** the hooks VFX binds to: `get_socket(name)` (§4) and the `marker_reached` signal (§4).

The toys stay as the default look for units with no character model. `FloatingSword` and `ToyWaddle` move onto the same input (§2),
which also settles their REFACTOR rows.

### 2. What the state machine reads: pawn variables, all from replicated state

The animator works out a small set of **animation variables** each frame, from what every machine already has (Unreal's "read the
character, then drive the graph"):

| Variable | From | Drives |
|---|---|---|
| `ground_speed`, `move_direction` (relative to facing) | how fast the drawn model moves (as `ToyWaddle` does), so pawns drawn from snapshots match | the locomotion blend space |
| `grounded`, `vertical_speed` | the pawn | jump, fall, land |
| `look_yaw`, `look_pitch` | the pawn's look | aim offset (upper body) |
| `action` (clip, slot, time into it) | the running ability and its step (§3) | the action slots |
| `status_tags` | the status manager's tags | stunned, guarding and other held poses |
| `dead` | Health at 0, or the Death ability | the death state |

All of this is replicated or derived from replicated state, so a client drawing someone else's pawn animates it the same way.
Nothing new goes on the wire for animation.

### 3. Abilities say which clip plays, and gameplay keeps the clock

Each ability definition (or each step) names its animation as data, instead of the visuals finding abilities by class:

- **Fields:** `animation` (a clip name in the character's library), `slot` (`full_body` or `upper_body`), how the clip fits the step
  (`fit`: stretch it to the step's length, or play at normal speed), and blend in and out times.
- **The clock comes from ticks:** the clip's time is `(render tick - started_at) / tick rate`, scaled by `fit`. Animation is
  therefore seekable: rollback, a late snapshot, joining mid-swing and replay seeking all land on the right frame, with no animation
  state of its own to keep in step.
- **This replaces** `FloatingSword`'s class lookups, and lets a new ability animate with no code.

**Markers and gameplay timing: one place, read two ways.** The VFX agreement says the animation owns *when*. But hits are decided on
the server, which plays no animation. So the marker times from the sidecar are imported into the clip as data, and:
- **The animator** fires them as `marker_reached` as the clip passes them, on machines with a display.
- **An ability step** can take its timing from a marker by name (for example "the hit window opens at `hit`"). It reads the marker's
  time from the clip resource when it loads, with no playback, so the server and every client get the same tick. If a clip
  changes, the gameplay timing follows it, with nothing typed twice.

Steps that set their own tick timing (today's abilities) keep working. Taking timing from a marker is optional, per step.

### 4. VFX hooks: cues from three places, sockets by name

The animator and abilities provide the hooks; the `VfxManager` (VFX's) maps cues to effects.

| Hook | When it fires | Where it runs | Key (so it plays once) |
|---|---|---|---|
| **Ability cues** | the ability's `started_at` changes (cast), its `ends_at` passes | every machine, derived from replicated state (VFX's kind a) | entity, cue, `started_at` |
| **Marker cues** | the clip passes a named marker (`release`, `foot_l`, `foot_r`, `hit`) | machines with a display | entity, cue, `started_at` and marker |
| **Status cues** | a status effect is applied or ends (a held shield, a burn) | every machine (kind a) | entity, cue, application tick |
| **Hit and impact cues** | a hit lands at a point | server-only, so the snapshot cue section (VFX's kind b) | entity, cue, tick |

- **Cue names are data:** an ability definition lists its cues by event (`on_start`, `on_marker: {release: cue.ability.missile.release}`,
  `on_end`).
- **Status effects** name theirs.
- **Footsteps** come from the locomotion clips' `foot_l` and `foot_r` markers, with the cue chosen by the ground under the pawn
  (later; one default cue first).

**Sockets:**
- **Lookup:** `PawnAnimator.get_socket(name)` resolves a socket name to a `BoneAttachment3D` on the character's skeleton, made
  once, the first time it's asked for.
- **Names:** it looks for the agreed socket bones (`palm_l` and the others). Until art adds them, a small stand-in table maps names
  to `J_Bip_*` bones (`palm_r` to `J_Bip_R_Middle1`).
- **No character model:** a toy-look pawn answers with points on its `Visual` at sensible heights, so effects work on toys too.

### 5. The state machine itself

One shared `AnimationTree` setup for humanoids, made in Godot's editor as a resource that characters reuse (designer-first:
editable without code):
- **Locomotion:** a 1D blend space on `ground_speed` (idle, walk, run). Playback speed is matched to the sidecar's ground speed, so
  feet don't slide.
- **Air:** jump, fall and land, from `grounded` and `vertical_speed`. These wait for art's clips; until then, locomotion freezes in
  the air.
- **Upper-body action slot:** a `OneShot` filtered to the spine and arms, so casting works while walking. A **full-body action
  slot** covers attacks, dodges and the shield. Abilities choose the slot (§3).
- **Held poses** from status tags (stunned, guarding), and **death**, which plays once and holds.
- **Later:** aim offset, from `look_yaw` and `look_pitch`. Hit reactions as an additive layer, when art makes one.

**One library per character:** each character's clips are baked for its own proportions, as art's pipeline does today, so each
character brings its own `AnimationLibrary` under the same clip names. Godot's humanoid retargeting (`SkeletonProfileHumanoid`) could
later share one set of clips across proportions, since the VRoid rig maps onto it cleanly. That's worth a test once there are two
characters with the same clips, not a requirement now.

### 6. Characters as data, paper-doll included

- **Definitions name the look:** `PawnDefinition` gains a `look` (a `CharacterLook` resource). It names the character's scene (the
  `.glb`'s skeleton and body), its animation library, its height (for VFX's scaling), and, for the paper doll, the outfit, hair and
  headwear meshes to put on the shared skeleton.
- **Factions:** they can override the look, as they choose the toy today.
- **Without a look,** a unit keeps the toys.

### 7. Cost: level of detail from the start

The mass battle has about 400 pawns. One `AnimationTree` each, updated every frame, is the risk, so:
- **One pass, under a budget:** the animators are advanced in one pass a frame (`callback_mode_process = MANUAL`, `advance(delta)`),
  like `VisualPlacer`, so the cost is in one place and under one budget.
- **Tiers** by distance and screen size, like VFX's budget classes:
  - **near:** every frame, the full tree.
  - **mid:** every second to fourth frame, upper-body slot off.
  - **far:** locomotion only, at a low rate, or the toy.
  - **The player's own pawn** is always near.
- **Relevancy** already removes far pawns on clients. The tiers sit on top of it.
- **Measure before tuning:** an `animation_measure` sample (N animated characters, milliseconds a frame per tier), run alone like
  the other measures. Skinning cost is the GPU's, also measured.
- **If GDScript or `AnimationTree` cost shows at 400,** the variables pass moves into the C++ placement pass. Baked vertex animation
  for distant crowds is a later option, not tier 0.

### 8. Networking, rollback, replay, saves

- **Nothing new is replicated:** animation is derived from state every machine already has.
- **Rollback:** a correction changes the state, and the animator follows. A predicted action the server undoes blends out over a short
  dial, not a cut, as VFX does for its cues.
- **Replay:** the viewer can drive the same animator from recorded state, with clip time from ticks. The replay viewer's ghosts could
  use it later.
- **Saves and the server:** animation isn't saved. A server with no display builds nothing.

## Who builds what

- **gameplay-net:**
  - The `PawnAnimator`, its variables and its pass.
  - The ability and status data fields (animation, slot, fit, cues).
  - Step timing from markers.
  - The `CharacterLook` on definitions.
  - Moving the toys onto the variables.
  - The snapshot cue section (VFX's kind b).
  - The measure.
- **Art/animation:**
  - The clips, the sidecar, and the sockets on the rig.
  - The shared `AnimationTree` setup, if they want to own its feel. Otherwise gameplay-net builds it and art tunes it.
  - New clips: jump, fall and land, hit, death, a melee attack.
- **VFX:** the import script (sidecar to markers), the `VfxManager`, cue definitions and the effects.

## Decisions for the owner

1. **One `PawnAnimator` part, driven by variables derived from replicated state,** with no animation on the wire. *Recommended.*
2. **Abilities and status effects name their clip, slot and cues as data,** and clip time comes from ticks (seekable, rollback-safe).
   *Recommended.*
3. **Marker times are data that gameplay can read:** a step may take its tick timing from a clip's marker, so the server needs no
   animation and nothing is typed twice. *Recommended.*
4. **One humanoid state machine resource,** with a library per character under shared clip names. Retargeting gets a test, but isn't
   required. *Recommended.*
5. **Level of detail tiers and one budgeted pass from the first version,** measured on the mass battle before tuning. *Recommended.*
6. **Who builds the shared `AnimationTree` setup:** art/animation (it owns the feel) or gameplay-net (with art tuning it). *Your call.*

## Steps, once agreed

1. **The animator on the courier:** `CharacterLook`, `PawnAnimator`, its variables and the locomotion blend space with idle, walk and
   run, on one unit in a sample. Sockets with stand-ins.
2. **Abilities name clips:** the action slots, clip time from ticks, `CastMissile` on a cast and the shield clips on a guard.
   `FloatingSword` reads the same data, which settles its REFACTOR row.
3. **Markers (once VFX's import script lands):** `marker_reached`, marker cues, and step timing from a marker for the cast's release.
4. **Cues from state:** ability and status cues, keyed and never while re-simulating. Then the snapshot cue section for hits, with
   VFX.
5. **Level of detail and the pass:** the tiers, `animation_measure`, the mass battle with characters, then tune.
6. **The rest of the state machine** as art's clips arrive: air, death, hit reactions, aim offset.
