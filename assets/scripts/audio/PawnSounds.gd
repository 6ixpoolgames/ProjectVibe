# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## What a pawn sounds like: a sound per ability (by the ability's node name, as in the pawn scene: MeleeAttack, Jump, Dash), and for
## being hit, dying and footsteps. [PawnAudio] plays it for every pawn. Data, so a game swaps the whole set.
class_name PawnSounds
extends Resource

## A sound for each ability, by its node name. An ability not listed is silent.
@export var abilities: Dictionary[StringName, SoundDefinition] = {}
## Played when a hit lands on the pawn (its Health goes down).
@export var hit: SoundDefinition
## Played when the pawn dies.
@export var death: SoundDefinition
## Played every stride while the pawn moves on the ground.
@export var footstep: SoundDefinition
## How far the pawn goes between footsteps, in metres, walking.
@export_range(0.3, 4.0, 0.05, "suffix:m") var stride := 1.4
## Below this speed (m/s) it's standing, and makes no footsteps.
@export_range(0.0, 3.0, 0.05, "suffix:m/s") var footstep_min_speed := 0.6


## The sound for an ability by its node name, or null.
func for_ability(ability_name: StringName) -> SoundDefinition:
	return abilities.get(ability_name)
