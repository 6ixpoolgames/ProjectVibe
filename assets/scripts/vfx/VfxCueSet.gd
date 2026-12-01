# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## A set of ability cues: ability name -> the [VfxCueDefinition] it plays when it starts, or an array of them. [VfxManager] loads
## the base set (every pawn's dash, parry and guard, heavy attacks) by default; a game adds its own sets, or replaces the base one.
class_name VfxCueSet
extends Resource

## Ability name (the ability node's name, as AbilityManager.get_abilities() gives it) -> a [VfxCueDefinition], or an array of them.
@export var cues: Dictionary = {}
