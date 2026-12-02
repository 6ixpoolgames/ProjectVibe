# Written by Claude (claude-opus-5-5), 2026-12-01. History: ui/CHANGELOG.md.
## The HUD over pawns in the world: a nameplate on each ([Nameplates]) and floating numbers for the damage and healing they take
## ([FloatingCombatText]). A module of GameMode; it puts both on the HUD ([method UIManagerSingleton.hud]).
## [br][br]
## It works from what every machine has: a pawn's Health going down is damage, up is healing, so a client shows hits as the
## server's snapshots bring them. Hits of at least [member heavy_hit_share] of a pawn's Health show as heavy (the critical style); a
## game that reports real critical hits calls [method FloatingCombatText.show_number] itself. Pawns farther than
## [member watch_range] from the camera aren't watched. The pawn this machine's player drives gets no plate (its Health is the HUD's).
class_name PawnWorldHUD
extends GameModeModule

## The meta a game sets on a pawn to name it on its plate ([code]pawn.set_meta(PawnWorldHUD.NAME_META, "Nightshade")[/code]), over
## its definition's name.
const NAME_META := &"display_name"

## Which pawns get a nameplate.
enum Plates { OTHERS, NONE }

## Which pawns get a nameplate: every pawn but the player's, or none (numbers only).
@export var plates := Plates.OTHERS
## How far above a pawn's origin its plate and numbers sit, in metres.
@export_range(0.5, 5.0, 0.05, "suffix:m") var overhead := 2.3
## Damage of at least this share of a pawn's most Health shows as a heavy hit (the critical style). 1: never.
@export_range(0.05, 1.0, 0.05) var heavy_hit_share := 0.25
## Pawns farther than this from the camera aren't watched, in metres.
@export_range(5.0, 300.0, 1.0, "suffix:m") var watch_range := 45.0
## The player's own pawn shows its damage and heals too.
@export var numbers_on_own_pawn := true

## The floating numbers on the HUD.
var combat_text: FloatingCombatText
## The nameplates on the HUD.
var nameplates: Nameplates

var _pawns := {} # instance id -> {pawn, health}


func _on_module_added(_game_mode: GameModeSingleton) -> void:
	var hud := UIManager.hud()
	nameplates = Nameplates.new()
	hud.add_child(nameplates)
	hud.move_child(nameplates, 0) # under the HUD's own panels
	combat_text = FloatingCombatText.new()
	hud.add_child(combat_text)
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "Pawn", true, false):
		if node.is_node_ready():
			_watch(node as Pawn)


func _on_module_removed(_game_mode: GameModeSingleton) -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	for node in [nameplates, combat_text]:
		if is_instance_valid(node):
			node.queue_free()
	_pawns.clear()


func _on_node_added(node: Node) -> void:
	var pawn := node as Pawn
	if pawn:
		pawn.ready.connect(_watch.bind(pawn), CONNECT_ONE_SHOT)


func _watch(pawn: Pawn) -> void:
	if not is_instance_valid(pawn) or _pawns.has(pawn.get_instance_id()):
		return
	_pawns[pawn.get_instance_id()] = {"pawn": pawn, "health": _health(pawn), "dead": pawn.is_dead()}
	# By id through a bound method, not a lambda holding the pawn: as a game quits, a pawn can say it's leaving while it's being
	# freed, and a lambda's hold on it is gone by then (an error at quit).
	pawn.tree_exiting.connect(_forget.bind(pawn.get_instance_id()))


func _forget(pawn_id: int) -> void:
	_pawns.erase(pawn_id)


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	var own := _own_pawn()
	var reach := watch_range * watch_range
	for entry: Dictionary in _pawns.values():
		var pawn: Pawn = entry["pawn"]
		if not is_instance_valid(pawn):
			continue
		var spot := _spot(pawn)
		# The range check first: what follows is per pawn per frame. A pawn out of range drops its plate, and one coming back starts
		# from its Health then, so damage taken while away doesn't pop up at once.
		if camera == null or camera.global_position.distance_squared_to(pawn.global_position) > reach:
			if not entry.get("away", false):
				entry["away"] = true
				if nameplates.is_tracked(spot):
					nameplates.untrack(spot)
			continue
		if entry.get("away", false):
			entry["away"] = false
			entry["health"] = _health(pawn)
			entry["dead"] = pawn.is_dead()
		var near := true
		var health := _health(pawn)
		var most := _most_health(pawn)
		var change := health - float(entry["health"])
		entry["health"] = health
		var was_dead: bool = entry["dead"]
		entry["dead"] = pawn.is_dead()
		if was_dead:
			change = 0.0 # coming back to life isn't a heal
		var mine := pawn == own
		if near and not is_zero_approx(change) and (numbers_on_own_pawn or not mine):
			report_change(pawn, spot.global_position + Vector3.UP * overhead, change, most)
		var plated := plates == Plates.OTHERS and not mine and not pawn.is_dead()
		if plated and not nameplates.is_tracked(spot):
			nameplates.track(spot, display_name(pawn), Vector3.UP * overhead)
		elif not plated and nameplates.is_tracked(spot):
			nameplates.untrack(spot)
		if plated:
			nameplates.set_health(spot, health, most)


## Shows a change of [param change] Health on [param pawn] at [param point]: a damage number (heavy when it's a big share of
## [param most]) or a heal.
func report_change(pawn: Object, point: Vector3, change: float, most: float) -> void:
	if change < 0.0:
		var heavy := most > 0.0 and -change >= most * heavy_hit_share
		combat_text.show_number(point, -change, FloatingCombatText.Kind.CRITICAL if heavy else FloatingCombatText.Kind.DAMAGE, pawn)
	else:
		combat_text.show_number(point, change, FloatingCombatText.Kind.HEAL, pawn)


## A pawn's name on its plate: the name the game gave it ([constant NAME_META]), else its definition's name, else its node name
## without the numbers Godot adds.
static func display_name(pawn: Node) -> String:
	if pawn.has_meta(NAME_META):
		return String(pawn.get_meta(NAME_META))
	var definition: Variant = pawn.get(&"definition")
	if definition is Resource and definition.get(&"display_name"):
		return String(definition.get(&"display_name"))
	var base := String(pawn.name).rstrip("0123456789").trim_suffix("_").trim_suffix("@")
	return base.capitalize() if base != "" else String(pawn.name)


func _own_pawn() -> Node:
	var coordinator: Node = GameMode.possession_coordinator
	return coordinator.call(&"get_pawn_of") if coordinator else null


func _spot(pawn: Pawn) -> Node3D:
	var visual := pawn.get_visual()
	return visual if visual else pawn


static func _health(pawn: Node) -> float:
	var status: Node = pawn.get(&"status_manager")
	return status.call(&"get_health") if status else 0.0


static func _most_health(pawn: Node) -> float:
	var status: Node = pawn.get(&"status_manager")
	var stat: Node = status.call(&"get_stat", StatusManager.HEALTH) if status else null
	return stat.get(&"value") if stat else 0.0
