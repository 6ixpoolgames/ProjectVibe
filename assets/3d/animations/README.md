<!-- Written by Claude (claude-opus-5-5), 2026-12-01. -->

# Animations

Shared animation clips that play on any humanoid character, through Godot's humanoid retargeting.

## The library

`quaternius_ual/UAL1_Standard.glb` is Quaternius's **Universal Animation Library** (v3.0, Standard edition): 43 clips, without root motion. It's CC0 (see `quaternius_ual/License.txt`), from https://quaternius.itch.io/universal-animation-library. Placeholder art until our own clips exist.

**Clips:**

| Kind | Clips |
|---|---|
| Moving | Idle, Walk, Walk_Formal, Jog_Fwd, Sprint, Crouch_Idle, Crouch_Fwd, Roll, Push, Swim_Idle, Swim_Fwd |
| Jumping | Jump_Start, Jump, Jump_Land |
| Fighting | Sword_Idle, Sword_Attack, Punch_Jab, Punch_Cross, Spell_Simple_Enter / _Idle / _Shoot / _Exit, Pistol_* |
| Hit and death | Hit_Chest, Hit_Head, Death01 |
| Everyday | Interact, PickUp_Table, Fixing_Kneeling, Sitting_*, Idle_Talking, Idle_Torch, Driving, Dance |

Godot's glTF import loops a clip whose name ends in `_Loop` and drops the suffix, so the file's `Walk_Loop` is `Walk` in Godot, already looping.

## How retargeting is set up

Every skeleton that shares clips is imported with a **bone map** onto Godot's `SkeletonProfileHumanoid` (Retarget > Bone Map, in each model's import settings). After import, each skeleton is called `GeneralSkeleton`, its bones have the profile's names (`Hips`, `LeftUpperArm`, ...), and each clip's tracks point at `%GeneralSkeleton:<bone>`. So a clip from one file plays on any character: add the library to the character's `AnimationPlayer` (`add_animation_library("ual", library)`) and play `"ual/Walk"`.

**Bone maps** (`bone_maps/`):

| File | For | Notes |
|---|---|---|
| `ual_humanoid.tres` | The library's Unreal-mannequin names (`pelvis`, `spine_01`, `thigh_l`, ...) | |
| `vroid_humanoid.tres` | Characters on our VRoid base (`J_Bip_*`): the courier, Nightshade | Their sockets (`palm_r`, `head_top`, ...) and physics bones (`J_Sec_*`) aren't in the profile, so they keep their own names |

**The library's import settings are committed** (`UAL1_Standard.glb.import`, added with `git add -f`), though the project ignores `.import` files: its bone map lives there, and without it the library imports with its own bone names and retargets onto nothing. Commit a character's `.import` the same way when it joins.

**A new character on the VRoid base:** in its `.glb.import`, set its skeleton's `retarget/bone_map` to `vroid_humanoid.tres`. That's a `_subresources` entry: `"PATH:<root>/Armature_003/Skeleton3D": {"retarget/bone_map": Resource("res://assets/3d/animations/bone_maps/vroid_humanoid.tres")}`.

**Seeing it work:** `assets/scenes/samples/character_retarget_sample.tscn` plays the library's clips on the courier and Nightshade side by side. Their exports aren't committed (they're art's), so copy them into `assets/vfx/samples/characters/` first. The rigs are made by `tools/blender_pipeline/courier/rig/` in the art workspace.
