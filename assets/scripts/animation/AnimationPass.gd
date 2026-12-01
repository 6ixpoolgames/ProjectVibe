# Written by Claude (claude-opus-5-5), 2026-12-01. History: animation/CHANGELOG.md.
## Animates every pawn's character in one pass a frame, with level of detail: the "animate what's drawn" pass, after the placing pass.
##
## Each [PawnAnimator] joins it; once a frame it picks each one's tier by distance to the camera ([member AnimationSetup.near_distance]
## and the rest; the local player's own pawn is always near) and updates it every frame, every few frames, or rarely, spreading those
## over frames so the cost stays even. Timed as animation.pawns (PerfScopes). Made on first use, under the TickDriver, after the
## [VisualPlacer] has placed the pawns this frame. Design: docs/animation/ANIMATION_PROPOSAL.md section 7.
class_name AnimationPass
extends Node

## The one pass, or null until an animator needs it.
static var current: AnimationPass = null

## Animators updated on the last frame, by tier (near, mid, far, frozen), for readouts and the measure.
var updated_by_tier := PackedInt32Array([0, 0, 0, 0])
## Animators by tier on the last frame.
var count_by_tier := PackedInt32Array([0, 0, 0, 0])

var _animators: Array[PawnAnimator] = []
var _frame := 0
var _setup: AnimationSetup = null


## The pass, made the first time.
static func get_or_make(from: Node) -> AnimationPass:
	if is_instance_valid(current):
		return current
	var made := AnimationPass.new()
	made.name = "AnimationPass"
	made.process_priority = 1 # after the VisualPlacer (priority 0) has placed this frame's pawns
	made._setup = AnimationSetup.default_setup()
	var driver := from.get_node_or_null(^"/root/TickDriver")
	var parent: Node = driver if driver else from.get_tree().root
	parent.add_child.call_deferred(made)
	current = made
	return made


## Adds an animator.
func add(animator: PawnAnimator) -> void:
	if not _animators.has(animator):
		_animators.append(animator)


## Removes one (it left the tree).
func remove(animator: PawnAnimator) -> void:
	_animators.erase(animator)


## How many animators it has.
func get_count() -> int:
	return _animators.size()


func _process(delta: float) -> void:
	var started := PerfScopes.begin()
	_frame += 1
	updated_by_tier.fill(0)
	count_by_tier.fill(0)
	var camera := get_viewport().get_camera_3d() if get_viewport() else null
	var eye: Variant = camera.global_position if camera and camera.is_inside_tree() else null
	var near2 := _setup.near_distance * _setup.near_distance
	var mid2 := _setup.mid_distance * _setup.mid_distance
	var far2 := _setup.far_distance * _setup.far_distance
	var every := [1, _setup.mid_every_frames, _setup.far_every_frames, _setup.frozen_every_frames]
	for i in range(_animators.size() - 1, -1, -1):
		var animator := _animators[i]
		if not is_instance_valid(animator) or animator.pawn == null or not is_instance_valid(animator.pawn):
			_animators.remove_at(i)
			continue
		var tier := PawnAnimator.Tier.NEAR
		var controllers := animator.pawn.controller_manager
		if eye != null and not (controllers and controllers.has_player()):
			var distance2: float = (animator.global_position - (eye as Vector3)).length_squared()
			tier = PawnAnimator.Tier.NEAR if distance2 <= near2 else (PawnAnimator.Tier.MID if distance2 <= mid2 else \
					(PawnAnimator.Tier.FAR if distance2 <= far2 else PawnAnimator.Tier.FROZEN))
		count_by_tier[tier] += 1
		animator.pending_seconds += delta
		var interval: int = maxi(1, every[tier])
		if (_frame + animator.stagger) % interval == 0:
			animator.update(animator.pending_seconds, tier)
			animator.pending_seconds = 0.0
			updated_by_tier[tier] += 1
	PerfScopes.end(&"animation.pawns", started)
