# Written by Claude (claude-opus-5-5), 2026-11-16. History: game_mode/CHANGELOG.md.
## How many pawns are on each team, kept current as pawns enter and leave the tree and change team.
##
## A module of GameMode (GameMode.team_registry). AI sensing asks it whether anyone is on another team at all, and skips looking when
## nobody is (pawn spec 10.4). It counts the pawns in Pawn.GROUP when it starts, then follows the tree's node_added and node_removed
## and each pawn's team_changed. Without this module nothing breaks: sensing just looks every time.
## [br]
## It also holds the [b]team attitude table[/b]: how each team sees each other, as the floor and the cap of an AI's hostility
## ([TeamAttitude]). Static, so senses, hits and memory ask it whether the module is there or not ([method is_friendly],
## [method is_hostile], [method hostility_floor], [method hostility_cap]); [member attitudes] fills it when the module starts. Without
## an entry, the same team is friendly and other teams are hostile, which is how teams worked before the table.
## Design: pawn spec 10.4; docs/pawn/MEMORY_AND_SENSES_PROPOSAL.md, "Attitude and hostility".
class_name TeamRegistry
extends GameModeModule

## The team attitude table's entries, put in when the module starts. Pairs not listed keep the default.
@export var attitudes: Array[TeamAttitude] = []

## Goes up by one whenever the attitude table changes. The C++ copy (AIMemoryWriter's, for memory and sight) is sent each change.
static var attitude_version := 0

static var _table := {} # Vector2i(team, other team) -> Vector2(floor, cap)
static var _in_play: Array[Faction] = [] # factions whose dispositions are in the table
static var _base: Array[TeamAttitude] = [] # the module's own attitudes, put in before any faction's

var _counts := {} # team -> how many pawns in the tree are on it
var _watched := {} # pawn instance id -> true, for pawns counted and connected


func _init() -> void:
	# No per-frame work: it works from signals.
	set_process(false)
	set_physics_process(false)


func _on_module_added(game_mode: GameModeSingleton) -> void:
	game_mode.team_registry = self
	# A new game: the last one's factions are out of play.
	_in_play.clear()
	_base.assign(attitudes.filter(func(entry: TeamAttitude) -> bool: return entry != null))
	_rebuild()
	# A new level is a new match: its factions come into play again as their pawns spawn.
	if not get_tree().scene_changed.is_connected(_on_scene_changed):
		get_tree().scene_changed.connect(_on_scene_changed)
	_counts.clear()
	_watched.clear()
	# Every pawn as it joins and leaves, and at once every pawn already there (EntityRegistry).
	EntityRegistry.subscribe(self, EntityRegistry.Order.TEAMS, true)


func _on_module_removed(game_mode: GameModeSingleton) -> void:
	game_mode.team_registry = null
	EntityRegistry.unsubscribe(self)
	if get_tree().scene_changed.is_connected(_on_scene_changed):
		get_tree().scene_changed.disconnect(_on_scene_changed)


func _on_scene_changed() -> void:
	_in_play.clear()
	_rebuild()


# --- The team attitude table ---


## Sets how team sees other_team: hostility starts at hostility_from once recognised and never passes hostility_most (both 0 to 1). both_ways: other_team
## sees team the same way.
static func set_attitude(team: int, other_team: int, hostility_from: float, hostility_most: float, both_ways := true) -> void:
	var value := Vector2(clampf(hostility_from, 0.0, 1.0), clampf(hostility_most, 0.0, 1.0))
	value.x = minf(value.x, value.y)
	_table[Vector2i(team, other_team)] = value
	if both_ways:
		_table[Vector2i(other_team, team)] = value
	attitude_version += 1
	_send_to_native()


## A faction's dispositions go into the table, the first time one of its pawns spawns (on every machine: NetworkSession does it as it
## builds the pawn). Later calls do nothing, until [method reset_attitudes].
static func bring_into_play(faction: Faction) -> void:
	if faction == null or _in_play.has(faction):
		return
	_in_play.append(faction)
	_rebuild()


