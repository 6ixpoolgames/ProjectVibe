# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## A set of cues: ability name -> the [VfxCueDefinition] it plays when it starts, and cue tag -> what it plays when
## [signal GameplayCues.fired] sends that tag. Either maps to one definition or an array of them. [VfxManager] loads the base set
## (every pawn's dash, parry and guard, heavy attacks, the bolt's cast) by default; a game adds its own sets, or replaces the base one.
class_name VfxCueSet
extends Resource

## Ability name (the ability node's name, as AbilityManager.get_abilities() gives it) -> a [VfxCueDefinition], or an array of them.
@export var cues: Dictionary = {}
## Cue tag (an ability's start_cue or end_cue, a clip marker's cue, a status effect's applied or removed cue) -> a
## [VfxCueDefinition], or an array of them.
@export var tags: Dictionary = {}
