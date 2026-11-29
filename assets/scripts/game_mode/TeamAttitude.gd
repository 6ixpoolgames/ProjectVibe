# Written by Claude (claude-opus-5-5), 2026-11-29. History: game_mode/CHANGELOG.md.
## How one team sees another: the floor and the cap of an AI's hostility towards it (Unreal's team attitude, as numbers).
##
## A designer resource, listed on the [TeamRegistry] module ([member TeamRegistry.attitudes]). Hostility runs from 0 to 1: suspicious
## from 0.3, hostile at 1. The floor is where it starts once the AI recognises the other's team; the cap is the most it can reach.
## Without an entry, the same team is friendly (0, 0) and other teams hostile (1, 1). A neutral pair is (0, 1): it never starts hostile
## but can become so, through what it does (a hit). Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Attitude and hostility".
class_name TeamAttitude
extends Resource

## The team looking.
@export var team := 0
## The team looked at.
@export var other_team := 1
## Hostility it starts at, once recognised.
@export_range(0.0, 1.0, 0.05) var hostility_floor := 0.0
## The most hostility can reach: 0 never hostile, not even suspicious (friends), 1 can become hostile.
@export_range(0.0, 1.0, 0.05) var hostility_cap := 1.0
## Also sets how other_team sees team, the same way.
@export var both_ways := true
