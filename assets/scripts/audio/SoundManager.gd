# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
## Plays [SoundDefinition]s: in the world at a point, following a node, or flat. A module of GameMode, found with [method of].
## [br][br]
## Players come from a pool, so a play costs no new node. Each definition's group caps how many play at once, stealing the oldest or
## farthest past the cap; sounds out of earshot of the listener (the current camera) aren't played at all; [member max_voices] caps
## everything. Sound is presentation only: nothing here is in the state store, replicated or rolled back, and its randomness is its
## own, so the game plays out the same with or without it.
## [codeblock]
## var sounds := SoundManager.of(get_tree())
## sounds.play_at(hit_sound, contact_point)
## sounds.play_on(footstep, pawn)          # follows the pawn while it plays
## sounds.play(menu_sting)                 # flat, not placed
## [/codeblock]
class_name SoundManager
extends GameModeModule

## The most sounds playing at once, all groups together. Past it, the oldest stops.
@export_range(4, 256, 1) var max_voices := 48
## Sounds farther than their attenuation's max distance from the listener, plus this margin (metres), aren't played.
@export_range(0.0, 50.0, 0.5, "suffix:m") var cull_margin := 2.0

## Sent for each sound that starts, with its id (for tests and debug panels).
signal played(id: int, definition: SoundDefinition)

var _random := RandomNumberGenerator.new()
var _free_3d: Array[AudioStreamPlayer3D] = []
var _free_flat: Array[AudioStreamPlayer] = []
var _voices: Array[Dictionary] = [] # playing: {id, player, definition, group, started (msec), follow (instance id or 0)}
var _last_played := {} # definition instance id -> when it last played (msec)
var _next_id := 1


## The game's SoundManager, or null without one.
static func of(tree: SceneTree) -> SoundManager:
	var game_mode := tree.root.get_node_or_null(^"GameMode") as GameModeSingleton if tree else null
	return game_mode.get_module(SoundManager) as SoundManager if game_mode else null


func _ready() -> void:
	_random.randomize()
	# Pausable (GameMode's default): its sounds are the game's, so they pause with it under the pause menu, as the dialogue voice
	# does. A networked game never pauses for the UI, so its sounds play on there. The UI's own sounds are UIManager's.


## Plays [param definition] in the world at [param position] (flat if it has no attenuation). Its id, or 0 if it didn't play.
func play_at(definition: SoundDefinition, position: Vector3) -> int:
	return _start(definition, position, null)


## Plays [param definition] at [param node], following it while it plays. Its id, or 0 if it didn't play.
func play_on(definition: SoundDefinition, node: Node3D) -> int:
	return _start(definition, node.global_position, node) if is_instance_valid(node) else 0


## Plays [param definition] flat, not placed: menus, narration, the player's own sounds. Its id, or 0 if it didn't play.
func play(definition: SoundDefinition) -> int:
	return _start(definition, Vector3.ZERO, null, true)


## Stops the sound with this id, if it's still playing.
func stop(id: int) -> void:
	for i in _voices.size():
		if _voices[i]["id"] == id:
			_release(i)
			return


## Stops every sound.
func stop_all() -> void:
	while not _voices.is_empty():
		_release(_voices.size() - 1)


## How many sounds are playing, in all or in [param group].
func playing_count(group := &"") -> int:
	if group == &"":
		return _voices.size()
	return _voices.filter(func(voice: Dictionary) -> bool: return voice["group"] == group).size()


## True while the sound with this id plays.
func is_playing(id: int) -> bool:
	return _voices.any(func(voice: Dictionary) -> bool: return voice["id"] == id)


## The player of the sound with this id, or null: for tests and effects that shape a sound while it plays.
func player_of(id: int) -> Node:
	for voice in _voices:
		if voice["id"] == id:
			return voice["player"]
	return null


## Where the listener is: the current camera, or null with none.
func listener() -> Node3D:
	var viewport := get_viewport()
	return viewport.get_camera_3d() if viewport else null


