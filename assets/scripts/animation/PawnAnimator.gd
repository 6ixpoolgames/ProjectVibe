# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md.
## Draws a pawn as its character and animates it from gameplay: the pawn's part for animation and VFX hooks (Unreal's anim instance).
##
## Put it under the pawn's Visual/Model, so it turns with the pawn's facing. With a [CharacterLook] (its own [member look], else the
## pawn's faction's or unit definition's), it builds the character and drives the shared state machine ([AnimationSetup]); without
## one the pawn keeps its toys, and this still fires cues and answers sockets. Each rendered frame the [AnimationPass] has it work
## out the [b]animation variables[/b] from state every machine already has (how fast the drawn model moves, grounded, look, the
## running ability and its step, status effects, death), so a pawn drawn from snapshots animates the same, with nothing sent for it.
## [br]Abilities, their steps and status effects name their clips as data ([ActionClip]); a clip's time comes from the action's ticks,
## so it's seekable. Cues for VFX go out through [GameplayCues]: an ability's start and end cues, its clip's marker cues, and a status
## effect's applied and removed cues, each once. [method get_socket] gives VFX a named attach point.
## [br]Visual only: changes nothing simulated; with no display it builds nothing and never runs (RunEnvironment.runs_visuals).
## Design: docs/animation/ANIMATION_PROPOSAL.md.
class_name PawnAnimator
extends Node3D

## A clip passed a named marker (release, foot_l...), on this machine. Fired once per run of the action.
signal marker_reached(marker: StringName, clip: StringName)

## Level of detail, nearest first: every frame with everything; every few frames with the upper-body slot off; rarely, walking
## only; not advanced (the pose holds, cues still fire). The [AnimationPass] picks it by distance to the camera.
enum Tier { NEAR, MID, FAR, FROZEN }

## The look to draw. Empty: the pawn's faction's, else its unit definition's ([method CharacterLook.of_pawn]); none, the toys stay.
@export var look: CharacterLook
## The state machine and its dials. Empty: [constant AnimationSetup.DEFAULT_PATH].
@export var setup: AnimationSetup
## On: with a character drawn, the pawn's toy visuals (the capsule, the facing marker, a ToyWaddle, a FloatingSword) are hidden.
@export var hides_toys := true
## The cue a locomotion clip's foot_l and foot_r markers fire. Empty: none.
@export var footstep_cue: StringName = &"cue.footstep"

## The pawn it draws.
var pawn: Pawn = null
## The character's model, its skeleton and its AnimationTree; null without a look.
var character: Node3D = null
var skeleton: Skeleton3D = null
var tree: AnimationTree = null
## The look in use (see [member look]), or null.
var current_look: CharacterLook = null
## Its level of detail this frame.
var tier := Tier.NEAR

# --- The animation variables, worked out each update ---
## How fast the drawn model moves over the ground, metres a second.
var ground_speed := 0.0
## Which way it moves, relative to its facing: x to the right, y forward; length 1, or 0 standing.
var move_direction := Vector2.ZERO
## On the ground, and how fast it rises (positive) or falls.
var grounded := true
var vertical_speed := 0.0
## How far it looks up (positive) or down, in radians.
var look_pitch := 0.0
## Dead (Health at 0).
var dead := false
## The clips playing on the full body and the upper body, with their time in seconds; null when none.
var full_action: ActionClip = null
var full_time := 0.0
var upper_action: ActionClip = null
var upper_time := 0.0
## The held pose a status effect gives, or null.
var held_action: ActionClip = null

## The animators by pawn instance id, for [method of].
static var _by_pawn := {}

