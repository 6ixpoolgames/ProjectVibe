<!-- Written by Claude (claude-opus-5-5), 2026-12-01: the animation system's overview. History: CHANGELOG.md. -->

# Animation

Draws pawns as characters and animates them from gameplay, and gives VFX its hooks: cues and sockets. Design:
[docs/animation/ANIMATION_PROPOSAL.md](../../../docs/animation/ANIMATION_PROPOSAL.md) (agreed 2026-12-01). Every class and function:
[REFERENCE.md](REFERENCE.md). History: [CHANGELOG.md](CHANGELOG.md).

## The pieces

| Class | What it is |
|---|---|
| `PawnAnimator` | The pawn's part (under `Visual/Model`): builds the character, works out the animation variables each frame, drives the tree, fires cues and markers, answers sockets |
| `CharacterLook` | A character as data: its model, its clips (its own and shared, retargeted libraries, with names mapped), their ground speeds and markers, its sockets' stand-in bones, its height, paper-doll parts |
| `AnimationSetup` | The shared humanoid graph and its dials (art tunes these): blend times, playback matching, the upper-body bones, level of detail, shadows |
| `ActionClip` | Which clip an action plays and how: named by an ability definition, an ability step or a status effect |
| `AnimationPass` | Advances every animator once a frame, with level of detail by distance to the camera |
| `CharacterSpringBones` | Spring-bone physics for a rig's hair, skirt, scarf, satchel and jiggle (its J_Sec_* bones), from VFX's sample; each part's feel is in its `KINDS` table |
| `FootIK` | Foot IK on the rig's ground contacts: each character's heels in every (flat-footed) clip, planted feet kept on the ground |
| `HeadLook` | The neck, head and eyes turn where the pawn looks (Godot's `LookAtModifier3D`s), within limits, eased |
| `GameplayCues` | Where cues go out to VFX (`GameplayCues.hub().fired`), each once per key |

## How a pawn gets animated

1. **A unit's look:** `PawnDefinition.look`, or its faction's `Faction.look`, names a `CharacterLook`. With none, the pawn keeps its
   toys. Two come with the base, in `resources/animation/`:
   - `mannequin_look.tres`: Quaternius's mannequin with the shared library (CC0, committed). Tests use it.
   - `courier_look.tres`, `nightshade_look.tres` and `inez_look.tres`: art's rigged characters
     (`assets/vfx/samples/characters/*_rig.glb`, not committed: copy art's exports from `art/wip/characters/*/exports/` there, as for
     the retarget sample) with their own clips, plus the shared library.

   Clips are shared through Godot's humanoid retargeting (`assets/3d/animations/README.md`). Abilities name a clip once, such as
   `CastMissile`. A look maps that name to its own clip where they differ: the mannequin plays `Spell_Simple_Shoot`.
2. **Building:** the body (`unit_body.tscn`) has a `PawnAnimator`. On its first frame it builds the look's model and an
   `AnimationTree` from the shared `AnimationSetup`, and hides the toys.
3. **Each frame,** the animator reads the pawn: how fast the drawn model moves, `grounded`, the running abilities and steps, status
   effects and death. It sets the tree from that. Remote pawns drawn from snapshots animate the same way, and nothing extra goes on
   the wire.

## The graph

From the bottom up:
- **Locomotion:** a 1D blend space of idle, walk and run on the ground speed, sped up or slowed so the feet match the ground.
- **Air:** the look's fall clip, if it has one; otherwise walking holds in the air.
- **Held:** a status effect's pose (`Effect.held_animation`).
- **Full:** an action's clip on the whole body.
- **Upper:** an action's clip on the spine and arms only, over walking legs.

Action clips get their time from ticks (`ActionClip.fit`: stretched to the action, natural speed, or looped), so rollback, joining late
and replay seeking land on the right frame. A graph made in the editor can replace the built one (`AnimationSetup.tree_root`), keeping
the parameter names.

## After the graph: foot IK, head look, then spring bones

Skeleton modifiers run after the tree, in this order:
1. **Foot IK** (`FootIK`, on a look with `foot_ik`, the default, whose rig has the ground contacts):
   - **Why:** clips are flat-footed. The export takes a character's own heel out, and shared clips come from characters without heels, so
     every clip fits every character, and retargeting can't keep feet on the floor.
   - **The rig's contacts:** `heel_l/r` under the heel's tip and `toe_l/r` under the front of the sole, measured on the footwear as she
     stands (the rig build in the art workspace). The heel's pitch is read from them once (the heel-to-toe slope in the rest pose), so a
     character's heel comes from her own footwear, with no setting.
   - **Each frame:** each foot is tipped about its ankle by that pitch and its toes are kept at their angle. On the ground, a contact
     that would go below the floor (the plane through the pawn's feet) lifts the foot onto it. Godot's `TwoBoneIK3D` bends the legs to
     reach, and a last step puts the feet back as tipped.
   - **Uneven ground:** on a terrain (`TerrainGenerator.height_at`, the one built there), each planted foot follows the ground under
     it: it moves by the ground's height there, lies along it (pitched from heel to toe and rolled from side to side, from four ground
     heights: heel, toe and either side of the sole; at most `max_foot_tilt`, 30°), and the hips drop, smoothed, by as much as the lower
     foot needs. Ground more than `max_step` (35 cm) from the pawn's feet is ignored (a ledge, an unbuilt chunk). No terrain: the
     flat floor through the pawn's feet.
   - **Without it** (a far pawn, or a rig without contacts such as the mannequin), the clips' flat feet show.
2. **Head look** (`HeadLook`, on a look with `head_look`, the default, whose rig has a neck and head):
   - **What:** the neck takes 40% of the turn (up to 30°), the head the rest (up to 70° from the neck, so 82° from the body side to
     side, 40° up and down), the eyes a last 25° if the rig has them. Each bone's axes come from the rest pose. Eased over 0.15 s.
   - **Where it looks:** the pawn's controller's look direction (the player's camera, the AI's look target), often not its facing; a
     pawn drawn from snapshots looks along its facing, since its controller's look may not be sent.
   - **Actions:** it fades out while a full-body action plays (the clip's own head shows); an upper-body one, such as a cast, keeps it.
3. **Spring bones** (`CharacterSpringBones`), so a skirt swings from where the legs end up and hair from where the head turned.

## Cues and markers (for VFX)

Cues are tags in the `cue.*` family. Each fires once per key and never while a rollback replays ticks:
- **Abilities:** `AbilityDefinition.start_cue` and `end_cue`, keyed by the run's `started_at`.
- **Clip markers:** a clip's markers fire `marker_reached`, and the cue `ActionClip.marker_cues` names for that marker.
- **Status effects:** `Effect.applied_cue` and `removed_cue`.
- **Footsteps:** locomotion's `foot_l` and `foot_r` markers fire `PawnAnimator.footstep_cue`.

Markers come from the clips (the import of art's sidecar, VFX's script) or from `CharacterLook.markers`.

`PawnAnimator.get_socket(name)` gives VFX an attach point by name:
- a socket bone of that name on the rig;
- else the look's stand-in bone (`palm_r` → `J_Bip_R_Middle1` until the rig has sockets);
- else, on a toy, a point at a sensible height.

**Gameplay timing from a marker:** `AbilityStep.length_from_marker` makes a step last until a marker in its clip. The time is read from
the look's data, so the server, which draws nothing, times it the same.

## Level of detail and cost

`AnimationPass` puts each animator on a tier by its distance to the camera. The local player's own pawn is always near.

| Tier | Within (default) | Updated | Plays |
|---|---|---|---|
| near | 25 m | every frame | everything |
| mid | 50 m | every 2 frames | no upper-body slot |
| far | 90 m | every 4 frames | walking only |
| frozen | beyond | cues every 8 frames | the pose holds |

Shadows are only cast up to `shadows_up_to` (mid by default). Foot IK runs up to `ik_up_to` (near by default; about 22 µs a character, 11 of them Godot's `TwoBoneIK3D`, measured with 300 characters). Spring bones (`CharacterLook.spring_bones`, on by default for rigs that
have the parts) simulate up to `spring_bones_up_to` (near by default). Further away, the bones follow the clips alone.

Measured 2026-12-01: the mass battle at about 380 pawns, windowed.

| Drawn as | `animation.pawns` | Draw calls | Drawing (CPU) |
|---|---|---|---|
| Toys | 1.4 ms (cues only), plus about 5 ms of the toys' own scripts | 2.7k | 3.5 ms |
| The mannequin (1 mesh, 2 surfaces) | 1.9 to 2.0 ms | 540 | 1.6 ms |
| The courier (25 meshes, 53 surfaces), every shadow | 2.4 to 2.8 ms | 18k | about 50 ms |
| The courier, shadows only up to the mid tier (the default) | 2.4 to 2.6 ms | 9.5k | about 17 ms |
| The same, with spring bones on near pawns | 2.7 to 3.1 ms | 9.5k | about 17 ms |

**What it shows:**
- Animating is cheap.
- A character's cost is its surface count, drawn again for every shadow.
- For crowds, a character's meshes and materials merged into a few surfaces (an atlas) is what counts. That's art's side.

Run it with `mass_battle_measure.tscn -- --size=100 --look=<name>` (windowed).

## Trying it

`faction_arena_sample.tscn -- --offline --look=mannequin` (or `--look=courier`, with art's rig copied in) draws every pawn as that
character (`ArenaSample._draw_as`), and so does `mass_battle_sample.tscn`.
- **The bolt** plays `CastMissile` on the upper body, with its cast and release cues.
- **A parry's guard stance** holds `ShieldHold`.

**With VFX:**
- `VfxManager` finds this animator's sockets by node name, and reads the `body_height` it sets.
- `GameplayCues.fired` is the hook for marker, status and footstep cues.

## Not yet

- **Toys:** `FloatingSword` and `ToyWaddle` still read their own way (their REFACTOR rows).
- **Aim offset and hit reactions** wait for clips.
- **Markers in the clips:** they arrive with VFX's import script (art's sidecar); until then they're in `CharacterLook.markers`.
- **Hit and impact cues** come from the snapshot cue section (VFX proposal, kind b).
