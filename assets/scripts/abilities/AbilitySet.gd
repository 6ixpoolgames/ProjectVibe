# Written by Claude (claude-opus-5-5), 2026-11-29. History: abilities/CHANGELOG.md.
## A set of abilities a designer combines (movement, sword, bow), each a premade ability scene or an [AbilityDefinition], granted
## together by a source ([method AbilityManager.grant_set]) and revoked together ([method AbilityManager.revoke_set]). A
## [PawnDefinition] lists the sets its unit starts with; a pickup or a perk would grant its own. Two entries with the same name: the
## later one replaces the earlier. Design: pawn spec 16.3; docs/pawn/UNITS_PROPOSAL.md.
class_name AbilitySet
extends Resource

## The abilities, each a premade scene (its root an ability) or an ability definition.
@export var abilities: Array[Resource] = []
