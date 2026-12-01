# Written by Claude (claude-opus-5-5), 2026-12-01: runs audio_rooms_sample.tscn, the rooms test (audio spec 3.3): a house in a field.
# Walk in and out and listen. A test bed: what it does for convenience isn't a rule of the base.
#
#   - The house is an AudioVolume: Room reverb, room tone ambience, and interior settings: inside, the bird outside is quieter and
#     muffled; outside, the knocking inside is. Through the doorway you hear the change as you cross.
#   - The field is a bigger AudioVolume of lower priority: wind ambience, no reverb, no muffling (an open space).
#   - WASD to move, the mouse to look (click to capture it, Esc to free it), Space and Ctrl up and down, Shift faster.
extends Node3D

const SOUNDS := "res://assets/audio/placeholder/"
const HOUSE_SIZE := Vector3(8.0, 3.2, 6.0)
const HOUSE_AT := Vector3(0.0, 0.0, -6.0)

var _camera: Camera3D
var _yaw := 0.0
var _pitch := -0.05
var _status: Label
var _house: AudioVolume
var _knock: SoundDefinition
var _chirp: SoundDefinition
var _knock_spot := Vector3.ZERO
var _bird_spot := Vector3.ZERO
var _added: Array[GameModeModule] = []
var _clock := 0.0
var _next_knock := 0.5
var _next_chirp := 1.5


func _ready() -> void:
	for script in [SoundManager, AudioVolumeManager]:
		if GameMode.get_module(script) == null:
			var module: GameModeModule = script.new()
			module.name = script.get_global_name()
			GameMode.add_module(module)
			_added.append(module)
	_build_world()
	_build_house()
	_build_field()
	_knock = load(SOUNDS + "hit.tres")
	_chirp = load(SOUNDS + "chirp.tres")
	_knock_spot = HOUSE_AT + Vector3(-2.0, 1.0, -1.5)
	_bird_spot = Vector3(9.0, 3.0, 6.0)
	_camera = Camera3D.new()
	_camera.position = Vector3(0.0, 1.7, 6.0)
	add_child(_camera)
	_camera.make_current()
	_status = Label.new()
	_status.position = Vector2(14, 10)
	var layer := CanvasLayer.new()
	layer.add_child(_status)
	add_child(layer)


func _exit_tree() -> void:
	for module in _added:
		if is_instance_valid(module):
			GameMode.remove_module(module)


func _process(delta: float) -> void:
	_fly(delta)
	_clock += delta
	var sounds := SoundManager.of(get_tree())
	if sounds and _clock >= _next_knock:
		_next_knock = _clock + 1.2
		sounds.play_at(_knock, _knock_spot)
	if sounds and _clock >= _next_chirp:
		_next_chirp = _clock + 2.6
		sounds.play_at(_chirp, _bird_spot)
	var volumes := GameMode.get_module(AudioVolumeManager) as AudioVolumeManager
	var where: AudioVolume = volumes.listener_volume if volumes else null
	var place := "in the house (Room reverb, room tone)" if where == _house else ("in the field (wind)" if where else "outside every volume")
	_status.text = "You are %s.\nThe knocking is %s; the bird is %s.\nWASD move, mouse look (click), Space/Ctrl up/down, Shift faster." % [
		place, "clear" if where == _house else "muffled, through the walls", "muffled, through the walls" if where == _house else "clear"]


func _unhandled_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= motion.relative.x * 0.003
		_pitch = clampf(_pitch - motion.relative.y * 0.003, -1.4, 1.4)
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _fly(delta: float) -> void:
	_camera.rotation = Vector3(_pitch, _yaw, 0.0)
	var wanted := Vector3(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_SPACE)) - float(Input.is_physical_key_pressed(KEY_CTRL)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W)))
	var speed := 9.0 if Input.is_physical_key_pressed(KEY_SHIFT) else 4.0
	var flat := Basis(Vector3.UP, _yaw)
	_camera.position += (flat * Vector3(wanted.x, 0.0, wanted.z) + Vector3(0.0, wanted.y, 0.0)) * speed * delta


func _build_world() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_SKY
	environment.environment.sky = Sky.new()
	environment.environment.sky.sky_material = ProceduralSkyMaterial.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	add_child(environment)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80, 80)
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color(0.32, 0.5, 0.25)
	plane.material = grass
	ground.mesh = plane
	add_child(ground)
	var bird := MeshInstance3D.new()
	var marker := SphereMesh.new()
	marker.radius = 0.25
	marker.height = 0.5
	var blue := StandardMaterial3D.new()
	blue.albedo_color = Color(0.3, 0.55, 1.0)
	marker.material = blue
	bird.mesh = marker
	bird.position = Vector3(9.0, 3.0, 6.0)
	add_child(bird)


# Four walls and a roof with a doorway in the front wall, and the volume covering its inside.
func _build_house() -> void:
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.55, 0.4, 0.28)
	var half := HOUSE_SIZE / 2.0
	var walls := [
		[Vector3(0, half.y, -half.z), Vector3(HOUSE_SIZE.x, HOUSE_SIZE.y, 0.2)], # back
		[Vector3(-half.x, half.y, 0), Vector3(0.2, HOUSE_SIZE.y, HOUSE_SIZE.z)], # left
		[Vector3(half.x, half.y, 0), Vector3(0.2, HOUSE_SIZE.y, HOUSE_SIZE.z)], # right
		[Vector3(-2.6, half.y, half.z), Vector3(2.8, HOUSE_SIZE.y, 0.2)], # front, left of the door
		[Vector3(2.6, half.y, half.z), Vector3(2.8, HOUSE_SIZE.y, 0.2)], # front, right of the door
		[Vector3(0, HOUSE_SIZE.y - 0.5, half.z), Vector3(2.4, 1.0, 0.2)], # above the door
		[Vector3(0, HOUSE_SIZE.y, 0), Vector3(HOUSE_SIZE.x + 0.4, 0.2, HOUSE_SIZE.z + 0.4)], # roof
	]
	for wall in walls:
		var mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = wall[1]
		box.material = wood
		mesh.mesh = box
		mesh.position = HOUSE_AT + wall[0]
		add_child(mesh)
	var table := MeshInstance3D.new()
	var top := BoxMesh.new()
	top.size = Vector3(1.2, 0.8, 0.8)
	table.mesh = top
	table.position = HOUSE_AT + Vector3(-2.0, 0.4, -1.5)
	add_child(table)
	_house = AudioVolume.new()
	_house.name = "House"
	_house.reverb = AudioVolume.Reverb.ROOM
	_house.priority = 1
	_house.ambience = load(SOUNDS + "room_tone.wav")
	_house.ambience_volume_db = -18.0
	_house.position = HOUSE_AT + Vector3(0, half.y, 0)
	var shape := CollisionShape3D.new()
	var inside := BoxShape3D.new()
	inside.size = HOUSE_SIZE - Vector3(0.3, 0.3, 0.3)
	shape.shape = inside
	_house.add_child(shape)
	add_child(_house)


# The field: open, wind, lower priority than the house.
func _build_field() -> void:
	var field := AudioVolume.new()
	field.name = "Field"
	field.reverb = AudioVolume.Reverb.NONE
	field.interior = false
	field.priority = 0
	field.ambience = load(SOUNDS + "wind.wav")
	field.ambience_volume_db = -20.0
	var shape := CollisionShape3D.new()
	var area := BoxShape3D.new()
	area.size = Vector3(80, 20, 80)
	shape.shape = area
	shape.position = Vector3(0, 10, 0)
	field.add_child(shape)
	add_child(field)