var _bound := false
var _abilities: Array[AbilityBase] = [] # the pawn's abilities with a clip or cues, found once
var _runs := {} # ability instance id -> the started_at seen last update (-1: not running)
var _layers := {} # "full" / "upper" -> {clip: ActionClip, weight, key: Array, time}
var _held_weight := 0.0
var _held_upper_weight := 0.0
var _held_clip: StringName = &""
var _air_weight := 0.0
var _effect_entries := PackedInt64Array() # the status manager's entries last seen
var _effects_present := {} # effect id -> [Effect, ends_at]
var _sockets := {} # socket name -> Node3D
var _last_position := Vector3.ZERO
var _have_position := false
var _locomotion_phase := 0.0 # 0..1 through the dominant locomotion clip
var _clips := {} # the character's clip names -> true, so a missing one isn't requested
var _requested := {} # transition parameter -> the clip last requested
var _has_air := false
var _delta := 0.0 # this update's seconds
var _planned := {} # ability instance id -> its planned run in ticks (_planned_ticks)
var _meshes: Array[GeometryInstance3D] = [] # the character's meshes, for switching shadows by tier
var _shadows_on := true
## The character's spring-bone physics (hair, skirts), or null: [CharacterSpringBones].
var springs: SpringBoneSimulator3D = null
## The character's foot IK (heels, feet kept on the ground), or null: [FootIK].
var foot_ik: FootIK = null
## The character's head look (neck, head and eyes turn where the pawn looks), or null: [HeadLook].
var head_look: HeadLook = null
## Seconds this animator has waited since its last update, kept by the [AnimationPass].
var pending_seconds := 0.0
## Spreads updates of animators on the same tier over different frames.
var stagger := 0


## Draws the pawn with another look from the next update on (null: the pawn's own), rebuilding its character.
func set_look(new_look: CharacterLook) -> void:
	look = new_look
	if not _bound:
		return
	if character:
		character.queue_free()
	character = null
	skeleton = null
	tree = null
	springs = null
	foot_ik = null
	head_look = null
	_meshes.clear()
	_sockets.clear()
	_clips.clear()
	_requested.clear()
	_abilities.clear()
	_bound = false


## The animator drawing this pawn, or null.
static func of(of_pawn: Pawn) -> PawnAnimator:
	return _by_pawn.get(of_pawn.get_instance_id()) if of_pawn else null


func _ready() -> void:
	if not RunEnvironment.runs_visuals():
		set_process(false)
		return
	pawn = _find_pawn()
	if pawn == null:
		return
	_by_pawn[pawn.get_instance_id()] = self
	stagger = absi(hash(pawn.get_instance_id()))
	AnimationPass.get_or_make(self).add(self)


func _exit_tree() -> void:
	if pawn and _by_pawn.get(pawn.get_instance_id()) == self:
		_by_pawn.erase(pawn.get_instance_id())
	if AnimationPass.current:
		AnimationPass.current.remove(self)


## Works out the variables, fires cues and markers, and advances the tree by delta. The [AnimationPass] calls it once a frame, or less
## often on a far tier (delta is then the time since the last update).
func update(delta: float, at_tier: Tier) -> void:
	if pawn == null:
		return
	if not _bound:
		_bind()
	tier = at_tier
	_delta = delta
	if not _meshes.is_empty() and (int(tier) <= setup.shadows_up_to) != _shadows_on:
		_set_shadows(not _shadows_on)
	if springs and (int(tier) <= setup.spring_bones_up_to) != springs.active:
		springs.active = int(tier) <= setup.spring_bones_up_to
	if foot_ik:
		var ik_on := int(tier) <= setup.ik_up_to
		if ik_on != foot_ik.active:
			foot_ik.set_on(ik_on)
		foot_ik.grounded = pawn.grounded
	if head_look:
		var look_on := int(tier) <= setup.ik_up_to and not dead
		if look_on != head_look.is_on():
			head_look.set_on(look_on)
		if look_on:
			# Fades out while a full-body action plays, so its own head motion shows; an upper-body one (a cast) keeps it.
			var full_weight: float = _layers.get("full", {}).get("weight", 0.0)
			head_look.aim(_look_direction(), 1.0 - full_weight)
	_read_movement(delta)
	_read_actions()
	_read_status()
	_read_footsteps(delta)
	if tree and tier != Tier.FROZEN:
		_drive_tree(delta)
		tree.advance(delta)


## A named attach point on the character for VFX (palm_l, palm_r, foot_l, foot_r, chest, head_top, weapon): a socket bone of that
## name if the rig has one, else the look's stand-in bone ([member CharacterLook.socket_bones]), else, for a toy pawn or a socket the
## character lacks, a point at a sensible height on the pawn. Made the first time it's asked for.
func get_socket(socket: StringName) -> Node3D:
	var found: Node3D = _sockets.get(socket)
	if is_instance_valid(found):
		return found
	if not _bound and pawn:
		_bind()
	if skeleton:
		var bone := socket if skeleton.find_bone(socket) >= 0 else (current_look.socket_bones.get(socket, &"") as StringName)
		if bone != &"" and skeleton.find_bone(bone) >= 0:
			var attachment := BoneAttachment3D.new()
			attachment.name = String(socket) # VfxManager finds a socket by a node of its name first
			skeleton.add_child(attachment)
			attachment.bone_name = bone
			found = attachment
	if found == null:
		found = Node3D.new()
		found.name = String(socket)
		add_child(found)
		found.position = TOY_SOCKETS.get(socket, Vector3(0.0, 1.2, 0.0))
	_sockets[socket] = found
	return found


