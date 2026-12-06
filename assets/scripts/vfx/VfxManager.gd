# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## Plays visual effects for gameplay cues on the machines that draw: the GameplayCue pattern (docs/vfx/VFX_PROPOSAL.md).
##
## Gameplay says a cue happened, with [method play]: which [VfxCueDefinition], for which pawn, from which tick. The manager makes sure
## each cue plays once, however many times it's told (a cue is keyed by its pawn, its definition and its start tick), plays nothing
## while ticks are re-run after a rollback, fades out a predicted cue that the correction took away, and seeds every effect from its
## key, so every machine and every replay draws the same particles. A cue that arrives late (a snapshot, a late join) starts part
## way through, as if it had been playing all along; [method seek_to_tick] does the same for a replay that jumps.
## [br]
## Abilities play their cues with no code: map an ability's name to a cue in [member ability_cues], and the manager watches each
## pawn's abilities and plays the cue whenever one starts. It reads the ability's start tick, which snapshots, rollbacks and replays
## all carry, so remote pawns, predicted pawns and replays play the cue the same way.
## [br]
## A GameMode module: [code]GameMode.get_module(VfxManager)[/code]. It plays effects only where something draws ([member draws]); a
## dedicated server keeps no effects. Budget classes ([VfxBudget]) cap how many play and how far away. Effects listed in
## [member warm_up] compile while the module starts, so their first use doesn't stall a frame (40 to 160 ms each otherwise).
class_name VfxManager
extends GameModeModule

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")
## The reference character's height in metres: a body-wrapping effect is scaled by a pawn's height over this.
const REFERENCE_HEIGHT := 1.6
## How long a cue's key is remembered after it starts, in ticks, so watching a finished ability doesn't play its cue again.
const KEY_MEMORY_TICKS := 1800
## The cue set used when [member cue_sets] is empty.
const BASE_CUE_SET := "res://assets/vfx/abilities/base_ability_cues.tres"

## Sent when a cue starts playing (or would, where nothing draws).
signal cue_played(instance: VfxInstance)
## Sent when a cue ends: finished, released and done, faded out or cut.
signal cue_ended(instance: VfxInstance)

## The budget classes. Empty: hero (the player's own cues), combat, ambient and footstep, with defaults that work.
@export var budgets: Array[VfxBudget] = []
## The most cues playing at once, of every class together. Over it, the lowest-priority, oldest cue ends.
@export_range(1, 1024, 1) var max_live_total := 96
## How long a cue that a rollback took away takes to fade out, in seconds.
@export var fade_seconds := 0.15
## Cues whose effects compile while the module starts.
@export var warm_up: Array[VfxCueDefinition] = []
## Ability name -> the cue it plays when it starts ([VfxCueDefinition]), or an array of cues (a parry's flash and its held guard).
## A held cue is released when the ability's run ends. Entries here win over the cue sets'.
@export var ability_cues: Dictionary = {}
## Cue tag -> the cue it plays when [signal GameplayCues.fired] sends that tag ([VfxCueDefinition]), or an array of cues: an
## ability's start cue, a clip marker's, a status effect's. The cue starts from the action's start tick when the tag carries one.
## Entries here win over the cue sets'.
@export var tag_cues: Dictionary = {}
## Sets of ability and tag cues ([VfxCueSet]), merged in order. Empty: the base set ([constant BASE_CUE_SET]), so every pawn's dash, parry,
## guard and heavy attacks have effects with nothing set up. Their effects are warmed up with [member warm_up]'s.
@export var cue_sets: Array[VfxCueSet] = []
## Socket -> the bones that stand in for it on a skeleton without the socket (VFX_STANDARDS.md section 4), tried in order: the
## humanoid profile's names (a retargeted character), then the VRoid base's. Used only for sources without a [PawnAnimator], which
## answers sockets itself.
@export var socket_stand_ins: Dictionary = {
	&"palm_l": ["LeftMiddleProximal", "J_Bip_L_Middle1"], &"palm_r": ["RightMiddleProximal", "J_Bip_R_Middle1"],
	&"foot_l": ["LeftFoot", "J_Bip_L_Foot"], &"foot_r": ["RightFoot", "J_Bip_R_Foot"],
	&"chest": ["UpperChest", "J_Bip_C_UpperChest"], &"head_top": ["Head", "J_Bip_C_Head"],
}
## Frames a second effects animate at, each held until the next: the hand-drawn look of effects animated on twos (as in
## Arcane), and an effect redraws only on its steps, which saves most of its CPU cost. Each effect's steps are offset by its
## seed, so effects don't all redraw on one frame. 0: every frame. An effect's own "frame_rate" wins.
@export_range(0.0, 60.0, 1.0) var frame_rate := 12.0
## The graphics quality effects are built with ([VfxQuality]; the graphics settings set it with [method set_quality]). Empty:
## everything is built (ultra).
@export var quality: VfxQuality
## How many finished effects of each file are kept for reuse. A cue that plays an effect again takes one from the pool
## instead of building it (0.4 to 2 ms each). 0 builds every one.
@export_range(0, 256, 1) var pool_per_effect := 16
## On: effects are made and drawn. Off (a run with no display): cues are still keyed, counted and sent, but nothing is drawn.
var draws := DisplayServer.get_name() != "headless"

