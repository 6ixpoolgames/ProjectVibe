# Written by Claude (claude-opus-5-5), 2026-12-08. History: ui/CHANGELOG.md.
## Pictures of every skin's pause menu with its second button focused, as a controller player sees it: for checking that focus
## stands out and labels stay readable (guidelines F1, F2) after a skin or the focus look changes. One PNG per skin.
## [br][code]godot --path . -s res://assets/scripts/ui/tools/focus_preview.gd -- --out=<folder>[/code]
extends SceneTree

const SKINS := "res://assets/ui/skins/"
const CELL := Vector2i(420, 330)

var _out := "user://focus_preview"
var _views: Array[SubViewport] = []


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			_out = argument.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_out)
	var files := Array(DirAccess.get_files_at(SKINS)).filter(func(f: String) -> bool: return f.ends_with(".tres"))
	files.sort()
	for file: String in files:
		var view := _menu(load(SKINS + file) as UISkin)
		view.name = file.get_basename()
		_views.append(view)
	_save.call_deferred()


# A pause menu in the skin, in a view of its own.
func _menu(skin: UISkin) -> SubViewport:
	var view := SubViewport.new()
	view.size = CELL
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var back := ColorRect.new()
	back.color = Color(0.22, 0.26, 0.24)
	back.size = CELL
	view.add_child(back)
	var panel := PanelContainer.new()
	panel.theme = skin.build_theme()
	panel.position = Vector2(30, 20)
	panel.custom_minimum_size = Vector2(CELL.x - 60, CELL.y - 40)
	view.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	panel.add_child(rows)
	var title := Label.new()
	title.text = "Paused"
	title.theme_type_variation = UISkin.HEADING
	rows.add_child(title)
	var buttons: Array[Button] = []
	for text in ["Resume", "Settings", "Quit to title"]:
		var button := Button.new()
		button.text = text
		rows.add_child(button)
		buttons.append(button)
	var hint := Label.new()
	hint.text = "B: back    A: choose"
	hint.theme_type_variation = UISkin.SMALL
	hint.add_theme_color_override(&"font_color", skin.muted_text_color)
	rows.add_child(hint)
	view.set_meta(&"focused", buttons[1])
	return view


func _save() -> void:
	await process_frame
	# A view that isn't on screen never gets keyboard focus, so the focused button's focus style is laid over it, as Godot draws it
	# over a focused button.
	for view in _views:
		var button := view.get_meta(&"focused") as Button
		var overlay := Panel.new()
		overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		overlay.add_theme_stylebox_override(&"panel", button.get_theme_stylebox(&"focus"))
		overlay.position = button.global_position
		overlay.size = button.size
		view.add_child(overlay)
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	for view in _views:
		view.get_texture().get_image().save_png("%s/%s.png" % [_out, view.name])
	print("FOCUS PREVIEW saved: ", _views.size())
	quit()
