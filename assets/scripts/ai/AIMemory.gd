# Written by Claude (claude-opus-5-5), 2026-11-09. History: ai/CHANGELOG.md.
## What a pawn's AI has sensed, and how aware and how certain of each thing it is: numbers that rise when sensed and fade when not.
##
## A component of the pawn's AIManager. Its facts are a fact table ([member table], from [AIFactTables]): a row per sensed entity, keyed by entity
## number, with the columns [code]awareness[/code] and [code]certainty[/code] (0 to 1), [code]last_known[/code], [code]last_seen[/code],
## [code]last_checked[/code], [code]in_view_until[/code] (a deadline: awareness and certainty hold while it lasts),
## [code]threat[/code], a ticks column per interaction label ([code]attacked_me_at[/code]), and two kept apart, so the AI can check
## either: [code]hostility[/code], how much of an enemy this pawn has found the entity to be by what it sensed (its acts, damage), 0 to
## 1 and fading (suspicious from 0.3, hostile at 1); and [code]disposition[/code], how the entity's faction regards this pawn's in
## general (the team attitude table, [TeamRegistry]), counting once the entity is recognised (certainty
## [member recognise_at_certainty]) and worked out when read from [code]disposition_floor[/code] and [code]disposition_cap[/code],
## written each time the entity is sensed. Senses hand it what they noticed as an [AIStimulusBatch] ([method apply]). An entity is "certain" while its
## certainty is 1; certainty fades like awareness does, so a target out of sight long enough stops being certain. It asks for a
## decision when an entity is first sensed or becomes certain. Row indexes stay valid until the next [method forget_old], so use them
## within one tick:
## [codeblock]
## var i := pawn.ai.memory.find(entity)   # -1 when it isn't remembered
## pawn.ai.memory.awareness_at(i, tick)
## pawn.ai.memory.is_certain_at(i, tick)
## pawn.ai.memory.add_threat(entity, 5.0)
## [/codeblock]
## The table is C++ when the library is loaded ([AIFactTables]). Design: pawn spec 10.5, 10.11 and 16.6;
## docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md.
class_name AIMemory
extends Node

## Sent when an entry's certainty reaches 1 (again, after fading below it).
signal entity_became_certain(entity: Node3D)
## Sent when an entry is forgotten.
signal entity_forgotten(entity: Node3D)

## Ticks (at 60 a second) awareness stays full after an uncertain entry was last seen, before its fade starts. 300 is 5 s, so a glimpse
## that reached Alert keeps the pawn Alert long enough to look and walk over.
@export_range(0, 36000, 1, "or_greater") var uncertain_fade_delay_ticks := 300:
	set(value):
		uncertain_fade_delay_ticks = value
		_configure()
## How awareness fades after the delay for an entry last seen uncertain. Empty: a straight line to nothing over 300 ticks.
@export var uncertain_fade: FadeProfile:
	set(value):
		uncertain_fade = value
		_configure()
## The same delay for an entry last seen certain. Longer keeps a pawn searching longer after losing sight of an enemy.
@export_range(0, 36000, 1, "or_greater") var certain_fade_delay_ticks := 0:
	set(value):
		certain_fade_delay_ticks = value
		_configure()
## How awareness fades after the delay for an entry last seen certain. Empty: a straight line to nothing over 1200 ticks (20 s).
@export var certain_fade: FadeProfile:
	set(value):
		certain_fade = value
		_configure()
## Ticks certainty stays as it was after the entry was last seen, before it fades. While it's 1 the entry is certain. The defaults
## fade it as an uncertain entry's awareness fades, so glimpses add up to certain no faster than to full awareness, and a target out of
## sight stops being certain after 5 s.
@export_range(0, 36000, 1, "or_greater") var certainty_fade_delay_ticks := 300:
	set(value):
		certainty_fade_delay_ticks = value
		_configure()
## How certainty fades after its delay. Empty: a straight line to nothing over 300 ticks.
@export var certainty_fade: FadeProfile:
	set(value):
		certainty_fade = value
		_configure()
## Two sightings no more than this many ticks apart, with no missed check between, count as one continuous look, so awareness and
## certainty don't fade between them. Keep it at least as long as the senses' gap between checks.
@export_range(0, 600, 1, "or_greater") var continuous_sighting_ticks := 30

