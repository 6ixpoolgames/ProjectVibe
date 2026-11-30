# Written by Claude (claude-opus-5-5), 2026-11-30. History: ui/CHANGELOG.md.
## A window for designing a [UISkin] while the game runs: every setting the skin exports as a row (sliders, dropdowns, switches,
## colour pickers, font and file pickers), grouped as in the inspector, with the code's own descriptions as tooltips. Every change
## restyles the whole UI at once. Skins are saved, loaded, started from a style, undone, and one can be made the game's default.
##
## Rows are built from the skin's exported properties, so a setting added to [UISkin] shows up here with nothing else to do. Run from
## the editor, skins save into the project ([constant PROJECT_FOLDER]); in a build, into the user folder.
## [codeblock]
## UIManager.open_screen(SkinEditor.new(my_skin), null, &"skin_editor")
## [/codeblock]
class_name SkinEditor
extends UIWindow

## Where skins are saved when run from the editor: part of the project.
const PROJECT_FOLDER := "res://assets/ui/skins"
## Where skins are saved in a build (the project's files are read-only there).
const USER_FOLDER := "user://skins"
## Saves and the list of saved skins use this folder instead, when set. Tests set it, so they never write into the project.
# An instance setting, not a static one: as a static variable, with a test referring to this class by type, Godot kept about 150
# scripts alive at exit (reported as leaks).
var folder_override := ""

## How many changes Undo remembers.
const UNDO_LIMIT := 50

## Style presets: starting points that set the shape settings only (corners, borders, slant, shadow).
const STYLES := {
	"Sharp": {"corner_radius": 2, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 1, "button_border_width": 0, "button_skew": 0.0, "shadow_size": 0},
	"Rounded": {"corner_radius": 8, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 0, "button_border_width": 0, "button_skew": 0.0, "shadow_size": 0},
	"Thin line": {"corner_radius": 0, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 1, "button_border_width": 1, "button_skew": 0.0, "shadow_size": 0},
	"Bevelled": {"corner_radius": 10, "corner_style": UISkin.CornerStyle.BEVELLED, "border_width": 2, "button_border_width": 1, "button_skew": 0.0, "shadow_size": 0},
	"Slanted": {"corner_radius": 0, "corner_style": UISkin.CornerStyle.ROUNDED, "border_width": 1, "button_border_width": 0, "button_skew": 0.2, "shadow_size": 8},
}

## A change was made (by a row, a style, Undo or a load): the skin and the UI are restyled already.
signal skin_changed

## The skin being edited.
var skin: UISkin
## Where it was last saved or loaded from; empty if never.
var skin_path := ""

var _rows: VBoxContainer
var _name: LineEdit
var _status: Label
var _load: OptionButton
var _undo: Array[Array] = []
var _descriptions := {}
var _file_dialog: FileDialog


func _init(edited: UISkin = null) -> void:
	super()
	skin = edited if edited else UISkin.new()
	title = "Skin editor"
	default_size = Vector2(420, 640)
	placement = Placement.TOP_LEFT
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(column)
	_build_top(column)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_child(_rows)
	_status = Label.new()
	_status.theme_type_variation = UISkin.SMALL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)


func _on_opened() -> void:
	super()
	_refresh_load_list()
	rebuild_rows()


## Makes the skin [param edited] the one being edited (and the UI's, through the current preset), and refills the rows.
func edit(edited: UISkin, path := "") -> void:
	skin = edited
	skin_path = path
	_name.text = path.get_file().get_basename() if not path.is_empty() else "new_skin"
	UIManager.preset.skin = skin
	_undo.clear()
	_restyle()
	rebuild_rows()


## Sets one of the skin's settings, remembering the old value for Undo, and restyles.
func set_value(property: StringName, value: Variant) -> void:
	_undo.append([property, skin.get(property)])
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()
	skin.set(property, value)
	_restyle()