# The table from scratch: the module's attitudes, then every faction in play in a fixed order (by its file, then name, then team),
# so it comes out the same whatever order factions arrived in. A client is shown factions as their pawns come near, in another order
# than the server spawned them; where two disagree on a pair, the later in this order wins on every machine.
static func _rebuild() -> void:
	_table.clear()
	for entry in _base:
		_put(entry.team, entry.other_team, entry.hostility_floor, entry.hostility_cap, entry.both_ways)
	var ordered := _in_play.duplicate()
	ordered.sort_custom(func(a: Faction, b: Faction) -> bool:
		return [a.resource_path, a.display_name, a.team] < [b.resource_path, b.display_name, b.team])
	for faction: Faction in ordered:
		for entry in faction.dispositions:
			if entry:
				_put(faction.team, entry.other_team, entry.hostility_floor, entry.hostility_cap, entry.both_ways)
	attitude_version += 1
	_send_to_native()


static func _put(team: int, other_team: int, hostility_from: float, hostility_most: float, both_ways: bool) -> void:
	var value := Vector2(clampf(hostility_from, 0.0, 1.0), clampf(hostility_most, 0.0, 1.0))
	value.x = minf(value.x, value.y)
	_table[Vector2i(team, other_team)] = value
	if both_ways:
		_table[Vector2i(other_team, team)] = value


## The factions whose dispositions are in the table now.
static func get_factions_in_play() -> Array[Faction]:
	return _in_play.duplicate()


## Back to the default for every pair: the same team friendly, other teams hostile. Factions come into play again at their next spawn.
static func reset_attitudes() -> void:
	_in_play.clear()
	_base.clear()
	_table.clear()
	attitude_version += 1
	_send_to_native()


# The C++ copy, with the same numbers (the table's Vector2 rounds them to 32-bit floats, and so does the copy, from them).
static func _send_to_native() -> void:
	if not ClassDB.class_exists(&"AIMemoryWriter"):
		return
	var teams := PackedInt64Array()
	var floors := PackedFloat64Array()
	var caps := PackedFloat64Array()
	for pair: Vector2i in _table:
		teams.append(pair.x)
		teams.append(pair.y)
		floors.append(_table[pair].x)
		caps.append(_table[pair].y)
	ClassDB.class_call_static(&"AIMemoryWriter", &"set_team_attitudes", teams, floors, caps)


## The hostility team's AI starts at towards other_team, once recognised.
static func hostility_floor(team: int, other_team: int) -> float:
	var known: Variant = _table.get(Vector2i(team, other_team))
	if known != null:
		return (known as Vector2).x
	return 0.0 if team == other_team else 1.0


## The most hostility team's AI can have towards other_team.
static func hostility_cap(team: int, other_team: int) -> float:
	var known: Variant = _table.get(Vector2i(team, other_team))
	if known != null:
		return (known as Vector2).y
	return 0.0 if team == other_team else 1.0


## True if team never turns on other_team (its cap is 0): its allies, for hits and senses.
static func is_friendly(team: int, other_team: int) -> bool:
	return hostility_cap(team, other_team) <= 0.0


## True if team is hostile to other_team from the start (its floor is 1).
static func is_hostile(team: int, other_team: int) -> bool:
	return hostility_floor(team, other_team) >= 1.0


## How many pawns in the tree are on this team.
func count_on_team(team: int) -> int:
	return _counts.get(team, 0)


## How many pawns in the tree are on any team but this one. AI sensing skips looking when it's 0.
func count_not_on_team(team: int) -> int:
	var total := 0
	for each_team: int in _counts:
		if each_team != team:
			total += _counts[each_team]
	return total


## Every team with pawns on it, and how many: a copy, so changing it changes nothing here.
func get_counts() -> Dictionary:
	return _counts.duplicate()


## [EntityRegistry]: a pawn joined, so its team counts it.
func entity_joined(entity: Node) -> void:
	_add(entity as Pawn)


## [EntityRegistry]: a pawn left.
func entity_left(node: Node) -> void:
	if not (node is Pawn) or not _watched.has(node.get_instance_id()):
		return
	_watched.erase(node.get_instance_id())
	var pawn := node as Pawn
	_change(pawn.team, -1)
	if pawn.team_changed.is_connected(_on_team_changed):
		pawn.team_changed.disconnect(_on_team_changed)


func _add(pawn: Pawn) -> void:
	if _watched.has(pawn.get_instance_id()):
		return
	_watched[pawn.get_instance_id()] = true
	_change(pawn.team, 1)
	pawn.team_changed.connect(_on_team_changed)


func _on_team_changed(_pawn: Pawn, old_team: int, new_team: int) -> void:
	_change(old_team, -1)
	_change(new_team, 1)


func _change(team: int, by: int) -> void:
	var count: int = _counts.get(team, 0) + by
	if count <= 0:
		_counts.erase(team)
	else:
		_counts[team] = count