## Where sockets sit on a pawn with no character, from its feet: forward is -Z, right +X.
const TOY_SOCKETS := {
	&"palm_l": Vector3(-0.35, 1.0, -0.25), &"palm_r": Vector3(0.35, 1.0, -0.25), &"foot_l": Vector3(-0.12, 0.05, 0.0),
	&"foot_r": Vector3(0.12, 0.05, 0.0), &"chest": Vector3(0.0, 1.2, 0.0), &"head_top": Vector3(0.0, 1.85, 0.0),
	&"weapon": Vector3(0.35, 1.0, -0.3),
}


## The tick the pawn is drawn at now, between ticks: where this client draws others for a pawn that follows snapshots, else the
## driver's own tick. Clip times count from it.
func drawn_tick() -> float:
	var entity := pawn.get_network_entity() if pawn else null
	if entity and entity.follows_snapshots() and NetworkSession.render_tick >= 0.0:
		return NetworkSession.render_tick + TickDriver.get_interpolation_fraction()
	return float(TickDriver.tick) + TickDriver.get_interpolation_fraction()


# --- Building ---


func _bind() -> void:
	_bound = true
	if setup == null:
		setup = AnimationSetup.default_setup()
	current_look = look if look else CharacterLook.of_pawn(pawn)
	if current_look:
		pawn.set_meta(&"body_height", current_look.height) # VfxManager scales body-wrapping effects by it
	if pawn.ability_manager:
		for ability in pawn.ability_manager.get_abilities():
			if _animates_or_cues(ability):
				_abilities.append(ability)
	if current_look and current_look.scene:
		_build_character()
	var visual := pawn.get_visual()
	if visual:
		_last_position = visual.global_position
		_have_position = true


static func _animates_or_cues(ability: AbilityBase) -> bool:
	var settings := ability.settings
	if settings and ((settings.animation and settings.animation.plays()) or settings.start_cue != &"" or settings.end_cue != &""):
		return true
	for step in ability.steps:
		if step.animation and step.animation.plays():
			return true
	return false


func _build_character() -> void:
	character = current_look.scene.instantiate() as Node3D
	character.name = "Character"
	add_child(character)
	if current_look.faces_plus_z:
		character.rotation.y = PI
	character.scale = Vector3.ONE * current_look.model_scale
	var skeletons := character.find_children("*", "Skeleton3D", true, false)
	skeleton = skeletons[0] as Skeleton3D if not skeletons.is_empty() else null
	_dress()
	for mesh: Node in character.find_children("*", "GeometryInstance3D", true, false):
		_meshes.append(mesh as GeometryInstance3D)
	for player: AnimationPlayer in character.find_children("*", "AnimationPlayer", true, false):
		player.active = false # the tree animates; the import's player only holds the clips
	var library := current_look.get_library()
	if library == null or skeleton == null:
		return
	for clip_name in library.get_animation_list():
		_clips[StringName(clip_name)] = true
	_has_air = current_look.fall_clip != &"" and _clips.has(current_look.fall_clip)
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	character.add_child(tree)
	tree.root_node = NodePath("..")
	tree.add_animation_library(&"", library)
	tree.tree_root = setup.root_for(current_look, skeleton)
	tree.active = true
	# Foot IK before the spring bones: modifiers run in child order, and the skirt should swing from where the legs end up.
	if current_look.foot_ik:
		foot_ik = FootIK.add_to(skeleton, character)
		var terrains := get_tree().get_nodes_in_group(TerrainGenerator.GROUP)
		if foot_ik and not terrains.is_empty():
			foot_ik.ground_height = _terrain_height.bind(terrains) # feet follow the terrain; without one, the flat floor
	if current_look.head_look:
		head_look = HeadLook.add_to(skeleton, character)
	if current_look.spring_bones and not CharacterSpringBones.chains_of(skeleton).is_empty():
		springs = CharacterSpringBones.add_to(skeleton, current_look.spring_kinds)
	if hides_toys:
		_hide_toys()


