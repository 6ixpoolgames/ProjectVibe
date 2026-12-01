# Written by Claude (claude-opus-5-5), 2026-11-29. History: units/CHANGELOG.md.
## A unit's archetype (swordsman, archer): what a pawn of this kind is made of, from data, so a unit needs no scene of its own.
##
## A designer resource. Spawning ([method SpawnManager.spawn_unit]) builds a pawn from it: [member body] (the pawn scene), then the
## pawn initializer's parts, where a part or a component named like one of [member replacements] is that scene instead (the pawn
## scene's own node still wins, then this, then the game's defaults), [member leave_out] skipped; the abilities of
## [member ability_sets] and the behaviours of [member behaviour_sets] granted with this definition as their source; [member tags]
## owned from the start; [member starting_values] as the stats' bases. Its resource UID names it on the network and in replays.
## Design: pawn spec 16.3; docs/pawn/UNITS_PROPOSAL.md, "The pawn definition".
## [codeblock]
## var swordsman: PawnDefinition = load("res://units/swordsman.tres")
## GameMode.spawn_manager.spawn_unit(swordsman, red_goblins, place)
## [/codeblock]
class_name PawnDefinition
extends Resource

## The pawn scene it starts from. Empty: the base pawn ([constant DEFAULT_BODY]).
@export var body: PackedScene
## Scenes that replace a part or a component of the same name (its root node's name): an AI brain (an AIBehaviourManager scene) in
## place of the default one, a status manager with other stats.
@export var replacements: Array[PackedScene] = []
## Parts and components to leave out, by name, as [member Pawn.skip_default_parts] does.
@export var leave_out: Array[StringName] = []
## The abilities it carries, granted at spawn with this definition as their source.
@export var ability_sets: Array[AbilitySet] = []
## The behaviours its AI weighs, granted at spawn with this definition as their source.
@export var behaviour_sets: Array[BehaviourSet] = []
## Tags it owns from the start (loose tags on its OwnedTags).
@export var tags: Array[StringName] = []
## The starting base of each stat, by name ({&"Health": 120.0, &"MoveSpeed": 4.0}): the values a fresh unit of this kind starts with,
## every spawn. A perk or an upgrade that changes every future unit of a kind changes these.
@export var starting_values: Dictionary = {}
## Its eyes' height in metres; below 0, the body scene's.
@export var eye_height := -1.0
## What it looks like: a character model with its clips ([CharacterLook]), drawn by the body's [PawnAnimator]. Empty: the body's toys.
@export var look: CharacterLook

## The base pawn scene, when [member body] is empty.
const DEFAULT_BODY := "res://assets/scenes/pawn/pawn.tscn"

## On, each definition keeps one scene with the game's default parts already filled in (built at its first spawn, again when the
## game's pawn defaults change), so later spawns skip that work. Off, the default: every spawn starts from [member body], which
## measured faster in a running battle (instancing the filled-in scene costs more than filling it in). For profiling the two.
static var cache_scenes := false

var _scene: PackedScene = null # the cached scene, or null
var _scene_defaults: Resource = null # the pawn defaults it was built with


## The body scene to make.
func body_scene() -> PackedScene:
	return body if body else load(DEFAULT_BODY)


## The scene a spawn makes: with [member cache_scenes] and a pawn initializer, this definition's parts already filled in; otherwise
## [method body_scene]. Either way the pawn still runs the initializer when it enters the tree, which then finds its parts there.
func spawn_scene() -> PackedScene:
	var initializer: PawnInitializer = GameMode.pawn_initializer
	if not cache_scenes or initializer == null or initializer.defaults == null:
		return body_scene()
	if _scene == null or _scene_defaults != initializer.defaults:
		_scene = _build_scene(initializer)
		_scene_defaults = initializer.defaults
	return _scene


## Drops the cached scene, so the next spawn builds it again (after changing [member replacements] or [member leave_out] in play).
func clear_scene_cache() -> void:
	_scene = null
	_scene_defaults = null


## The definition with this resource UID, or null: how a client finds what the server spawned.
static func from_uid(uid: int) -> PawnDefinition:
	return _load_uid(uid) as PawnDefinition


## This resource's UID, for the network, or 0 for one made in code (which can't be sent).
static func uid_of(resource: Resource) -> int:
	if resource == null or resource.resource_path == "" or resource.resource_path.contains("::"):
		return 0
	var uid := ResourceLoader.get_resource_uid(resource.resource_path)
	return uid if uid != ResourceUID.INVALID_ID else 0


static func _load_uid(uid: int) -> Resource:
	if uid == 0 or not ResourceUID.has_id(uid):
		return null
	return load(ResourceUID.get_id_path(uid))


# The body with the initializer's parts put in, out of the tree, packed. Every node is made the root's own and every sub-scene local
# (scene_file_path cleared): a packed scene can add nodes to an instanced sub-scene but can't delete any, and a left-out component
# inside a default part is a deletion.
func _build_scene(initializer: PawnInitializer) -> PackedScene:
	var probe := body_scene().instantiate() as Pawn
	if probe == null:
		return body_scene()
	probe.definition = self
	initializer.initialize(probe)
	probe.mover = null # the game's crowd mover is set when it enters the tree, and isn't saved
	# Not saved in the scene: a scene holding its definition, which holds the scene, would never be freed. The spawner sets it.
	probe.definition = null
	probe.scene_file_path = ""
	_make_local(probe, probe)
	var packed := PackedScene.new()
	var error := packed.pack(probe)
	probe.free()
	if error != OK:
		push_warning("PawnDefinition: %s couldn't be packed (error %d), so its spawns build from the body." % [resource_path, error])
		return body_scene()
	return packed


func _make_local(root: Node, node: Node) -> void:
	for child in node.get_children():
		child.owner = root
		child.scene_file_path = ""
		_make_local(root, child)


## The source name its grants carry, the same on every machine: "unit:" and its file's UID.
func source() -> StringName:
	var uid := uid_of(self)
	return StringName("unit:%d" % uid) if uid != 0 else &"unit"


## The replacement for a part or component of this name, or null.
func replacement_for(part_name: StringName) -> PackedScene:
	for scene in replacements:
		if scene and PawnInitializer.part_name_of(scene) == part_name:
			return scene
	return null