## Certainty at which an entity's team is recognised, so its team's hostility floor counts: a dim figure is "something's there" first,
## an enemy once recognised.
@export_range(0.0, 1.0, 0.01) var recognise_at_certainty := 0.5:
	set(value):
		recognise_at_certainty = value
		if table and _disposition >= 0:
			table.set_floored_threshold(_disposition, value)
## Ticks hostility gained by an act stays before it fades.
@export_range(0, 36000, 1, "or_greater") var hostility_fade_delay_ticks := 300:
	set(value):
		hostility_fade_delay_ticks = value
		_configure()
## How gained hostility fades after its delay, so suspicion calms. Empty: a straight line to nothing over 900 ticks.
@export var hostility_fade: FadeProfile:
	set(value):
		hostility_fade = value
		_configure()

## Threat added to an attacker's entry per health point of damage it does to this pawn (the StatusManager adds it); target selection
## weighs threat.
@export var threat_per_damage := 0.01

## The facts, a row per remembered entity. Read it through this node's functions, or directly by column for what they don't cover.
var table: Object = null # an AIFactTable (C++) or AIFactTableGD

## The pawn this is a part of, or null.
var pawn: Pawn = null

const AWARENESS := &"awareness"
const CERTAINTY := &"certainty"
const LAST_KNOWN := &"last_known"
const LAST_SEEN := &"last_seen"
const LAST_CHECKED := &"last_checked"
const IN_VIEW_UNTIL := &"in_view_until"
const THREAT := &"threat"
## The damage sense's label (DamageSense): its column, attacked_me_at, is the tick an entity last hit this pawn.
const ATTACKED_ME := &"attacked_me"
## What this pawn found by sensing: gained by acts, fading.
const HOSTILITY := &"hostility"
## The faction's general disposition toward this pawn's, once the entity is recognised.
const DISPOSITION := &"disposition"
## The team attitude table's floor and cap for the entity's team, written each time it's sensed; an entity that isn't a pawn keeps
## 0 and 1, so its disposition is 0.
const DISPOSITION_FLOOR := &"disposition_floor"
const DISPOSITION_CAP := &"disposition_cap"

# Column indexes, fixed once the table is made.
var _awareness := -1
var _certainty := -1
var _last_known := -1
var _last_seen := -1
var _last_checked := -1
var _in_view := -1
var _threat := -1
var _disposition := -1
var _hostility := -1
var _disposition_floor := -1
var _disposition_cap := -1
var _hostility_column: AIFactColumn = null
var _awareness_column: AIFactColumn = null
var _certainty_column: AIFactColumn = null
var _table_rate := -1 # the tick rate the table was last told
var _writer: Object = null # memory's C++ half (AIMemoryWriter), when the table is C++

## On, memory's C++ half writes what senses notice when the table is C++. Off, [method apply] does it in GDScript into whichever table
## there is: for comparison tests ([code]-- --gdscript-memory[/code]).
static var use_native_writer := true
var _order: Array = [] # a batch's stimuli, sorted by entity number: [entity number, index in the batch]; reused


func _init() -> void:
	set_process(false)
	set_physics_process(false)
	table = AIFactTables.make()
	_awareness_column = AIFactColumn.number(AWARENESS, AIFactColumn.WriteRule.ADD, 0.0, 1.0)
	_awareness_column.held_by = IN_VIEW_UNTIL
	_awareness_column.alternative_when = CERTAINTY
	_certainty_column = AIFactColumn.number(CERTAINTY, AIFactColumn.WriteRule.ADD, 0.0, 1.0)
	_certainty_column.held_by = IN_VIEW_UNTIL
	_hostility_column = AIFactColumn.number(HOSTILITY, AIFactColumn.WriteRule.ADD, 0.0, 1.0)
	_configure() # the fades first: the table keeps written ticks only for columns that fade when they're added
	_in_view = table.add_column(AIFactColumn.of_type(IN_VIEW_UNTIL, AIFactColumn.Type.TICKS))
	_certainty = table.add_column(_certainty_column)
	_awareness = table.add_column(_awareness_column)
	_last_known = table.add_column(AIFactColumn.of_type(LAST_KNOWN, AIFactColumn.Type.POSITION))
	_last_seen = table.add_column(AIFactColumn.of_type(LAST_SEEN, AIFactColumn.Type.TICKS, AIFactColumn.WriteRule.MARK_TICK))
	_last_checked = table.add_column(AIFactColumn.of_type(LAST_CHECKED, AIFactColumn.Type.TICKS, AIFactColumn.WriteRule.MARK_TICK))
	_threat = table.add_column(AIFactColumn.number(THREAT, AIFactColumn.WriteRule.ADD))
	_label_column(ATTACKED_ME) # there from the start, so a selector reads "never" before the first hit, not 0
	_hostility = table.add_column(_hostility_column)
	_disposition_floor = table.add_column(AIFactColumn.number(DISPOSITION_FLOOR))
	_disposition_cap = table.add_column(AIFactColumn.number(DISPOSITION_CAP, AIFactColumn.WriteRule.OVERWRITE, 1.0))
	# No source: the faction's floor once recognised, within its cap, and nothing a pawn gained.
	_disposition = table.add_floored_column(DISPOSITION, &"", CERTAINTY, recognise_at_certainty, DISPOSITION_FLOOR, DISPOSITION_CAP)
	table.forget_when_faded = AWARENESS