# The paper doll: parts put on the skeleton, the meshes they replace hidden.
func _dress() -> void:
	for mesh_name in current_look.hidden_meshes:
		var hidden := character.find_child(String(mesh_name), true, false) as Node3D
		if hidden:
			hidden.visible = false
	if skeleton == null:
		return
	for part in current_look.parts:
		var holder := part.instantiate()
		for mesh: MeshInstance3D in holder.find_children("*", "MeshInstance3D", true, false):
			mesh.get_parent().remove_child(mesh)
			mesh.owner = null
			skeleton.add_child(mesh)
			mesh.skeleton = NodePath("..")
		holder.free()


func _hide_toys() -> void:
	var model := get_parent()
	for toy_name: String in ["Body", "FacingMarker"]:
		var toy := model.get_node_or_null(toy_name) as Node3D
		if toy:
			toy.visible = false
	var visual := pawn.get_visual()
	for toy: Node in (visual.find_children("*", "ToyWaddle", true, false) + visual.find_children("*", "FloatingSword", true, false)):
		(toy as Node3D).visible = false
		toy.set_process(false)


# --- The variables ---


func _read_movement(delta: float) -> void:
	var visual := pawn.get_visual()
	grounded = pawn.grounded
	vertical_speed = pawn.velocity.y
	look_pitch = pawn.pitch
	dead = pawn.is_dead()
	if visual == null or delta <= 0.0:
		return
	var at := visual.global_position
	if not _have_position:
		_last_position = at
		_have_position = true
	var moved := at - _last_position
	_last_position = at
	var flat := Vector2(moved.x, moved.z) / delta
	# Smoothed a little: frames are uneven, and a snapshot's step shows as one fast frame.
	ground_speed = lerpf(ground_speed, flat.length(), clampf(delta * 12.0, 0.0, 1.0))
	if flat.length_squared() > 0.0001:
		var facing: float = (get_parent() as Node3D).global_rotation.y if get_parent() is Node3D else pawn.yaw
		var forward := Vector2(-sin(facing), -cos(facing))
		var right := Vector2(cos(facing), -sin(facing))
		var direction := flat.normalized()
		move_direction = Vector2(direction.dot(right), direction.dot(forward))
	else:
		move_direction = Vector2.ZERO


# The running abilities: start and end cues, and the clips on the two action slots with their times and markers.
func _read_actions() -> void:
	var now := drawn_tick()
	var rate := float(TickDriver.get_tick_rate())
	var wanted := {"full": null, "upper": null}
	for ability in _abilities:
		var settings := ability.settings
		var started: int = ability.started_at
		var running := ability.is_running_timed() and started >= 0 and now >= float(started)
		# The run shown last update (its started_at, or -1): its end cue when it stops or another run replaces it, then the new
		# one's start cue. Keyed by started_at, so a rollback or a correction re-showing a run fires nothing twice.
		var shown: int = _runs.get(ability.get_instance_id(), -1)
		if shown >= 0 and running and started != shown and absi(started - shown) <= CORRECTION_TICKS:
			shown = started # a snapshot or rollback moved its start a little: the same run, not an end and a new start
		if shown >= 0 and (not running or started != shown):
			GameplayCues.fire(settings.end_cue, pawn, [shown, &"end"], {"ability": ability, "started_at": shown})
			shown = -1
		if running and started != shown:
			GameplayCues.fire(settings.start_cue, pawn, [started], {"ability": ability, "started_at": started})
			shown = started
		_runs[ability.get_instance_id()] = shown
		if not running:
			continue
		var picked := _clip_of(ability, now, rate)
		if picked.is_empty():
			continue
		var clip: ActionClip = picked.clip
		var slot := "upper" if clip.slot == ActionClip.Slot.UPPER_BODY else "full"
		if wanted[slot] == null:
			wanted[slot] = picked
	for slot: String in ["full", "upper"]:
		_update_layer(slot, wanted[slot])
	var full: Dictionary = _layers.get("full", {})
	var upper: Dictionary = _layers.get("upper", {})
	full_action = full.get("clip") if full.get("weight", 0.0) > 0.0 else null
	full_time = full.get("time", 0.0)
	upper_action = upper.get("clip") if upper.get("weight", 0.0) > 0.0 else null
	upper_time = upper.get("time", 0.0)


