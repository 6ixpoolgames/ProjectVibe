# Written by Claude (claude-opus-5-5), 2026-11-29. History: steps/CHANGELOG.md.
## Gives the pawn tags while it runs: "aiming", "in cover", "taunting", for other behaviours, abilities and conditions to read.
##
## The pawn owns [member tags] (through [OwnedTags], as a source of its own) from the moment it starts until it stops, however it
## stops. By default it only goes along ([member Step.keeps_owner_running] off), so it lasts as long as its run does, or
## [member Step.length_ticks] if set. For AI behaviours: in an ability, a rollback doesn't put its tags back (abilities give tags
## through their categories instead). Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Steps that use memory".
class_name GrantTagStep
extends Step

## The tags the pawn owns while it runs.
@export var tags: Array[StringName] = []


func _init() -> void:
	super()
	keeps_owner_running = false


func enter() -> void:
	if pawn and pawn.owned_tags:
		pawn.owned_tags.set_source(self, tags)


func tick(_dt: float) -> Status:
	return Status.RUNNING # until its length ends or its run does


func exit(_reason: String) -> void:
	if pawn and pawn.owned_tags:
		pawn.owned_tags.clear_source(self)