## Takes back the last change. False if there's none.
func undo() -> bool:
	if _undo.is_empty():
		return false
	var last: Array = _undo.pop_back()
	skin.set(last[0], last[1])
	_restyle()
	rebuild_rows()
	return true


## Applies a style preset ([constant STYLES]): its shape settings, in one Undo step each.
func apply_style(style: String) -> void:
	if not STYLES.has(style):
		return
	for property in STYLES[style]:
		set_value(property, STYLES[style][property])
	rebuild_rows()


## Where a skin named [param skin_name] is saved: the project when run from the editor, else the user folder.
func save_path_for(skin_name: String) -> String:
	var folder := folder_override if not folder_override.is_empty() else (PROJECT_FOLDER if OS.has_feature("editor") else USER_FOLDER)
	return folder.path_join(skin_name.to_snake_case() + ".tres")


## Saves the skin as [param skin_name] (default: the name field's). OK or the error.
func save(skin_name := "") -> Error:
	var file_name := skin_name if not skin_name.is_empty() else _name.text
	if file_name.strip_edges().is_empty():
		file_name = "new_skin"
	var path := save_path_for(file_name)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var error := ResourceSaver.save(skin, path)
	if error == OK:
		skin_path = path
		_name.text = path.get_file().get_basename()
		_say("Saved %s" % _shown_path(path))
		_refresh_load_list()
	else:
		_say("Couldn't save %s (error %d)" % [_shown_path(path), error])
	return error


## Saves a copy of the skin as the game's default: what every preset without a skin of its own starts from. From the editor only (it
## writes into the project).
func use_as_default() -> Error:
	if not OS.has_feature("editor"):
		_say("The game's default is part of the project: make it from the editor.")
		return ERR_UNAVAILABLE
	DirAccess.make_dir_recursive_absolute(UISkin.DEFAULT_PATH.get_base_dir())
	var error := ResourceSaver.save(skin.duplicate(), UISkin.DEFAULT_PATH)
	_say(("Saved as the game's default skin: %s" % UISkin.DEFAULT_PATH) if error == OK else "Couldn't save the default (error %d)" % error)
	return error


## The skins saved so far, by path: the project's and the user folder's.
func saved_skins() -> PackedStringArray:
	var found := PackedStringArray()
	for folder: String in ([folder_override] if not folder_override.is_empty() else [PROJECT_FOLDER, USER_FOLDER]):
		if not DirAccess.dir_exists_absolute(folder):
			continue # no user skins saved yet
		for file in DirAccess.get_files_at(folder):
			# Godot lists an exported project's resources by their remapped name.
			var path := folder.path_join(file.trim_suffix(".remap"))
			if path.get_extension() == "tres" and load(path) is UISkin:
				found.append(path)
	return found


## Loads the skin saved at [param path] to edit. OK or the error.
func load_skin(path: String) -> Error:
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as UISkin
	if loaded == null:
		_say("%s isn't a skin" % _shown_path(path))
		return ERR_INVALID_DATA
	edit(loaded, path)
	_say("Loaded %s" % _shown_path(path))
	return OK


## Builds the rows again from the skin's exported settings.
func rebuild_rows() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_read_descriptions()
	# A group's heading shows only once one of its settings does: Godot's own groups (Resource) hold none of the skin's.
	var pending_heading := ""
	for property in skin.get_property_list():
		var usage: int = property["usage"]
		if usage & PROPERTY_USAGE_GROUP:
			pending_heading = property["name"]
			continue
		if not (usage & PROPERTY_USAGE_SCRIPT_VARIABLE and usage & PROPERTY_USAGE_EDITOR):
			continue
		if not pending_heading.is_empty():
			var heading := Label.new()
			heading.theme_type_variation = UIWindow.TITLE
			heading.text = pending_heading
			_rows.add_child(heading)
			pending_heading = ""
		_add_row(property)


## The text size group of the editor's own buttons and dropdowns ([UITextFit]).
const TOOLBAR := &"skin_editor_toolbar"
## The text size group of the settings' dropdowns and buttons, one per row.
const VALUES := &"skin_editor_values"