# The clip an ability plays now and its time: its running step's own clip if it has one, else the ability's. {} for none.
func _clip_of(ability: AbilityBase, now: float, rate: float) -> Dictionary:
	for step in ability.steps:
		if step.running and step.animation and step.animation.plays():
			var clip := step.animation
			var length := _clip_length(clip.clip)
			var time: float
			if clip.fit == ActionClip.Fit.STRETCH and step.length() > 0:
				time = step.progress() * length
			else:
				time = _fit_time((float(step.step_ticks) + TickDriver.get_interpolation_fraction()) / rate, clip, length)
			var step_played := (float(step.step_ticks) + TickDriver.get_interpolation_fraction()) / rate * clip.speed
			return {"clip": clip, "time": time, "played": step_played if clip.fit == ActionClip.Fit.LOOP else time,
				"key": [ability.started_at, step.get_index()]}
	var whole: ActionClip = ability.settings.animation
	if whole == null or not whole.plays():
		return {}
	var length := _clip_length(whole.clip)
	var elapsed := (now - float(ability.started_at)) / rate
	var time: float
	var run_ticks := _planned_ticks(ability)
	if whole.fit == ActionClip.Fit.STRETCH and run_ticks > 0 and run_ticks < 1 << 30:
		time = clampf(elapsed / (float(run_ticks) / rate), 0.0, 1.0) * length
	else:
		time = _fit_time(elapsed, whole, length)
	return {"clip": whole, "time": time, "played": maxf(elapsed, 0.0) * whole.speed if whole.fit == ActionClip.Fit.LOOP else time,
		"key": [ability.started_at]}


# How long a run is meant to last, for stretching its clip. A stepped ability's ends_at is only its cap (max_steps_ticks), so its
# steps' own lengths, one after another (a swing's windup, sweep and recovery), stand for it; a step that waits on something has no
# length and counts nothing. Worked out once per ability.
func _planned_ticks(ability: AbilityBase) -> int:
	if not ability.is_stepped():
		return ability.ends_at - ability.started_at
	var id := ability.get_instance_id()
	if not _planned.has(id):
		var total := 0
		for step in ability.steps:
			if step.has_length():
				total += step.length()
		_planned[id] = total
	return _planned[id]


static func _fit_time(elapsed: float, clip: ActionClip, length: float) -> float:
	var played := maxf(elapsed, 0.0) * clip.speed
	if clip.fit == ActionClip.Fit.LOOP and length > 0.0:
		return fmod(played, length)
	return minf(played, length)


func _clip_length(clip: StringName) -> float:
	return current_look.clip_length(clip) if current_look else 0.0


# One action slot: the clip that wants it (or null), blended in or out over its clip's times; markers passed since last time fire.
func _update_layer(slot: String, picked: Variant) -> void:
	var layer: Dictionary = _layers.get(slot, {"clip": null, "weight": 0.0, "key": [], "time": 0.0})
	var delta := _delta
	if picked != null:
		var clip: ActionClip = picked.clip
		var same_run: bool = layer.key == picked.key and layer.clip == clip
		var before: float = layer.time if same_run else -1.0
		if not same_run and float(picked.time) > MARKER_LATE_SECONDS:
			before = float(picked.time) # joined part way (a client arriving mid-swing): markers already passed don't fire late
		var played := float(picked.get("played", picked.time)) # a looping clip's time before wrapping, so each loop's markers fire
		if not same_run and played > MARKER_LATE_SECONDS:
			before = played
		elif same_run:
			before = float(layer.get("played", layer.time))
		layer.clip = clip
		layer.key = picked.key
		layer.time = picked.time
		layer.played = played
		layer.weight = minf(1.0, layer.weight + (delta / clip.blend_in_seconds if clip.blend_in_seconds > 0.0 else 1.0))
		_fire_markers(clip, before, played, picked.key)
	elif layer.clip != null:
		var clip_out: ActionClip = layer.clip
		layer.weight = maxf(0.0, layer.weight - (delta / clip_out.blend_out_seconds if clip_out.blend_out_seconds > 0.0 else 1.0))
		if layer.weight <= 0.0:
			layer.clip = null
			layer.key = []
	_layers[slot] = layer


## A run whose start moves by this many ticks or fewer (a correction) is the same run, so its cues don't fire again.
const CORRECTION_TICKS := 6
## How late a clip may be first seen and still fire the markers it has passed: later than this, they're skipped.
const MARKER_LATE_SECONDS := 0.25