var _budgets := {} # name -> VfxBudget
var _live := {} # key -> VfxInstance
var _started := {} # key -> its start tick: every cue started lately, playing or not
var _watched := {} # pawn -> {"version": readiness_version last seen, "held": {ability name -> VfxInstance}}
var _check_confirmations := false # a rollback happened: unconfirmed cues fade once the watcher has had its look
var _last_tick := -1 # the tick last frame, to notice the clock going back (a load, a reset)
var _next_prune_tick := 0
var _durations := {} # effect path -> [seconds, loops], from its file
var _pool := {} # effect path -> Array of finished players, out of the tree, ready to play again


func _on_module_added(_game_mode: GameModeSingleton) -> void:
	if budgets.is_empty():
		budgets = [
			VfxBudget.make(&"hero", 12, 0.0, 1, 3),
			VfxBudget.make(&"combat", 32, 60.0, 1, 2),
			VfxBudget.make(&"ambient", 16, 30.0, 0, 0),
			VfxBudget.make(&"footstep", 12, 20.0, 0, 0),
		]
	for budget in budgets:
		_budgets[budget.name] = budget
	TickDriver.after_rollback.connect(_on_rollback)
	if cue_sets.is_empty() and ResourceLoader.exists(BASE_CUE_SET):
		cue_sets = [load(BASE_CUE_SET)]
	var merged := {}
	for cue_set in cue_sets:
		if cue_set != null:
			merged.merge(cue_set.cues, true)
	merged.merge(ability_cues, true)
	ability_cues = merged
	var merged_tags := {}
	for cue_set in cue_sets:
		if cue_set != null:
			merged_tags.merge(cue_set.tags, true)
	merged_tags.merge(tag_cues, true)
	tag_cues = merged_tags
	if not tag_cues.is_empty():
		GameplayCues.hub().fired.connect(_on_cue_fired)
	if not ability_cues.is_empty():
		EntityRegistry.subscribe(self, 100, true, true)
	if draws:
		var warmed := {}
		var to_warm: Array = warm_up.duplicate()
		for mapped in ability_cues.values() + tag_cues.values():
			to_warm.append_array(mapped if mapped is Array else [mapped])
		for cue in to_warm:
			if cue != null and cue.effect != "" and not warmed.has(cue.effect):
				warmed[cue.effect] = true
				Vfx.warm_up(cue.effect, self)


func _on_module_removed(_game_mode: GameModeSingleton) -> void:
	EntityRegistry.unsubscribe(self)
	if GameplayCues.hub().fired.is_connected(_on_cue_fired):
		GameplayCues.hub().fired.disconnect(_on_cue_fired)
	if TickDriver.after_rollback.is_connected(_on_rollback):
		TickDriver.after_rollback.disconnect(_on_rollback)
	for key in _live.keys():
		_end(_live[key], false)
	_free_pool()


# --- Playing ---------------------------------------------------------------------------------------------------------------------

