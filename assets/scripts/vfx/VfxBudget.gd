# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## A budget class for visual effects (Niagara's effect types): how many of its cues play at once, how far away they're drawn, and
## what gives when it's full.
##
## Every [VfxCueDefinition] names one. [VfxManager] starts with hero, combat, ambient and footstep classes; a game can replace them.
## Measured costs (tools/vfx/measure.sh): 0.06 to 0.18 ms of frame time per playing effect, so 30 combat effects cost about 3 ms.
class_name VfxBudget
extends Resource

## What cue definitions call it.
@export var name: StringName = &"combat"
## The most of its cues playing at once.
@export_range(0, 512, 1) var max_live := 24
## Cues further than this from the camera aren't played, in metres. 0: any distance.
@export var max_distance := 60.0
## When it's full: skip the new cue, or end its oldest to make room.
@export_enum("Skip the newest:0", "End the oldest:1") var when_full := 1
## When the manager's overall cap is reached, cues of the lowest priority end first.
@export var priority := 1


static func make(class_name_: StringName, live: int, distance: float, full: int, rank: int) -> VfxBudget:
	var budget := VfxBudget.new()
	budget.name = class_name_
	budget.max_live = live
	budget.max_distance = distance
	budget.when_full = full
	budget.priority = rank
	return budget
