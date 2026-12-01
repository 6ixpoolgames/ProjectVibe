# Written by Claude (claude-opus-5-5), 2026-12-01. History: vfx/CHANGELOG.md.
## An effect played as part of a scene (Unreal's Niagara component): a projectile's look, its impact, a prop's glow.
##
## Put it in a scene and name the effect: it plays when the scene enters the tree and goes with the scene. For a projectile's
## [code]visual_scene[/code], turn on [member steer_points]: the effect's [code]head[/code], [code]tail[/code] and
## [code]tail_far[/code] points then follow where the node is and the path it came along, so a dart or a streak bends along the
## real flight. For an [code]impact_scene[/code], leave it off: the effect plays once where the scene is put, and the scene frees
## itself when the effect ends (at once where nothing draws).
## [codeblock]
## Projectile (flies) -> Visual: VfxEffectComponent (courier_missile_dart, steer_points on)
## its end           -> impact_scene: VfxEffectComponent (courier_missile_hit)
## [/codeblock]
# REFACTOR: plays outside VfxManager, so these effects aren't counted in its budgets or keyed for replays. Projectiles should go
# through the manager once it plays effects for entities other than pawns.
class_name VfxEffectComponent
extends Node3D

const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")

## The effect file (*.vfx.json).
@export_file("*.vfx.json") var effect := ""
## On: the effect stays in the world's space and its head, tail and tail_far points follow this node's path (a projectile). Off: the
## effect rides this node and plays once (an impact).
@export var steer_points := false
## How far behind the head its tail is, in metres along the flight. Distances, not times, so a fast shot keeps the dart's shape.
@export var tail_length := 0.45
## How far behind the head its far tail is, in metres along the flight.
@export var tail_far_length := 1.2
## The effect's seed. Fixed by default, so every copy looks the same; set one per copy for variety.
@export var effect_seed := 1

## The playing effect, or null: nothing set, nothing drawn (a run with no display), or it ended.
var player: Node3D = null
var _path: Array[Vector3] = [] # where it has been, oldest first, back to about tail_far_length


func _ready() -> void:
	if effect == "" or DisplayServer.get_name() == "headless":
		if not steer_points:
			queue_free() # an impact with nothing to draw is done
		return
	player = Vfx.create(effect, {"seed": effect_seed})
	if player == null:
		return
	add_child(player)
	if steer_points:
		player.top_level = true
		player.global_transform = Transform3D.IDENTITY
		# Before it has flown, the tails sit behind it along its facing (-Z forward), so the first frame isn't a dart of no length.
		var back := global_basis.z.normalized()
		_path = [global_position + back * tail_far_length, global_position + back * tail_length]
		_steer()
	else:
		player.autofree = not player.spec().get("loop", false)
		if player.autofree:
			player.tree_exited.connect(queue_free, CONNECT_ONE_SHOT) # an impact goes when its effect ends
	player.play()
	set_process(steer_points)


func _process(_delta: float) -> void:
	if player != null and is_instance_valid(player):
		_steer()


func _steer() -> void:
	if _path.is_empty() or global_position.distance_squared_to(_path[-1]) > 0.000001:
		_path.append(global_position)
	# Keep only as much of the path as the far tail needs.
	var length := 0.0
	for i in range(_path.size() - 1, 0, -1):
		length += _path[i].distance_to(_path[i - 1])
		if length > tail_far_length and i > 1:
			_path = _path.slice(i - 1)
			break
	player.set_point("head", global_position)
	player.set_point("tail", _behind(tail_length))
	player.set_point("tail_far", _behind(tail_far_length))


# The point that far back along the path, or its oldest point.
func _behind(distance: float) -> Vector3:
	var left := distance
	for i in range(_path.size() - 1, 0, -1):
		var step := _path[i].distance_to(_path[i - 1])
		if step >= left:
			return _path[i].lerp(_path[i - 1], left / maxf(step, 0.0001))
		left -= step
	return _path[0]