## Plays a cue for [param source] from [param start_tick] (-1: now). [param at] puts an effect that doesn't follow its source
## somewhere else in the world (an impact point). [param salt] tells apart two cues of one definition, one pawn and one tick (two
## hits in one tick). Returns the playing cue, the one already playing for the same key, or null if it isn't played: while ticks
## are re-run, when its budget is full or it's too far away, or when a one-shot would already be over. Times count on the
## source's own clock ([method tick_for]): a pawn this client only draws is behind the client's predicted tick.
func play(cue: VfxCueDefinition, source: Node3D, start_tick := -1, at = null, salt := 0) -> VfxInstance:
	if cue == null or cue.effect == "":
		return null
	var now := tick_for(source)
	if start_tick < 0:
		start_tick = now
	var key := _key(cue, source, start_tick, salt)
	var playing: VfxInstance = _live.get(key)
	if playing != null:
		playing.confirmed = true
		if TickDriver.is_resimulating():
			playing.replayed = true
		return playing
	if _started.has(key):
		return null # it played and finished: watching the same start again plays nothing
	# A re-run tick never starts an effect. A cue it should have started played the first time; one it shouldn't have fades out.
	if TickDriver.is_resimulating():
		return null
	var ends_at := -1
	var length: Array = _duration(cue.effect)
	if not cue.held and not length[1]:
		ends_at = start_tick + ceili(length[0] / TickDriver.get_tick_dt())
		if now > ends_at:
			return null # a one-shot that arrived after it would have ended
	var budget: VfxBudget = _budgets.get(cue.budget, _budgets.get(&"combat"))
	if cue.budget == &"combat" and _is_local_player(source) and _budgets.has(&"hero"):
		budget = _budgets[&"hero"] # the player's own cues: their own class, drawn at any distance
	var where: Vector3 = at if at is Vector3 else (source.global_position if source != null and source.is_inside_tree() else Vector3.ZERO)
	if not _make_room(budget, where):
		return null
	var instance := VfxInstance.new()
	instance.key = key
	instance.cue = cue
	instance.source = source
	instance.start_tick = start_tick
	instance.seed = _seed(key)
	instance.budget = budget
	instance.ends_at = ends_at
	_started[key] = start_tick
	_live[key] = instance
	if draws and not _spawn(instance, at):
		_live.erase(key)
		return null
	cue_played.emit(instance)
	return instance


## Lets a held cue go: it plays its outro and ends. Does nothing to a one-shot.
func release(instance: VfxInstance) -> void:
	if instance == null or instance.released or instance.ended:
		return
	instance.released = true
	if instance.player != null and is_instance_valid(instance.player) and instance.cue.held:
		instance.player.release()
	elif instance.player == null:
		_end(instance, false)


## Ends a cue now: faded out over [member fade_seconds], or cut at once.
func stop(instance: VfxInstance, fade := true) -> void:
	if instance != null and not instance.ended:
		_end(instance, fade)


## The cues playing now.
func get_playing() -> Array[VfxInstance]:
	var out: Array[VfxInstance] = []
	for instance in _live.values():
		out.append(instance)
	return out


## Jumps every cue to [param tick], as a replay seeking does: cues that start after it end at once, and the rest draw the frame
## they'd be on. Cues that started after it may play again when the replay reaches them.
func seek_to_tick(tick: int) -> void:
	for key in _live.keys():
		var instance: VfxInstance = _live[key]
		if instance.start_tick > tick:
			_end(instance, false)
		elif instance.player != null and is_instance_valid(instance.player):
			instance.player.seek(_seconds_since(instance.start_tick, tick))
	for key in _started.keys():
		if _started[key] > tick:
			_started.erase(key)


# --- Each frame --------------------------------------------------------------------------------------------------------------------

func _process(_delta: float) -> void:
	# The clock went back outside a rollback (a load, a match reset): cues and keys from the old timeline go, as a replay seek does.
	if _last_tick >= 0 and TickDriver.tick < _last_tick and not TickDriver.is_resimulating():
		seek_to_tick(TickDriver.tick)
	_last_tick = TickDriver.tick
	_watch_abilities()
	if _check_confirmations and not TickDriver.is_resimulating():
		_check_confirmations = false
		for key in _live.keys():
			var instance: VfxInstance = _live[key]
			if not instance.confirmed:
				_end(instance, true)
	for key in _live.keys():
		var instance: VfxInstance = _live[key]
		if instance.ended or (instance.player != null and not is_instance_valid(instance.player)):
			_forget(instance)
		elif instance.player == null and instance.ends_at >= 0 and _source_tick(instance) > instance.ends_at:
			_forget(instance) # nothing draws it: it ends on its tick
	var oldest := TickDriver.tick - KEY_MEMORY_TICKS
	if _started.size() > 256 and TickDriver.tick >= _next_prune_tick:
		_next_prune_tick = TickDriver.tick + KEY_MEMORY_TICKS / 4
		for key in _started.keys():
			if _started[key] < oldest and not _live.has(key):
				_started.erase(key)