func _enter_tree() -> void:
	var ai := get_parent() as AIManager
	pawn = ai.pawn if ai else null
	if pawn == null:
		push_warning("AIMemory: its parent isn't a pawn's AIManager, so nothing will sense anything for it.")
	if _writer == null and AIFactTables.is_native(table) and ClassDB.class_exists(&"AIMemoryWriter"):
		_writer = ClassDB.instantiate(&"AIMemoryWriter")
	if _writer:
		_writer.setup(table, pawn)


func _ready() -> void:
	# A Resource export can't have a .new() default in the inspector, so the defaults are made here when empty, then the columns
	# configured once for them all (each setter would do it again).
	_configure_held = true
	if uncertain_fade == null:
		uncertain_fade = _straight_line(300)
	if certain_fade == null:
		certain_fade = _straight_line(1200)
	if certainty_fade == null:
		certainty_fade = _straight_line(300)
	if hostility_fade == null:
		hostility_fade = _straight_line(900)
	_configure_held = false
	_configure()
	if pawn:
		pawn.gameplay_event_received.connect(_on_gameplay_event)


## True if memory's C++ half writes what senses notice (the table is C++ and [member use_native_writer] is on).
func writes_natively() -> bool:
	return _writer != null and use_native_writer


## Memory's C++ half (an AIMemoryWriter), or null: the AI batcher's call writes through it ([AISenseBatch]).
func native_writer() -> Object:
	return _writer


## Tells the table the match's tick rate if it changed, as every write does first; the AI batcher calls it before its call writes.
func follow_tick_rate() -> void:
	_follow_tick_rate()


## How many entries there are.
func entry_count() -> int:
	return table.row_count()


## The entry for this entity, or -1.
func find(entity: Object) -> int:
	var number := EntityNumber.of(entity)
	return table.row_of(number) if number != EntityNumber.NONE else -1


## The entity of an entry, or null if it's been freed.
func entity_at(index: int) -> Node3D:
	return table.node_at(index) as Node3D


## Awareness of an entry at this tick, faded since it was last sensed.
func awareness_at(index: int, tick: int) -> float:
	return table.number_at(index, _awareness, tick)


## Certainty of an entry at this tick, faded since it was last sensed.
func certainty_at(index: int, tick: int) -> float:
	return table.number_at(index, _certainty, tick)


## True while the entry's certainty is 1. tick: when; -1 for the AI's current tick.
func is_certain_at(index: int, tick := -1) -> bool:
	return certainty_at(index, _tick_or_now(tick)) >= 1.0


## How much of an enemy this pawn found the entry's entity to be by sensing, 0 to 1, faded: its acts (a hit), not its faction.
func hostility_at(index: int, tick: int) -> float:
	return table.number_at(index, _hostility, tick)


## How the entry's entity's faction regards this pawn's in general (the team attitude table, as of the last time it was sensed),
## once recognised: 0 before then and for an entity without a team.
func disposition_at(index: int, tick: int) -> float:
	return table.number_at(index, _disposition, tick)


## Where the entry's entity was last sensed.
func last_known_position_at(index: int) -> Vector3:
	return table.position_at(index, _last_known)


## Ticks since the entry's entity was last seen; [constant AIInputs.FAR] if it never was (only heard, or felt as a hit).
func ticks_since_seen_at(index: int, tick: int) -> int:
	var seen: int = table.ticks_at(index, _last_seen)
	return tick - seen if seen >= 0 else int(AIInputs.FAR)