func _build_top(column: VBoxContainer) -> void:
	var name_row := HBoxContainer.new()
	column.add_child(name_row)
	_name = LineEdit.new()
	_name.text = "new_skin"
	_name.tooltip_text = "The skin's name: its file name when saved."
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_name)
	_button(name_row, "Save", "Save the skin under its name (into the project when run from the editor, else the user folder).",
		func() -> void: save())
	_button(name_row, "Undo", "Take back the last change.", func() -> void:
		if not undo():
			_say("Nothing to undo."))
	var load_row := HBoxContainer.new()
	column.add_child(load_row)
	_load = OptionButton.new()
	_load.tooltip_text = "Open a saved skin to keep working on it."
	_load.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_load.size_flags_stretch_ratio = 1.6
	_load.fit_to_longest_item = false
	_load.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_load.item_selected.connect(func(index: int) -> void:
		var path: String = _load.get_item_metadata(index)
		if not path.is_empty():
			load_skin(path))
	load_row.add_child(_load)
	UITextFit.set_group(_load, TOOLBAR)
	# Load has its row to itself, so a long skin name shows; New and Style share the next.
	var style_row := HBoxContainer.new()
	column.add_child(style_row)
	_button(style_row, "New", "Start a new skin from the base defaults.", func() -> void:
		edit(UISkin.new())
		_say("A new skin, from the base defaults."))
	var style := OptionButton.new()
	style.tooltip_text = "Start from a style: it sets the corners, borders, slant and shadow, which you can then tune."
	style.add_item("Style...")
	# Shares the row with Load rather than taking the width of its longest style name.
	style.fit_to_longest_item = false
	style.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	style.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for style_name in STYLES:
		style.add_item(style_name)
	style.item_selected.connect(func(index: int) -> void:
		if index > 0:
			apply_style(style.get_item_text(index))
		style.select(0))
	style_row.add_child(style)
	UITextFit.set_group(style, TOOLBAR)
	var default_row := HBoxContainer.new()
	column.add_child(default_row)
	_button(default_row, "Use as game default", "Save this skin as the one every game without its own starts from (" + UISkin.DEFAULT_PATH + "). From the editor.",
		func() -> void: use_as_default())


func _refresh_load_list() -> void:
	if _load == null:
		return
	_load.clear()
	_load.add_item("Load a skin...")
	_load.set_item_metadata(0, "")
	for path in saved_skins():
		_load.add_item(_shown_path(path))
		_load.set_item_metadata(_load.item_count - 1, path)
	_load.select(0)


func _add_row(property: Dictionary) -> void:
	var key := StringName(property["name"])
	var label_text := String(key).capitalize()
	var tooltip: String = _descriptions.get(key, label_text)
	var value: Variant = skin.get(key)
	var row := HBoxContainer.new()
	row.name = String(key)
	_rows.add_child(row)
	var label := Label.new()
	label.text = label_text
	label.tooltip_text = tooltip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	label.custom_minimum_size = Vector2(150, 0)
	label.clip_text = true
	row.add_child(label)
	var hint: int = property["hint"]
	var hint_string: String = property["hint_string"]
	match property["type"]:
		TYPE_INT, TYPE_FLOAT:
			if hint == PROPERTY_HINT_ENUM:
				var choice := OptionButton.new()
				for item in hint_string.split(","):
					choice.add_item(item.get_slice(":", 0))
				choice.select(int(value))
				choice.item_selected.connect(func(index: int) -> void: set_value(key, index))
				_fill(row, choice, tooltip)
			else:
				_slider_row(row, key, property["type"] == TYPE_INT, hint, hint_string, value, tooltip)
		TYPE_BOOL:
			var toggle := CheckButton.new()
			toggle.button_pressed = value
			toggle.toggled.connect(func(on: bool) -> void: set_value(key, on))
			_fill(row, toggle, tooltip)
		TYPE_COLOR:
			var picker := ColorPickerButton.new()
			picker.color = value
			picker.custom_minimum_size = Vector2(0, 28)
			picker.color_changed.connect(func(color: Color) -> void: set_value(key, color))
			_fill(row, picker, tooltip)
		TYPE_OBJECT:
			if hint_string == "Font":
				_font_row(row, key, value, tooltip)
			else:
				_file_row(row, key, hint_string, value, tooltip)
		_:
			var unsupported := Label.new()
			unsupported.theme_type_variation = UISkin.SMALL
			unsupported.text = "(set in the inspector)"
			_fill(row, unsupported, tooltip)


