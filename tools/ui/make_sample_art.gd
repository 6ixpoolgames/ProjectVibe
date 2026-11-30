# Written by Claude (claude-opus-5-5), 2026-11-30: makes the sample art the skin editor shows art skins with (UI proposal step 4),
# drawn in code so the base needs no art files from outside: a gold nine-slice panel frame, a button frame, five UI sounds, and a
# "Framed" sample skin using them (with corner ornaments over windows), saved where the skin editor lists skins.
# Two runs, as a new image has to be imported before a skin can point at it:
#   bash tools/godot_run.sh --headless --path . --script res://tools/ui/make_sample_art.gd -- --art
#   bash tools/godot_run.sh --headless --import --path .
#   bash tools/godot_run.sh --headless --path . --script res://tools/ui/make_sample_art.gd -- --skin
extends SceneTree

const FOLDER := "res://assets/ui/samples"
const SKIN_PATH := "res://assets/ui/skins/sample_framed.tres"
const RATE := 22050


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(FOLDER)
	if "--art" in args:
		_frame(FOLDER.path_join("frame_gold.png"), 48, Color(0.08, 0.07, 0.06, 0.96), Color(0.78, 0.62, 0.3), 3, true)
		_frame(FOLDER.path_join("button_frame.png"), 32, Color(0.2, 0.17, 0.13), Color(0.65, 0.52, 0.27), 2, false)
		_sound("hover", 1400.0, 1400.0, 0.03, 0.18)
		_sound("click", 900.0, 600.0, 0.05, 0.35)
		_sound("open", 500.0, 900.0, 0.12, 0.25)
		_sound("close", 900.0, 500.0, 0.10, 0.22)
		_sound("error", 180.0, 140.0, 0.16, 0.3)
		print("make_sample_art: art written to %s; import it, then run again with --skin" % FOLDER)
	if "--skin" in args:
		var skin := UISkin.new()
		skin.panel_frame = load(FOLDER.path_join("frame_gold.png"))
		skin.button_frame = load(FOLDER.path_join("button_frame.png"))
		skin.frame_margin = 14
		skin.window_overlay = load(FOLDER.path_join("window_corners.tscn"))
		skin.body_font = UIFonts.font(&"literata")
		skin.heading_font = UIFonts.font(&"cinzel")
		skin.accent_color = Color(0.85, 0.66, 0.3)
		skin.text_color = Color(0.93, 0.89, 0.8)
		skin.muted_text_color = Color(0.68, 0.63, 0.54)
		skin.button_color = Color(0.22, 0.18, 0.13)
		skin.border_color = Color(0.55, 0.44, 0.24)
		skin.panel_color = Color(0.1, 0.08, 0.06, 0.95)
		skin.open_transition = UISkin.Transition.SCALE
		for kind in ["hover", "click", "open", "close", "error"]:
			skin.set(kind + "_sound", load(FOLDER.path_join(kind + ".wav")))
		DirAccess.make_dir_recursive_absolute(SKIN_PATH.get_base_dir())
		print("make_sample_art: skin %s (%s)" % [SKIN_PATH, error_string(ResourceSaver.save(skin, SKIN_PATH))])
	quit()


# A square frame: a fill, a border, a lighter line inside it, and (ornate) a diamond at each corner, which a nine-slice keeps
# unstretched.
func _frame(path: String, size: int, fill: Color, border: Color, width: int, ornate: bool) -> void:
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(fill)
	for i in width:
		for t in size:
			for point in [Vector2i(t, i), Vector2i(t, size - 1 - i), Vector2i(i, t), Vector2i(size - 1 - i, t)]:
				image.set_pixelv(point, border)
	# A lighter inner line, one pixel inside the border.
	var inner := border.lerp(fill, 0.55)
	for t in range(width + 1, size - width - 1):
		for point in [Vector2i(t, width + 1), Vector2i(t, size - width - 2), Vector2i(width + 1, t), Vector2i(size - width - 2, t)]:
			image.set_pixelv(point, inner)
	if ornate:
		for corner in [Vector2i(0, 0), Vector2i(size - 1, 0), Vector2i(0, size - 1), Vector2i(size - 1, size - 1)]:
			for y in 9:
				for x in 9:
					if absi(x - 4) + absi(y - 4) <= 4:
						var at := Vector2i(clampi(corner.x + (x - 4) + (4 if corner.x == 0 else -4), 0, size - 1), clampi(corner.y + (y - 4) + (4 if corner.y == 0 else -4), 0, size - 1))
						image.set_pixelv(at, border.lightened(0.25))
	image.save_png(path)


# A short tone sliding from one pitch to another, fading out.
func _sound(kind: String, from_hz: float, to_hz: float, seconds: float, loudness: float) -> void:
	var count := roundi(seconds * RATE)
	var frames := PackedVector2Array()
	frames.resize(count)
	var phase := 0.0
	for i in count:
		var t := float(i) / count
		phase += lerpf(from_hz, to_hz, t) / RATE
		var envelope := minf(1.0, i / (0.004 * RATE)) * (1.0 - t) * (1.0 - t)
		var value := sin(TAU * phase) * 0.7 + sin(TAU * phase * 2.0) * 0.3
		frames[i] = Vector2.ONE * value * envelope * loudness
	VoiceSynth.to_wav(frames, RATE).save_to_wav(FOLDER.path_join(kind + ".wav"))