# Sounds that follow a node move with it. (A sound that ends is released by its player's finished signal: a 3D player starts on
# the next physics step, so "not playing" right after play() doesn't mean done.)
func _process(_delta: float) -> void:
	for voice in _voices:
		var player: Node = voice["player"]
		if voice["follow"] != 0:
			var target := instance_from_id(voice["follow"]) as Node3D
			if target and target.is_inside_tree():
				(player as AudioStreamPlayer3D).global_position = target.global_position


func _start(definition: SoundDefinition, position: Vector3, follow: Node3D, flat := false) -> int:
	if definition == null or definition.streams.is_empty():
		return 0
	var now := Time.get_ticks_msec()
	var key := definition.get_instance_id()
	if definition.min_interval > 0.0 and now - int(_last_played.get(key, -100000)) < definition.min_interval * 1000.0:
		return 0
	var placed := not flat and definition.attenuation != null
	var ear := listener()
	if placed and ear and ear.global_position.distance_to(position) > definition.attenuation.max_distance + cull_margin:
		return 0 # out of earshot
	var group := definition.group_name()
	if playing_count(group) >= definition.max_voices and not _steal(definition, group, ear):
		return 0
	if _voices.size() >= max_voices:
		_release(0) # the oldest of all
	var stream := definition.pick(_random)
	var player: Node = _take_player(placed)
	if placed:
		var spatial := player as AudioStreamPlayer3D
		definition.attenuation.apply(spatial)
		spatial.global_position = position
	player.set(&"stream", stream)
	player.set(&"bus", definition.bus if AudioServer.get_bus_index(definition.bus) >= 0 else &"Master")
	player.set(&"volume_db", definition.volume_db + _random.randf_range(-definition.volume_jitter_db, definition.volume_jitter_db))
	player.set(&"pitch_scale", pow(2.0, _random.randf_range(-definition.pitch_jitter, definition.pitch_jitter) / 12.0))
	player.call(&"play")
	_last_played[key] = now
	var id := _next_id
	_next_id += 1
	_voices.append({"id": id, "player": player, "definition": definition, "group": group, "started": now,
		"follow": follow.get_instance_id() if placed and follow else 0})
	played.emit(id, definition)
	return id


# Past a group's limit: stops one of the group by the definition's rule. False if the new one shouldn't play.
func _steal(definition: SoundDefinition, group: StringName, ear: Node3D) -> bool:
	if definition.steal == SoundDefinition.Steal.NONE:
		return false
	var chosen := -1
	var worst := -INF
	for i in _voices.size():
		var voice := _voices[i]
		if voice["group"] != group:
			continue
		var score: float = -float(voice["started"]) # oldest first
		if definition.steal == SoundDefinition.Steal.FARTHEST and ear and voice["player"] is AudioStreamPlayer3D:
			score = ear.global_position.distance_to((voice["player"] as AudioStreamPlayer3D).global_position)
		if score > worst:
			worst = score
			chosen = i
	if chosen < 0:
		return false
	_release(chosen)
	return true


func _take_player(placed: bool) -> Node:
	if placed and not _free_3d.is_empty():
		return _free_3d.pop_back()
	if not placed and not _free_flat.is_empty():
		return _free_flat.pop_back()
	var player: Node = AudioStreamPlayer3D.new() if placed else AudioStreamPlayer.new()
	player.name = "Voice%d" % (_free_3d.size() + _free_flat.size() + _voices.size())
	if placed:
		AudioVolume.heed(player) # rooms' reverb and interior settings
	player.connect(&"finished", _on_finished.bind(player))
	add_child(player)
	return player


func _on_finished(player: Node) -> void:
	for i in _voices.size():
		if _voices[i]["player"] == player:
			_release(i)
			return


func _release(index: int) -> void:
	var voice := _voices[index]
	_voices.remove_at(index)
	var player: Node = voice["player"]
	player.call(&"stop")
	player.set(&"stream", null)
	AudioVolumeManager.clear(player)
	if player is AudioStreamPlayer3D:
		_free_3d.append(player)
	else:
		_free_flat.append(player)
