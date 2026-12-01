# Written by Claude (claude-opus-5-5), 2026-12-01. History: audio/CHANGELOG.md.
## Applies [AudioVolume]s' interior settings and ambience, which Godot doesn't do itself (it does their reverb). A module of GameMode.
## [br][br]
## Each physics frame it finds the volume the listener (the current camera) is in, and the one each sound in the world is in
## ([constant AudioVolume.SOUNDS_GROUP]); where they differ, the sound is quieter and muffled, fading in and out over the volume's
## crossfade time. The listener's volume's ambience fades in, the others' out. The muffling is a change to the player's volume and
## its low-pass filter, undone when it's no longer needed.
class_name AudioVolumeManager
extends GameModeModule

const _OFFSET := &"_audio_volume_db"     # the volume change applied to a player now
const _DRY := &"_audio_volume_dry"       # its own filter settings, kept while it's muffled: [cutoff, db]
const _MUFFLE := &"_audio_volume_muffle" # how muffled it is now, 0 to 1
const _WHERE := &"_audio_volume_where"   # [the position it was last looked up at, the volume found there]
## A sound that has moved less than this (metres) since its volume was last looked up keeps it, saving a physics query.
const LOOKUP_MOVE := 0.25

## The volume the listener is in, or null outdoors.
var listener_volume: AudioVolume = null


## The volume [param point] is in: of those it's inside, the one with the highest priority. Null outside all of them.
func volume_at(point: Vector3) -> AudioVolume:
	var viewport := get_viewport()
	var world := viewport.find_world_3d() if viewport else null
	if world == null:
		return null
	var query := PhysicsPointQueryParameters3D.new()
	query.position = point
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = 1 << (AudioVolume.LAYER - 1)
	var best: AudioVolume = null
	for hit in world.direct_space_state.intersect_point(query, 16):
		var volume := hit["collider"] as AudioVolume
		if volume and (best == null or volume.priority > best.priority):
			best = volume
	return best


func _physics_process(delta: float) -> void:
	var viewport := get_viewport()
	var ear := viewport.get_camera_3d() if viewport else null
	listener_volume = volume_at(ear.global_position) if ear else null
	for node in get_tree().get_nodes_in_group(AudioVolume.SOUNDS_GROUP):
		var player := node as AudioStreamPlayer3D
		if player == null or not player.is_inside_tree():
			continue
		if not player.playing:
			clear(player) # between sounds: its next starts at its own volume and filter
			continue
		_muffle(player, _volume_of(player) if ear else listener_volume, delta)
	for node in get_tree().get_nodes_in_group(AudioVolume.AMBIENCE_GROUP):
		_fade_ambience(node as AudioVolume, delta)


# A sound's volume, looked up again only once it has moved (most sounds stand still while they play).
func _volume_of(player: AudioStreamPlayer3D) -> AudioVolume:
	var at := player.global_position
	var where: Array = player.get_meta(_WHERE, [])
	if not where.is_empty() and (where[0] as Vector3).distance_squared_to(at) < LOOKUP_MOVE * LOOKUP_MOVE \
			and (where[1] == null or is_instance_valid(where[1])):
		return where[1]
	var volume := volume_at(at)
	player.set_meta(_WHERE, [at, volume])
	return volume


## How muffled a sound in [param sound_volume] is to a listener in [param ear_volume]: the volume change (dB) and the low-pass
## cutoff (Hz), or [0, 0] when they're in the same place. Across two volumes, the sound's interior and the listener's exterior settings
## add up.
static func muffling(sound_volume: AudioVolume, ear_volume: AudioVolume) -> Vector2:
	if sound_volume == ear_volume:
		return Vector2.ZERO
	var db := 0.0
	var cutoff := 0.0
	if sound_volume and sound_volume.interior:
		db += sound_volume.inside_heard_outside_db
		cutoff = sound_volume.inside_heard_outside_cutoff_hz
	if ear_volume and ear_volume.interior:
		db += ear_volume.outside_heard_inside_db
		cutoff = ear_volume.outside_heard_inside_cutoff_hz if cutoff == 0.0 else minf(cutoff, ear_volume.outside_heard_inside_cutoff_hz)
	return Vector2(db, cutoff)


func _muffle(player: AudioStreamPlayer3D, sound_volume: AudioVolume, delta: float) -> void:
	var target := muffling(sound_volume, listener_volume)
	var fade_from: AudioVolume = sound_volume if sound_volume else listener_volume
	var seconds := fade_from.crossfade_seconds if fade_from else 0.3
	var amount: float = player.get_meta(_MUFFLE, 0.0)
	var wanted := 1.0 if target != Vector2.ZERO else 0.0
	amount = move_toward(amount, wanted, delta / seconds if seconds > 0.0 else 1.0)
	player.set_meta(_MUFFLE, amount)
	# Its volume: the change applied before taken off, the new one put on.
	var offset := target.x * amount
	player.volume_db += offset - float(player.get_meta(_OFFSET, 0.0))
	player.set_meta(_OFFSET, offset)
	# Its filter: its own kept while muffled, eased towards the muffled cutoff, given back once clear.
	if amount > 0.0:
		if not player.has_meta(_DRY):
			player.set_meta(_DRY, [player.attenuation_filter_cutoff_hz, player.attenuation_filter_db])
		var dry: Array = player.get_meta(_DRY)
		var cutoff := target.y if target.y > 0.0 else float(dry[0])
		player.attenuation_filter_cutoff_hz = lerpf(dry[0], minf(cutoff, dry[0]), amount)
		player.attenuation_filter_db = lerpf(dry[1], -24.0, amount)
	elif player.has_meta(_DRY):
		var dry: Array = player.get_meta(_DRY)
		player.attenuation_filter_cutoff_hz = dry[0]
		player.attenuation_filter_db = dry[1]
		player.remove_meta(_DRY)


## Undoes what it changed on [param player] (its volume and filter) and forgets it: between sounds, so a player that plays again,
## pooled or a game's own, starts clean rather than muffled a little more each time.
static func clear(player: Node) -> void:
	var spatial := player as AudioStreamPlayer3D
	if spatial == null:
		return
	spatial.volume_db -= float(spatial.get_meta(_OFFSET, 0.0))
	if spatial.has_meta(_DRY):
		var dry: Array = spatial.get_meta(_DRY)
		spatial.attenuation_filter_cutoff_hz = dry[0]
		spatial.attenuation_filter_db = dry[1]
	for key in [_OFFSET, _DRY, _MUFFLE, _WHERE]:
		spatial.remove_meta(key)


func _fade_ambience(volume: AudioVolume, delta: float) -> void:
	var player := volume.ambience_player
	if player == null:
		return
	var inside := volume == listener_volume
	var step := delta / maxf(volume.ambience_fade_seconds, 0.01)
	var level := clampf(db_to_linear(player.volume_db) / db_to_linear(volume.ambience_volume_db) + (step if inside else -step), 0.0, 1.0)
	player.volume_db = volume.ambience_volume_db + linear_to_db(maxf(level, 0.0001))
	if level > 0.0 and not player.playing:
		player.play()
	elif level <= 0.0 and player.playing:
		player.stop()