## The entry's threat (see [method add_threat]).
func threat_at(index: int) -> float:
	return table.number_at(index, _threat, 0)


## Ticks since a sense last checked this entity, or fallback if it isn't remembered.
func ticks_since_checked(entity: Object, tick: int, fallback: int) -> int:
	var index := find(entity)
	return fallback if index < 0 else tick - table.ticks_at(index, _last_checked)


## Applies what senses noticed: each stimulus in entity-number order, then each miss. A sensed entity gains awareness and certainty
## (an entry already certain refills its awareness) and its last known position; seen (sight), it also moves the ticks it was last
## seen and checked and holds in view for [member continuous_sighting_ticks], while heard or felt it does neither, and its position
## only replaces one from a sighting once that's out of view. A stimulus's label ([code]attacked_me[/code]) marks the tick in the
## column [code]<label>_at[/code]. A missed entity is checked and no longer in view. Wakes a decision for a new entry or one that became
## certain, and sends [signal entity_became_certain].
func apply(batch: AIStimulusBatch, tick: int) -> void:
	_follow_tick_rate()
	if writes_natively():
		var result: Array = _writer.apply(batch, tick, TickDriver.ticks_at_rate(continuous_sighting_ticks), pawn.team if pawn else 0, pawn != null)
		_after_apply(result[0], result[1])
		return
	var added := false
	var became_certain: Array[Node3D] = []
	_order.clear()
	for i in batch.size():
		_order.append([batch.entities[i], i])
	_order.sort() # by entity number, then place: the order a sense found them in never matters
	var continuous := TickDriver.ticks_at_rate(continuous_sighting_ticks)
	for entry: Array in _order:
		var i: int = entry[1]
		var seen := batch.seen[i] != 0
		var row: int = table.row_of(entry[0])
		var node := instance_from_id(batch.instance_ids[i]) if batch.instance_ids[i] != 0 and is_instance_id_valid(batch.instance_ids[i]) else null
		if row < 0:
			row = table.add_row(entry[0], node)
			added = true
		var was_certain: bool = table.number_at(row, _certainty, tick) >= 1.0
		table.write_number(row, _certainty, batch.certainty_gains[i], tick) # first: awareness picks its fade by certainty
		var certain: bool = table.number_at(row, _certainty, tick) >= 1.0
		table.write_number(row, _awareness, 1.0 if certain else batch.awareness_gains[i], tick)
		# A rough position (heard, felt) never replaces a sighting's while it's in view.
		if seen or tick > table.ticks_at(row, _in_view):
			table.write_position(row, _last_known, batch.positions[i])
		if seen:
			table.write_ticks(row, _last_seen, tick, tick)
			table.write_ticks(row, _last_checked, tick, tick)
			table.write_ticks(row, _in_view, tick + continuous, tick)
		if batch.hostility_gains[i] > 0.0:
			table.write_number(row, _hostility, batch.hostility_gains[i], tick)
		if pawn and batch.team_known[i] != 0:
			table.write_number(row, _disposition_floor, TeamRegistry.hostility_floor(pawn.team, batch.teams[i]), tick)
			table.write_number(row, _disposition_cap, TeamRegistry.hostility_cap(pawn.team, batch.teams[i]), tick)
		var label := batch.labels[i]
		if label != &"":
			table.write_ticks(row, _label_column(label), tick, tick)
		if certain and not was_certain and node is Node3D:
			became_certain.append(node)
	for i in batch.missed.size():
		var row: int = table.row_of(batch.missed[i])
		if row >= 0:
			table.write_ticks(row, _last_checked, tick, tick)
			table.write_ticks(row, _in_view, -1, tick)
	_after_apply(added, became_certain)


## Sight's full pass from the sensing job's result, all in C++ ([code]AIMemoryWriter.apply_sight[/code]): what SightSense's GDScript
## pass and [method apply] do together. False if memory's C++ half isn't there or the job had no result, so the pass runs in GDScript.
func apply_sight(job: Object, sight_settings: PackedFloat64Array, notices: int, tick: int) -> bool:
	if not writes_natively() or pawn == null:
		return false
	_follow_tick_rate()
	var result: Array = _writer.apply_sight(job, sight_settings, notices, SightGeometryFeeder.get_geometry(), tick,
		TickDriver.ticks_at_rate(continuous_sighting_ticks), pawn.team)
	if result.is_empty():
		return false
	_after_apply(result[0], result[1])
	return true


