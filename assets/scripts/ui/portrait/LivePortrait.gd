# Written by Claude (claude-opus-5-5), 2026-12-04. History: ui/CHANGELOG.md.
## A live portrait: a small camera of its own that films a character's head in the game world, for a [PortraitFrame] (or a dialogue
## box) to show. It looks at the real head, so the portrait shows exactly what the face is doing (its expression, its mouth), with no
## second copy to keep in step.
## [br][br]
## It's a [SubViewport] that shares the game's world. Point [member target] at the head (a node at the face, such as a head bone's
## attachment) and it frames it from in front, a little to one side, every frame it's shown. [method capture] saves the current
## picture, so the same setup can make still portraits for a game that would rather not render live.
## [codeblock]
## var live := LivePortrait.new()
## live.target = $Courier/HeadAttachment
## add_child(live)
## $PortraitFrame.portrait = live.get_texture()
## [/codeblock]
class_name LivePortrait
extends SubViewport

## The node it frames: the middle of the face. Its forward ([member face_axis]) is the way the face looks.
@export var target: Node3D
## How far in front of the face the camera stands, in metres.
@export_range(0.1, 5.0, 0.01, "suffix:m") var distance := 0.6
## How far it turns round the head from straight in front, in degrees (a three-quarter view is about 25); positive is the
## character's left.
@export_range(-90.0, 90.0, 0.5, "suffix:°") var yaw_degrees := 20.0
## How far above the target the camera sits, and where it aims, in metres: a little above shows the brows better.
@export_range(-0.5, 0.5, 0.005, "suffix:m") var height := 0.02
## The camera's field of view: narrow keeps the face flat, like a portrait lens.
@export_range(5.0, 90.0, 0.5, "suffix:°") var fov_degrees := 28.0
## Which of the target's axes the face looks along. Godot's characters face -Z; a head bone may face another way.
@export var face_axis := Vector3(0, 0, -1)
## Renders only while something shows it (its texture is drawn this frame). Off: every frame, for capturing.
@export var only_when_shown := true

## The camera filming the head.
var camera: Camera3D


func _init() -> void:
	size = Vector2i(512, 512)
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	camera = Camera3D.new()
	camera.current = true
	add_child(camera)


func _ready() -> void:
	render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if only_when_shown else SubViewport.UPDATE_ALWAYS
	_place_camera()


func _process(_delta: float) -> void:
	_place_camera()


## Points [param camera] at [param head] the way a portrait does: in front of its face at [param metres], turned [param yaw] degrees
## round it, [param rise] above it. For close-up cameras as well as portraits.
static func frame_head(cam: Camera3D, head: Node3D, metres: float, yaw: float, rise: float, axis := Vector3(0, 0, -1)) -> void:
	var basis := head.global_basis.orthonormalized()
	var forward := (basis * axis).normalized()
	# Keep the camera level: the face's forward along the ground, so a nod doesn't roll the portrait.
	var flat := Vector3(forward.x, 0.0, forward.z)
	forward = flat.normalized() if flat.length() > 0.001 else Vector3(0, 0, -1)
	var around := forward.rotated(Vector3.UP, deg_to_rad(yaw))
	var aim := head.global_position + Vector3(0.0, rise, 0.0)
	cam.global_position = aim + around * metres
	cam.look_at(aim, Vector3.UP)


## The current picture, as an image: a still portrait to save. Renders a frame first if it isn't rendering already.
func capture() -> Image:
	if render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
	return get_texture().get_image()


func _place_camera() -> void:
	camera.fov = fov_degrees
	if target and target.is_inside_tree():
		frame_head(camera, target, distance, yaw_degrees, height, face_axis)