func _fire_markers(clip: ActionClip, before: float, now: float, key: Array) -> void:
	if current_look == null or now <= before:
		return
	var markers := current_look.clip_markers(clip.clip)
	var length := _clip_length(clip.clip)
	var looping := clip.fit == ActionClip.Fit.LOOP and length > 0.0
	# A looping clip's times are its play time before wrapping: a marker comes once a loop, at loop * length + its time.
	var first_loop := maxi(floori(before / length), 0) if looping else 0
	var last_loop := floori(now / length) if looping else 0
	for marker: StringName in markers:
		for loop in range(first_loop, last_loop + 1):
			var at := float(markers[marker]) + loop * length
			if at > before and at <= now:
				marker_reached.emit(marker, clip.clip)
				var cue: StringName = clip.marker_cues.get(marker, &"")
				if cue != &"":
					var marker_key := key.duplicate()
					marker_key.append(marker)
					marker_key.append(loop)
					GameplayCues.fire(cue, pawn, marker_key, {"marker": marker, "started_at": key[0] if not key.is_empty() else -1})


# Status effects: applied and removed cues, and the held pose of the first that has one.
func _read_status() -> void:
	var manager := pawn.status_manager
	if manager == null:
		return
	var entries := manager.peek_entries()
	if entries == _effect_entries:
		return
	_effect_entries = entries.duplicate() # packed arrays are handed out by reference: a copy, or it would always match
	var now_present := {}
	for at in range(0, entries.size(), StatusManager.STRIDE):
		var id := int(entries[at + StatusManager.ID])
		var ends := int(entries[at + StatusManager.ENDS_AT])
		var effect: Effect = _effects_present[id][0] if _effects_present.has(id) else Effect.find(id)
		if effect == null:
			continue
		# Keyed by when it came: an effect lasting until removed always has the same end, so guarding twice would look like one.
		var came: int = int(_effects_present[id][2]) if _effects_present.has(id) else TickDriver.tick
		now_present[id] = [effect, ends, came]
		if not _effects_present.has(id) and effect.applied_cue != &"":
			GameplayCues.fire(effect.applied_cue, pawn, [id, came], {"effect": effect})
	for id: int in _effects_present:
		if not now_present.has(id):
			var gone: Effect = _effects_present[id][0]
			if gone.removed_cue != &"":
				GameplayCues.fire(gone.removed_cue, pawn, [id, int(_effects_present[id][2]), &"removed"], {"effect": gone})
	_effects_present = now_present
	held_action = null
	for id: int in now_present:
		var effect: Effect = now_present[id][0]
		if effect.held_animation and effect.held_animation.plays():
			held_action = effect.held_animation
			break


# Footsteps: the dominant locomotion clip's foot markers, from a phase kept here (the blend space syncs its clips).
func _read_footsteps(delta: float) -> void:
	# Near and mid only: footsteps far off are neither seen nor heard, and many a second across a battle.
	if current_look == null or not grounded or ground_speed < 0.1 or tier >= Tier.FAR:
		return
	var running := ground_speed > (current_look.walk_speed + current_look.run_speed) * 0.5
	var clip := current_look.run_clip if running else current_look.walk_clip
	var length := _clip_length(clip)
	if length <= 0.0:
		return
	var reference := current_look.run_speed if running else current_look.walk_speed
	var before := _locomotion_phase
	_locomotion_phase += delta * (ground_speed / reference) / length
	var markers := current_look.clip_markers(clip)
	for marker: StringName in [&"foot_l", &"foot_r"]:
		if not markers.has(marker):
			continue
		var at := float(markers[marker]) / length
		var crossed := (at > before and at <= _locomotion_phase) or (_locomotion_phase >= 1.0 and at <= _locomotion_phase - 1.0)
		if crossed:
			marker_reached.emit(marker, clip)
			if footstep_cue != &"":
				GameplayCues.fire(footstep_cue, pawn, [marker], {"marker": marker}, false) # fired once here; nothing to remember
	_locomotion_phase = fmod(_locomotion_phase, 1.0)


# --- Driving the tree ---


func _set_shadows(on: bool) -> void:
	_shadows_on = on
	var setting := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mesh in _meshes:
		mesh.cast_shadow = setting


