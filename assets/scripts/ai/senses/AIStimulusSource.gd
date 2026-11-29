# Written by Claude (claude-opus-5-5), 2026-11-29. History: ai/CHANGELOG.md.
## What senses can notice about the entity it's on: whether it can be seen or heard, how loud it is, and its footsteps.
##
## Optional: a pawn without one is seen and heard with the defaults below, as Unreal registers every pawn as a stimulus source by
## default. Add a node of this class named [code]AIStimulusSource[/code] under the pawn to change them (a ghost nobody hears, a
## heavy brute that's loud). How visible it is stays the Detectability stat. Footsteps aren't sent by the pawn: a listener's hearing
## works out, from the pawn's speed, whether a step fell since it last listened, on a fixed schedule per entity number, so walking
## costs nothing until someone is near enough to hear. Senses ask through the static functions, which give the defaults for an entity
## without one. Design: docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Hearing" and "AIStimulusSource".
class_name AIStimulusSource
extends Node

## Sight can notice it.
@export var seen := true
## Hearing can notice its noises and footsteps.
@export var heard := true
## Every noise it makes is this many times as loud.
@export_range(0.0, 10.0, 0.05, "or_greater") var loudness := 1.0
## It makes footsteps while moving.
@export var footsteps := true
## Ticks (at 60 a second) between footsteps while walking.
@export_range(1, 600, 1, "or_greater") var walk_step_ticks := WALK_STEP_TICKS
## Ticks between footsteps while sprinting.
@export_range(1, 600, 1, "or_greater") var sprint_step_ticks := SPRINT_STEP_TICKS
## A walking footstep's loudness: heard within 15 m at 1.
@export_range(0.0, 10.0, 0.05, "or_greater") var walk_loudness := WALK_LOUDNESS
## A sprinting footstep's loudness.
@export_range(0.0, 10.0, 0.05, "or_greater") var sprint_loudness := SPRINT_LOUDNESS
## Flat speed, in metres a second, above which it's moving (and makes footsteps).
@export_range(0.0, 20.0, 0.1, "or_greater") var moving_speed := MOVING_SPEED
## Flat speed above which its footsteps are a sprint's. Between the default walk (5) and sprint (9).
@export_range(0.0, 50.0, 0.1, "or_greater") var sprint_speed := SPRINT_SPEED

## The node name senses look for under an entity.
const NODE_NAME := ^"AIStimulusSource"
## The defaults, for an entity without one.
const WALK_STEP_TICKS := 30
const SPRINT_STEP_TICKS := 20
const WALK_LOUDNESS := 1.0
const SPRINT_LOUDNESS := 1.5
const MOVING_SPEED := 0.5
const SPRINT_SPEED := 7.0


## The entity's own stimulus source, or null (then the defaults apply).
static func of(entity: Node) -> AIStimulusSource:
	return entity.get_node_or_null(NODE_NAME) as AIStimulusSource if entity else null


## True if sight can notice the entity.
static func can_be_seen(entity: Node) -> bool:
	var own := of(entity)
	return own == null or own.seen


## True if hearing can notice the entity.
static func can_be_heard(entity: Node) -> bool:
	var own := of(entity)
	return own == null or own.heard


## How many times as loud the entity's noises are.
static func loudness_of(entity: Node) -> float:
	var own := of(entity)
	return own.loudness if own else 1.0


## The loudness of a footstep the entity took in the ticks after from_tick up to to_tick, or 0 if it took none: moving, on its
## schedule (offset by its entity number, so a crowd doesn't step together). speed: its flat speed now.
static func footstep_between(entity: Node, entity_number: int, speed: float, from_tick: int, to_tick: int) -> float:
	var own := of(entity)
	if own and (not own.footsteps or not own.heard):
		return 0.0
	if speed <= (own.moving_speed if own else MOVING_SPEED) or to_tick <= from_tick:
		return 0.0
	var sprinting := speed > (own.sprint_speed if own else SPRINT_SPEED)
	var step_ticks: int
	var step_loudness: float
	if sprinting:
		step_ticks = own.sprint_step_ticks if own else SPRINT_STEP_TICKS
		step_loudness = own.sprint_loudness if own else SPRINT_LOUDNESS
	else:
		step_ticks = own.walk_step_ticks if own else WALK_STEP_TICKS
		step_loudness = own.walk_loudness if own else WALK_LOUDNESS
	var every := maxi(1, TickDriver.ticks_at_rate(step_ticks))
	# A step falls on each tick where (tick + entity_number) is a multiple of every; one fell if the count changed across the window.
	if floori(float(to_tick + entity_number) / every) == floori(float(from_tick + entity_number) / every):
		return 0.0
	return step_loudness * (own.loudness if own else 1.0)