func _slider_row(row: HBoxContainer, key: StringName, whole: bool, hint: int, hint_string: String, value: Variant, tooltip: String) -> void:
	var parts := hint_string.split(",")
	var slider := HSlider.new()
	slider.min_value = parts[0].to_float() if hint == PROPERTY_HINT_RANGE and parts.size() > 1 else 0.0
	slider.max_value = parts[1].to_float() if hint == PROPERTY_HINT_RANGE and parts.size() > 1 else 100.0
	slider.step = parts[2].to_float() if hint == PROPERTY_HINT_RANGE and parts.size() > 2 and parts[2].is_valid_float() else (1.0 if whole else 0.01)
	slider.value = value
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_fill(row, slider, tooltip)
	var readout := Label.new()
	readout.theme_type_variation = UISkin.MONO
	readout.custom_minimum_size = Vector2(52, 0)
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var shown := func(v: float) -> String: return str(roundi(v)) if whole else str(snappedf(v, slider.step))
	readout.text = shown.call(float(value))
	row.add_child(readout)
	# Undo takes one step per drag, not one per pixel moved.
	var dragging := [false]
	slider.drag_started.connect(func() -> void:
		dragging[0] = true
		_undo.append([key, skin.get(key)]))
	slider.drag_ended.connect(func(_changed: bool) -> void: dragging[0] = false)
	slider.value_changed.connect(func(v: float) -> void:
		readout.text = shown.call(v)
		if dragging[0]:
			skin.set(key, roundi(v) if whole else v)
			_restyle()
		else:
			set_value(key, roundi(v) if whole else v))


func _font_row(row: HBoxContainer, key: StringName, value: Font, tooltip: String) -> void:
	var ids := UIFonts.ids()
	var choice := OptionButton.new()
	for id in ids:
		choice.add_item(UIFonts.display_name(id))
		choice.set_item_tooltip(choice.item_count - 1, UIFonts.description(id))
	choice.add_item("From a file...")
	# An unset number font means JetBrains Mono (the skin's fallback), not Godot's default.
	var shown: Font = value if value or key != &"mono_font" else UIFonts.font(&"jetbrains_mono")
	var current := ids.find(UIFonts.id_of(shown))
	choice.select(current if current >= 0 or shown == null else ids.size())
	choice.fit_to_longest_item = false
	choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	choice.item_selected.connect(func(index: int) -> void:
		if index < ids.size():
			set_value(key, UIFonts.font(ids[index]))
		else:
			_pick_file(key, PackedStringArray(["*.ttf, *.otf, *.woff, *.woff2 ; Fonts"])))
	_fill(row, choice, tooltip)


func _file_row(row: HBoxContainer, key: StringName, type_name: String, value: Resource, tooltip: String) -> void:
	var pick := Button.new()
	pick.text = value.resource_path.get_file() if value and not value.resource_path.is_empty() else ("(set)" if value else "None: pick a file...")
	pick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pick.clip_text = true
	UITextFit.leave_alone(pick) # a file name: cut short, not shrunk
	var filters := {"Texture2D": "*.png, *.jpg, *.jpeg, *.webp, *.svg ; Images", "AudioStream": "*.wav, *.ogg ; Sounds",
		"Theme": "*.tres, *.theme ; Themes", "PackedScene": "*.tscn, *.scn ; Scenes"}
	pick.pressed.connect(func() -> void: _pick_file(key, PackedStringArray([filters.get(type_name, "*.tres ; Resources")])))
	_fill(row, pick, tooltip)
	var clear := Button.new()
	clear.text = "x"
	clear.tooltip_text = "Clear: none."
	clear.pressed.connect(func() -> void:
		set_value(key, null)
		rebuild_rows())
	row.add_child(clear)