func _drive_tree(delta: float) -> void:
	var look_now := current_look
	# Locomotion: the blend space on the ground speed, played faster or slower so the feet keep up with the ground.
	tree.set(&"parameters/locomotion/blend_position", ground_speed)
	var reference := look_now.walk_speed if ground_speed <= look_now.walk_speed else \
			lerpf(look_now.walk_speed, look_now.run_speed, clampf((ground_speed - look_now.walk_speed) / (look_now.run_speed - look_now.walk_speed), 0.0, 1.0))
	var playback := 1.0
	if ground_speed >= look_now.walk_speed * setup.match_from:
		playback = clampf(ground_speed / reference, setup.slowest_playback, setup.fastest_playback)
	if not grounded and not _has_air:
		playback = 0.0 # no fall clip: the walk holds in the air
	tree.set(&"parameters/locomotion_speed/scale", playback)
	if _has_air:
		_air_weight = _approach(_air_weight, 0.0 if grounded else 1.0, delta, setup.air_blend_seconds)
		tree.set(&"parameters/air_blend/blend_amount", _air_weight)
	# The held pose, on the whole body or the upper body by its clip's slot (a raised shield leaves the legs walking).
	var held_own: StringName = current_look.resolve(held_action.clip) if held_action else &""
	var held_on := held_action != null and _clips.has(held_own)
	var upper_held := held_on and held_action.slot == ActionClip.Slot.UPPER_BODY
	if held_on:
		_request(&"parameters/held_upper_clip/transition_request" if upper_held else &"parameters/held_clip/transition_request", held_own)
	_held_weight = _approach(_held_weight, 1.0 if held_on and not upper_held else 0.0, delta, setup.held_blend_seconds)
	_held_upper_weight = _approach(_held_upper_weight, 1.0 if upper_held else 0.0, delta, setup.held_blend_seconds)
	tree.set(&"parameters/held_blend/blend_amount", _held_weight)
	tree.set(&"parameters/held_upper_blend/blend_amount", _held_upper_weight)
	# The two action slots; on a mid tier the upper body is left to walking, on a far one the full body too.
	_drive_slot("full", &"full", tier >= Tier.FAR)
	_drive_slot("upper", &"upper", tier >= Tier.MID)


func _drive_slot(slot: String, prefix: StringName, off: bool) -> void:
	var layer: Dictionary = _layers.get(slot, {})
	var clip: ActionClip = layer.get("clip")
	var own: StringName = current_look.resolve(clip.clip) if clip else &""
	var weight: float = 0.0 if off or clip == null or not _clips.has(own) else float(layer.get("weight", 0.0))
	if weight > 0.0:
		_request(StringName("parameters/%s_clip/transition_request" % prefix), own)
		tree.set(StringName("parameters/%s_seek/seek_request" % prefix), float(layer.get("time", 0.0)))
	tree.set(StringName("parameters/%s_blend/blend_amount" % prefix), weight)


func _request(parameter: StringName, clip: StringName) -> void:
	if _requested.get(parameter) != clip:
		_requested[parameter] = clip
		tree.set(parameter, String(clip))


static func _approach(value: float, target: float, delta: float, seconds: float) -> float:
	if seconds <= 0.0:
		return target
	return move_toward(value, target, delta / seconds)


# Where the pawn looks, in the world: its controller's look direction (the player's camera, the AI's look target), which is often not
# its facing. A pawn this machine draws from snapshots uses the look its server sends (Pawn.replicate_look), or else its facing.
func _look_direction() -> Vector3:
	var entity := pawn.get_network_entity()
	var manager := pawn.controller_manager
	var yaw_now: float
	var pitch_now: float
	if entity and entity.follows_snapshots():
		if not pawn.replicate_look:
			return pawn.facing
		yaw_now = pawn.shown_look_yaw
		pitch_now = pawn.shown_look_pitch
	elif manager == null:
		return pawn.facing
	else:
		yaw_now = manager.look_yaw
		pitch_now = manager.look_pitch
	return Vector3(-sin(yaw_now) * cos(pitch_now), sin(pitch_now), -cos(yaw_now) * cos(pitch_now))


# The ground's height at a point, from the terrain built there (several may be loaded); NAN where none is, so the foot IK keeps the
# flat floor through the pawn's feet.
static func _terrain_height(x: float, z: float, terrains: Array) -> float:
	var at := Vector3(x, 0.0, z)
	for node in terrains:
		var terrain := node as TerrainGenerator
		if is_instance_valid(terrain) and terrain.has_chunk(terrain.chunk_of(at)):
			return terrain.height_at(x, z)
	return NAN


func _find_pawn() -> Pawn:
	var at := get_parent()
	while at and not at is Pawn:
		at = at.get_parent()
	return at as Pawn
