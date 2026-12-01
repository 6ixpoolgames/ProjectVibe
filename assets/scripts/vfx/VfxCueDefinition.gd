# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## What one gameplay moment looks like: the visual effect a cue plays, where it sits and how it ends (Unreal's GameplayCue).
##
## Gameplay never spawns effects itself. It says a cue happened (an ability started, a hit landed), and [VfxManager] looks up the
## cue's definition and plays it on the machines that draw. One definition serves every pawn that uses the cue: the manager binds
## its socket to each pawn's own body and scales it to each pawn's height.
class_name VfxCueDefinition
extends Resource

## The effect file (a .vfx.json, VFX_STANDARDS.md).
@export_file("*.json") var effect := ""
## A socket on the pawn (palm_l, palm_r, foot_l, foot_r, chest, head_top, weapon) that the effect's point of the same name follows.
## If the effect has no point of that name, the whole effect sits on the socket. Empty: the effect sits at the pawn's feet.
@export var socket: StringName = &""
## The budget class it counts against ([VfxBudget]): how many may play at once and how far away they're drawn.
@export var budget: StringName = &"combat"
## On: the effect holds (its sustain loop) until [method VfxManager.release]. Off: it plays once and ends by itself.
@export var held := false
## On: the effect moves with the pawn. Off: it stays in the world where it started (an impact, a ground seal).
@export var follows_source := true
## On: the effect wraps the pawn's body (a shield, an aura, a ground circle), so it's scaled by the pawn's height over the 1.60 m
## reference character (VFX_STANDARDS.md section 3).
@export var wraps_body := false
## Moves the effect from where it would sit, in the pawn's space (metres; -z is the pawn's front).
@export var offset := Vector3.ZERO