## Sight's refresh of one target in C++ ([code]AIMemoryWriter.refresh_sight[/code]): what [method SightSense.refresh]'s GDScript check
## and [method apply] do together, without a stimulus batch. False if memory's C++ half isn't there, so the refresh runs in GDScript.
func refresh_sight(target: Pawn, eye_yaw: float, sight_settings: PackedFloat64Array, notices: int, detectability: float, tick: int) -> bool:
	if not writes_natively() or pawn == null:
		return false
	_follow_tick_rate()
	var result: Array = _writer.refresh_sight(target, target.entity_number(), eye_yaw, sight_settings, notices, detectability,
		SightGeometryFeeder.get_geometry(), tick, TickDriver.ticks_at_rate(continuous_sighting_ticks), pawn.team)
	if result.is_empty():
		return false
	_after_apply(result[0], result[1])
	return true


## Hearing's full pass in C++ ([code]AIMemoryWriter.apply_hearing[/code]): footsteps of the candidates, then the noises (sources
## already checked: foes that can be heard; their entity numbers and, for pawns, teams given with them, since a source may be any node).
## False if memory's C++ half isn't there, so the pass runs in GDScript.
func apply_hearing(candidates: Array, noise_ids: PackedInt64Array, noise_positions: PackedVector3Array, noise_loudness: PackedFloat64Array,
		noise_numbers: PackedInt64Array, noise_teams: PackedInt64Array, noise_team_known: PackedByteArray,
		hearing: PackedFloat64Array, notices: int, from_tick: int, tick: int, salt: int) -> bool:
	if not writes_natively() or pawn == null or pawn.ai == null:
		return false
	_follow_tick_rate()
	var result: Array = _writer.apply_hearing(candidates, noise_ids, noise_positions, noise_loudness, noise_numbers, noise_teams,
		noise_team_known, hearing, notices, from_tick, tick,
		salt, pawn.ai.effective_seed(), pawn.entity_number(), TickDriver.get_tick_rate(), TickDriver.ticks_at_rate(continuous_sighting_ticks),
		pawn.team)
	_after_apply(result[0], result[1])
	return true


## The same pass with the candidates straight from the sensing job's result ([code]AIMemoryWriter.apply_hearing_from_job[/code]): no
## candidate list from GDScript, and each one's entity number from the job. False if memory's C++ half isn't there or the job has no
## result for this pawn and tick, so the pass runs as [method apply_hearing] or in GDScript.
func apply_hearing_from_job(job: Object, noise_ids: PackedInt64Array, noise_positions: PackedVector3Array,
		noise_loudness: PackedFloat64Array, noise_numbers: PackedInt64Array, noise_teams: PackedInt64Array,
		noise_team_known: PackedByteArray, hearing: PackedFloat64Array, notices: int, from_tick: int, tick: int, salt: int) -> bool:
	if not writes_natively() or pawn == null or pawn.ai == null:
		return false
	_follow_tick_rate()
	var result: Array = _writer.apply_hearing_from_job(job, noise_ids, noise_positions, noise_loudness, noise_numbers, noise_teams,
		noise_team_known, hearing, notices, from_tick, tick,
		salt, pawn.ai.effective_seed(), pawn.entity_number(), TickDriver.get_tick_rate(), TickDriver.ticks_at_rate(continuous_sighting_ticks),
		pawn.team)
	if result.is_empty():
		return false
	_after_apply(result[0], result[1])
	return true


# After applying: wake a decision for a new entry or one that became certain, and say which became certain.
func _after_apply(added: bool, became_certain: Array) -> void:
	if added or not became_certain.is_empty():
		if pawn and pawn.ai:
			pawn.ai.request_decision()
	for entity: Variant in became_certain:
		entity_became_certain.emit(entity)


## One sense saw this entity at this tick: gain to its awareness and its certainty. For tests and scripts; senses use [method apply].
func record_sighting(entity: Node3D, gain: float, tick: int, position: Vector3) -> void:
	var batch := AIStimulusBatch.new()
	batch.add(entity, gain, gain, position)
	apply(batch, tick)


## A sense checked this entity at this tick and didn't see it. For tests and scripts; senses use [method apply].
func record_check(entity: Node, tick: int) -> void:
	var batch := AIStimulusBatch.new()
	batch.add_miss(entity)
	apply(batch, tick)