# A rollback went back to from_tick and re-ran ticks up to to_tick; this comes once the re-run is over. A cue that started after
# from_tick was predicted: it stands if the re-run played it again (a cue played from code during the ticks), or if the watcher
# finds its ability's start again on the next frame; otherwise it was predicted wrongly and fades. Tag cues aren't re-checked:
# GameplayCues never fires during a re-run or twice for one key, so they can't be confirmed again.
func _on_rollback(from_tick: int, _to_tick: int) -> void:
	for instance in _live.values():
		if instance.start_tick > from_tick and instance.rechecked:
			instance.confirmed = instance.replayed
			if not instance.confirmed:
				_check_confirmations = true
		instance.replayed = false
	for key in _started.keys():
		if _started[key] > from_tick and not _live.has(key):
			_started.erase(key)


# --- Ability cues ------------------------------------------------------------------------------------------------------------------

## Called by EntityRegistry: a pawn whose abilities may play cues.
func entity_joined(entity: Node) -> void:
	_watched[entity] = {"version": -1, "held": {}}


## Called by EntityRegistry: held cues of a pawn that's gone end.
func entity_left(entity: Node) -> void:
	var watch: Dictionary = _watched.get(entity, {})
	for instance in watch.get("held", {}).values():
		release(instance)
	_watched.erase(entity)


# Looks at a pawn's abilities only when its readiness version moved (a run started or ended, a deadline passed) or a rollback
# happened, so a quiet pawn costs one comparison a frame.
func _watch_abilities() -> void:
	for pawn in _watched.keys():
		if not is_instance_valid(pawn):
			_watched.erase(pawn)
			continue
		var manager = pawn.get("ability_manager")
		if manager == null:
			continue
		var watch: Dictionary = _watched[pawn]
		# The readiness version moves when a run starts or ends; the start ticks catch a restart that doesn't (a corrected start).
		var version: int = manager.readiness_version
		var starts := 0
		for ability in manager.get_abilities():
			if ability_cues.has(StringName(ability.name)):
				starts = starts * 31 + ability.started_at
		if version == watch.version and starts == watch.get("starts", 0) and not _check_confirmations:
			continue
		watch.version = version
		watch.starts = starts
		for ability in manager.get_abilities():
			var mapped: Variant = ability_cues.get(StringName(ability.name))
			if mapped == null:
				continue
			var cues: Array = mapped if mapped is Array else [mapped]
			var held: Dictionary = watch.held
			var running: bool = ability.ends_at >= 0
			for i in cues.size():
				var cue: VfxCueDefinition = cues[i]
				if cue == null:
					continue
				var slot := "%s#%d" % [ability.name, i]
				if running and ability.started_at >= 0:
					var instance := play(cue, pawn, ability.started_at, null, i)
					if instance != null and cue.held:
						held[slot] = instance
				elif _check_confirmations and ability.started_at >= 0:
					# A run that ended: its one-shot may still be drawing, and its start still stands after the rollback.
					var ended_run: VfxInstance = _live.get(_key(cue, pawn, ability.started_at, i))
					if ended_run != null:
						ended_run.confirmed = true
				if cue.held and held.has(slot):
					var instance: VfxInstance = held[slot]
					if not running or instance.start_tick != ability.started_at:
						release(instance)
						held.erase(slot)


# --- Tag cues ----------------------------------------------------------------------------------------------------------------------