# A file chooser for a resource setting: the project's files from the editor, the computer's in a build.
func _pick_file(key: StringName, filters: PackedStringArray) -> void:
	if _file_dialog:
		_file_dialog.queue_free()
	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_RESOURCES if OS.has_feature("editor") else FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = filters
	_file_dialog.theme = UIManager.theme
	_file_dialog.file_selected.connect(func(path: String) -> void:
		var resource := _load_file(path)
		if resource:
			set_value(key, resource)
			_say("Set %s to %s" % [String(key).capitalize(), path.get_file()])
		else:
			_say("Couldn't load %s" % path)
		rebuild_rows())
	_file_dialog.canceled.connect(rebuild_rows)
	UIManager.layer_node(UILayers.Layer.POPUPS).add_child(_file_dialog)
	_file_dialog.popup_centered_ratio(0.6)


# Project files load as imported resources; outside files (in a build) load straight from disk.
static func _load_file(path: String) -> Resource:
	if path.begins_with("res://") or (path.begins_with("user://") and ResourceLoader.exists(path)):
		return load(path)
	match path.get_extension().to_lower():
		"png", "jpg", "jpeg", "webp", "svg":
			var image := Image.load_from_file(path)
			return ImageTexture.create_from_image(image) if image else null
		"ttf", "otf", "woff", "woff2":
			var font := FontFile.new()
			return font if font.load_dynamic_font(path) == OK else null
		"wav":
			return AudioStreamWAV.load_from_file(path)
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path)
	return null


# The skin's own doc comments, from its script, as tooltips: the "##" lines above each exported setting.
func _read_descriptions() -> void:
	if not _descriptions.is_empty():
		return
	var script := skin.get_script() as Script
	var source := script.source_code if script else ""
	var notes := PackedStringArray()
	for line in source.split("\n"):
		var text := line.strip_edges()
		if text.begins_with("##"):
			notes.append(text.trim_prefix("##").strip_edges())
		elif text.begins_with("@export") and " var " in text:
			var key := text.get_slice(" var ", 1).get_slice(" ", 0).get_slice(":", 0)
			_descriptions[StringName(key)] = _plain(" ".join(notes))
			notes.clear()
		elif not text.is_empty():
			notes.clear()


# Godot's doc markup turned into plain text for a tooltip.
static func _plain(text: String) -> String:
	var regex := RegEx.create_from_string("\\[(?:member|method|constant|enum|param|signal) ([^\\]]+)\\]")
	var plain := regex.sub(text, "$1", true)
	for tag in ["[code]", "[/code]", "[br]", "[b]", "[/b]", "[i]", "[/i]"]:
		plain = plain.replace(tag, " " if tag == "[br]" else "")
	return plain.strip_edges()


func _fill(row: HBoxContainer, control: Control, tooltip: String) -> void:
	control.tooltip_text = tooltip
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if control is BaseButton:
		control.focus_mode = Control.FOCUS_NONE
	if control is Button:
		UITextFit.set_group(control, VALUES) # every row's dropdown and picker reads at one size
	row.add_child(control)


func _button(parent: Control, text: String, tooltip: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	UITextFit.set_group(button, TOOLBAR) # the toolbar's buttons share one text size
	parent.add_child(button)


func _restyle() -> void:
	UIManager.restyle()
	skin.emit_changed()
	skin_changed.emit()


func _say(text: String) -> void:
	_status.text = text


static func _shown_path(path: String) -> String:
	return path if path.begins_with("res://") else "user folder: " + path.get_file()
