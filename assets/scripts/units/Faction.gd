# Written by Claude (claude-opus-5-5), 2026-11-29. History: units/CHANGELOG.md.
## A side in the game (red goblins, the players' soldiers): its team number, the units it fields, and how it regards the other factions
## in general.
##
## A designer resource. Spawning with a faction ([method SpawnManager.spawn_unit]) sets the pawn's team. Its [member dispositions] go
## into the team attitude table ([TeamRegistry]) while the faction is in play: the general disposition its members' memories read
## ([code]target/disposition[/code]), kept apart from the hostility each pawn finds by what it senses. No look: that's the graphics
## pass. Its resource UID names it on the network. Design: pawn spec 16.3; docs/pawn/UNITS_PROPOSAL.md, "Factions and spawn lists".
class_name Faction
extends Resource

## Its name, for readouts.
@export var display_name := ""
## Its team number: what pawns, hits and sensing compare.
@export var team := 0
## The units it fields by default, for a spawner that names only the faction.
@export var spawn_list: SpawnList
## The look its units are drawn with, over their definitions' own ([CharacterLook]). Empty: theirs.
@export var look: CharacterLook
## How it regards other factions: each a [TeamAttitude] with this faction's team as [member TeamAttitude.team]. Pairs not listed keep
## the default (the same team friendly, other teams hostile).
@export var dispositions: Array[TeamAttitude] = []


## The faction with this resource UID, or null: how a client finds a spawned pawn's faction.
static func from_uid(uid: int) -> Faction:
	return PawnDefinition._load_uid(uid) as Faction


## Puts its dispositions into the team attitude table, now. [method TeamRegistry.bring_into_play] (the first time one of its pawns
## spawns) rebuilds the whole table in a fixed order instead, so this is for a game setting a faction's attitudes by hand.
func apply_dispositions() -> void:
	for entry in dispositions:
		if entry:
			TeamRegistry.set_attitude(team, entry.other_team, entry.hostility_floor, entry.hostility_cap, entry.both_ways)