# A gameplay cue fired (GameplayCues never sends one while ticks are re-run, and sends each key once). It starts from the action's
# start tick where the tag has one, so a late arrival starts part way through; its key's other parts (a marker, an effect) tell
# apart two cues of one tag from one start.
func _on_cue_fired(tag: StringName, pawn: Pawn, data: Dictionary) -> void:
	var mapped: Variant = tag_cues.get(tag)
	if mapped == null or pawn == null or not is_instance_valid(pawn):
		return
	var start_tick: int = int(data.get("started_at", -1))
	var salt: int = hash(var_to_str(data.get("key", [])))
	for cue in (mapped if mapped is Array else [mapped]):
		var instance := play(cue, pawn, start_tick, null, salt)
		if instance != null:
			instance.rechecked = false


# --- Internals ---------------------------------------------------------------------------------------------------------------------

func _spawn(instance: VfxInstance, at) -> bool:
	var cue := instance.cue
	var elapsed := _seconds_since(instance.start_tick, tick_for(instance.source))
	var phase := float(instance.seed % 997) / 997.0
	var with_lights: bool = quality == null or quality.lights_for(instance.budget.name if instance.budget else &"")
	var pool_key := cue.effect if with_lights else cue.effect + "|no lights"
	var player: Node3D = _take_pooled(pool_key, instance.seed, phase)
	if player == null:
		var options := {"seed": instance.seed, "frame_rate": frame_rate, "frame_phase": phase}
		if quality != null:
			options["quality"] = quality.runtime_options(with_lights)
		player = Vfx.create(cue.effect, options)
	if player == null:
		return false
	player.set_meta(&"mvfx_path", pool_key) # its pool: the effect's file, and whether it was built with its lights
	if not cue.held and not player.spec().get("loop", false) and elapsed >= player.duration():
		_recycle(player)
		return false # a one-shot that arrived after it would have ended
	var source := instance.source
	var anchor: Node3D = null
	if cue.socket != &"" and source != null:
		anchor = _socket_node(instance, source, cue.socket)
	var declares_socket: bool = anchor != null and player.spec().get("points", {}).has(String(cue.socket))
	if anchor != null and not declares_socket:
		anchor.add_child(player) # the whole effect sits on the socket
	elif cue.follows_source and source != null:
		_facing_node(source).add_child(player)
		player.position = cue.offset
	else:
		add_child(player)
		var place := _facing_transform(source)
		if at is Vector3:
			place.origin = at
		player.global_transform = place.translated_local(cue.offset)
	if declares_socket:
		player.bind_point(String(cue.socket), anchor)
	if cue.wraps_body and source != null:
		player.scale *= float(source.get_meta(&"body_height", REFERENCE_HEIGHT)) / REFERENCE_HEIGHT
	# It goes back to the pool when it ends, rather than freeing itself.
	player.autofree = false
	if not player.finished.is_connected(_on_player_finished):
		player.finished.connect(_on_player_finished.bind(player))
	player.play(elapsed)
	player.tree_exited.connect(_on_player_gone.bind(instance), CONNECT_ONE_SHOT)
	instance.player = player
	return true


# Where an effect that follows a pawn goes: the node that turns with the pawn's facing. A Pawn's root never turns (its facing is
# its yaw); only its Visual/Model does, smoothed between ticks, so an effect with a front must ride that.
func _facing_node(source: Node3D) -> Node3D:
	if source.has_method("get_visual"):
		var visual: Node3D = source.get_visual()
		if visual != null:
			var model := visual.get_node_or_null("Model") as Node3D
			return model if model != null else visual
	return source


# Where an effect left in the world starts: at the source, turned to its facing (a Pawn's yaw; another node's own turn).
func _facing_transform(source: Node3D) -> Transform3D:
	if source == null or not source.is_inside_tree():
		return Transform3D.IDENTITY
	var place := Transform3D(Basis.IDENTITY, source.global_position)
	if "yaw" in source:
		place.basis = Basis(Vector3.UP, float(source.yaw))
	else:
		place.basis = source.global_transform.basis.orthonormalized()
	return place


# The node a socket is on: a node of that name under the source (a socket on the rig), else the bone of that name or its stand-in,
# carried by a bone attachment made for this cue.
func _socket_node(instance: VfxInstance, source: Node3D, socket: StringName) -> Node3D:
	var animator := PawnAnimator.of(source as Pawn) if source is Pawn else null
	if animator != null:
		return animator.get_socket(socket) # made once and kept by the animator
	var named := source.find_child(String(socket), true, false)
	if named is Node3D:
		return named
	var skeletons := source.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		return null
	var skeleton: Skeleton3D = skeletons[0]
	var bone := ""
	var stand_ins: Variant = socket_stand_ins.get(socket, [])
	for candidate in [String(socket)] + (stand_ins if stand_ins is Array else [stand_ins]):
		if skeleton.find_bone(String(candidate)) >= 0:
			bone = String(candidate)
			break
	if bone == "":
		return null
	var attachment := BoneAttachment3D.new()
	attachment.bone_name = bone
	skeleton.add_child(attachment)
	instance.attachments.append(attachment)
	return attachment