# Damage taken from someone else adds threat to them (threat_per_damage for each point of Health), if they're remembered.
func _on_gameplay_event(event: GameplayEventData) -> void:
	if event.tag == Tags.EVENT.DAMAGE_TAKEN and is_instance_valid(event.instigator) and event.instigator != pawn:
		add_threat(event.instigator, event.magnitude * threat_per_damage)


## Adds threat to an entity's entry, if it's remembered; threat never goes below 0. Game mechanics call this, such as damage dealt.
func add_threat(entity: Object, amount: float) -> void:
	var index := find(entity)
	if index >= 0:
		table.write_number(index, _threat, amount, 0)


## Forgets entries whose awareness has faded out or whose entity is gone or dead. The sensing manager calls this on each full pass.
func forget_old(tick: int) -> void:
	_follow_tick_rate()
	if not entity_forgotten.has_connections():
		table.forget(tick) # nobody asks which went, so there's no need to find their nodes first
		return
	var nodes: Array = [] # their nodes, found before the rows go
	for row in table.row_count():
		nodes.append(table.node_at(row))
	var removed: PackedInt64Array = table.forget(tick)
	if removed.is_empty():
		return
	for node: Variant in nodes:
		if is_instance_valid(node) and find(node) < 0:
			entity_forgotten.emit(node)


## The entry with the highest awareness now, or -1. Ties go to the nearer last known position, then the lower entity number.
func most_aware_index(tick: int) -> int:
	var from := pawn.global_position if pawn else Vector3.ZERO
	var best := -1
	var best_awareness := -1.0
	var best_distance := INF
	for row in table.row_count():
		var awareness := awareness_at(row, tick)
		var distance := from.distance_squared_to(last_known_position_at(row))
		if awareness > best_awareness + 0.000001 or (absf(awareness - best_awareness) <= 0.000001
				and (distance < best_distance or (distance == best_distance and table.entity_at(row) < table.entity_at(best)))):
			best = row
			best_awareness = awareness
			best_distance = distance
	return best


## Forgets everything.
func clear() -> void:
	table.clear()


# --- Internals ---


# The ticks column for an interaction label, <label>_at (attacked_me_at), made the first time it's marked. Selectors read it as ticks
# since (target/attacked_me_at).
func _label_column(label: StringName) -> int:
	var column_name := StringName(String(label) + "_at")
	var column: int = table.column_index(column_name)
	if column < 0:
		column = table.add_column(AIFactColumn.of_type(column_name, AIFactColumn.Type.TICKS, AIFactColumn.WriteRule.MARK_TICK))
	return column


# The C++ table keeps the rate it was made at; a match that changes the rate afterwards tells it here.
func _follow_tick_rate() -> void:
	var rate := TickDriver.get_tick_rate()
	if rate != _table_rate:
		_table_rate = rate
		table.set_tick_rate(rate)


func _tick_or_now(tick: int) -> int:
	if tick >= 0:
		return tick
	return pawn.ai.current_tick if pawn and pawn.ai else TickDriver.tick


var _configure_held := false # setting several settings at once: configured once at the end


# Puts the fade settings on the columns. Runs whenever one changes, so the inspector or code can tune them while the game runs.
func _configure() -> void:
	if _awareness_column == null or _configure_held:
		return
	_awareness_column.fade = uncertain_fade if uncertain_fade else _straight_line(300)
	_awareness_column.fade_delay_ticks = uncertain_fade_delay_ticks
	_awareness_column.alternative_fade = certain_fade if certain_fade else _straight_line(1200)
	_awareness_column.alternative_fade_delay_ticks = certain_fade_delay_ticks
	_certainty_column.fade = certainty_fade if certainty_fade else _straight_line(300)
	_certainty_column.fade_delay_ticks = certainty_fade_delay_ticks
	_hostility_column.fade = hostility_fade if hostility_fade else _straight_line(900)
	_hostility_column.fade_delay_ticks = hostility_fade_delay_ticks
	if table:
		table.refresh_columns() # the C++ table reads column settings when told; the GDScript one reads them live


# A LINEAR FadeProfile from full to nothing over this many ticks: the default fades.
static func _straight_line(ticks: int) -> FadeProfile:
	var profile := FadeProfile.new()
	profile.mode = FadeProfile.Mode.LINEAR
	profile.fade_ticks = ticks
	return profile