# Room for a cue of this budget at this place: false if it's too far away, or its class is full and skips new cues. A full class
# that ends its oldest does so; so does the whole manager at its cap, lowest priority first.
func _make_room(budget: VfxBudget, where: Vector3) -> bool:
	if budget == null:
		return false
	if budget.max_distance > 0.0 and draws and is_inside_tree():
		var camera := get_viewport().get_camera_3d()
		var reach := budget.max_distance * (quality.distance_scale if quality != null else 1.0)
		if camera != null and camera.global_position.distance_to(where) > reach:
			return false
	var mine: Array[VfxInstance] = []
	for instance in _live.values():
		if instance.budget == budget and not instance.ended:
			mine.append(instance)
	if mine.size() >= budget.max_live:
		if budget.when_full == 0 or mine.is_empty():
			return false
		_end(_oldest(mine), false)
	if _live.size() >= (mini(max_live_total, quality.max_live_total) if quality != null else max_live_total):
		var lowest: Array[VfxInstance] = []
		var rank := budget.priority
		for instance in _live.values():
			if instance.budget.priority < rank:
				rank = instance.budget.priority
				lowest = [instance]
			elif instance.budget.priority == rank:
				lowest.append(instance)
		if lowest.is_empty():
			return false
		_end(_oldest(lowest), false)
	return true


func _oldest(instances: Array[VfxInstance]) -> VfxInstance:
	var oldest := instances[0]
	for instance in instances:
		if instance.start_tick < oldest.start_tick:
			oldest = instance
	return oldest


func _end(instance: VfxInstance, fade: bool) -> void:
	if instance.ended:
		return
	instance.ended = true
	var player := instance.player
	if player != null and is_instance_valid(player):
		if fade and fade_seconds > 0.0 and player.is_inside_tree():
			var tween := player.create_tween()
			tween.tween_property(player, "scale", player.scale * 0.01, fade_seconds)
			tween.tween_callback(_recycle.bind(player))
		else:
			_recycle(player)
	_forget(instance)


## Sets the graphics quality. Effects built from now on use it; the ones playing finish as they are. The runtime's cache and the
## pool are emptied, since what's cached was built at the old quality.
func set_quality(new_quality: VfxQuality) -> void:
	quality = new_quality
	_free_pool()
	Vfx.clear_cache()


# Pooled effects are out of the tree, so nothing else frees them: they go when the manager does (the game quits, a match ends).
func _exit_tree() -> void:
	_free_pool()


func _free_pool() -> void:
	for path in _pool:
		for pooled in _pool[path]:
			if is_instance_valid(pooled):
				pooled.free()
	_pool.clear()


# --- The pool ----------------------------------------------------------------------------------------------------------------------

# A finished effect of this file, made ready to play again as a new cue: its seed and frame steps, its size (a fade or a body's
# height changed it), its held state and its layers' placement reset. Null if none is pooled.
func _take_pooled(path: String, seed_value: int, phase: float) -> Node3D:
	var pooled: Array = _pool.get(path, [])
	while not pooled.is_empty():
		var player: Node3D = pooled.pop_back()
		if not is_instance_valid(player):
			continue
		player.set_meta(&"mvfx_seed", seed_value)
		player.scale = Vector3.ONE * float(player.spec().get("scale", 1.0))
		player.transform = Transform3D(Basis.IDENTITY.scaled(player.scale), Vector3.ZERO)
		var core = player.core
		core.passes = -1 # held again (Sustain.HELD)
		core.set_frame_rate(frame_rate, phase)
		for layer in core.layers:
			layer.gpu_placed = false # placed again: its seed and anchors are new
		return player
	return null


# An effect that has ended: out of the tree and into its file's pool, or freed when the pool is full. Leaving the tree tells
# the manager it's gone (_on_player_gone), as freeing it did.
func _recycle(player: Node3D) -> void:
	if not is_instance_valid(player):
		return
	var path: String = player.get_meta(&"mvfx_path", "")
	var pooled: Array = _pool.get(path, [])
	if path == "" or pooled.size() >= pool_per_effect or not draws:
		player.queue_free()
		return
	player.stop()
	if player.is_inside_tree():
		player.get_parent().remove_child(player)
	pooled.append(player)
	_pool[path] = pooled


# Deferred: it finishes inside the effects' update pass, which shouldn't lose a player mid-pass.
func _on_player_finished(player: Node3D) -> void:
	_recycle.call_deferred(player)


func _forget(instance: VfxInstance) -> void:
	if _live.get(instance.key) == instance:
		_live.erase(instance.key)
		instance.ended = true
		var fading := instance.player != null and is_instance_valid(instance.player) and instance.player.is_inside_tree()
		for attachment in instance.attachments:
			if not is_instance_valid(attachment):
				continue
			if fading and attachment.is_ancestor_of(instance.player):
				instance.player.tree_exiting.connect(attachment.queue_free, CONNECT_ONE_SHOT) # it fades out first
			else:
				attachment.queue_free()
		instance.attachments.clear()
		cue_ended.emit(instance)


func _on_player_gone(instance: VfxInstance) -> void:
	instance.player = null
	_forget(instance)


func _key(cue: VfxCueDefinition, source: Node, start_tick: int, salt: int) -> String:
	return "%d:%s:%d:%d" % [_entity_key(source), _cue_id(cue), start_tick, salt]


# A saved definition is known by its file. One made in code (no file) by everything that sets it apart, never by its instance id,
# which differs between machines and would give each machine different keys and seeds.
func _cue_id(cue: VfxCueDefinition) -> String:
	if cue.resource_path != "":
		return cue.resource_path
	return "%s|%s|%s|%d%d%d|%s" % [cue.effect, cue.socket, cue.budget, int(cue.held), int(cue.follows_source), int(cue.wraps_body), cue.offset]


# The source's id on every machine: its network entity's id, or (offline, with none yet) a hash of its name.
func _entity_key(source: Node) -> int:
	if source == null:
		return 0
	for child in source.get_children():
		if child is NetworkEntity and child.entity_id >= 0:
			return child.entity_id
	return hash(String(source.name)) & 0x7fffffff


# An effect's length and whether it loops, read once from its file.
func _duration(effect: String) -> Array:
	if not _durations.has(effect):
		var checked: Dictionary = Vfx.check(effect)
		var spec: Dictionary = checked.get("spec", {}) if checked.get("ok", false) else {}
		_durations[effect] = [float(spec.get("duration", 1.0)), bool(spec.get("loop", false))]
	return _durations[effect]


func _seed(key: String) -> int:
	return DeterministicRandom.int_range(1, 0x7ffffffe, hash(key), 0)


## The tick [param source] is drawn at: for a pawn this client only draws (one that follows snapshots), the tick the client
## draws others at ([member NetworkSession.render_tick]), behind its own predicted tick by its lead and the interpolation delay;
## for anything else, the driver's tick. A cue's elapsed time and its end are measured on this clock, as
## [method PawnAnimator.drawn_tick] measures clips.
func tick_for(source: Node) -> int:
	if source != null and is_instance_valid(source) and NetworkSession.render_tick >= 0.0 and source.has_method(&"get_network_entity"):
		var entity: Variant = source.get_network_entity()
		if entity != null and entity.follows_snapshots():
			return floori(NetworkSession.render_tick)
	return TickDriver.tick


func _source_tick(instance: VfxInstance) -> int:
	return tick_for(instance.source if is_instance_valid(instance.source) else null)


func _seconds_since(start_tick: int, tick: int) -> float:
	return maxf(0.0, float(tick - start_tick) * TickDriver.get_tick_dt())


# The pawn this machine's player drives: a player has it, and its input is decided here.
func _is_local_player(source: Node) -> bool:
	var pawn := source as Pawn
	if pawn == null or pawn.controller_manager == null:
		return false
	return pawn.controller_manager.has_player() and pawn.controller_manager.decides_own_input()
