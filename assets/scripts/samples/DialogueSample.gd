# Written by Claude (claude-opus-5-5), 2026-11-30: the dialogue sample (dialogue proposal steps 2 to 4): a few speakers talking through
# a DialogueBox with their mumble voices, lines that use every tag and punctuation rule, sliders for the reveal speeds, and a voice
# tuner: every VoiceProfile dial for the chosen speaker, a line to type and hear, and buttons to save the line as a WAV file and the
# voice as a profile. A test bed: what it does for convenience isn't a rule of the base.
# Space, Enter or a click advances; hold to fast-forward.
extends Control

const BOX_SCENE := preload("res://assets/scenes/dialogue/dialogue_box.tscn")

var box: DialogueBox
var settings := DialogueRevealSettings.new()
var player := DialoguePlayerSettings.new()
var _event_log: Label
var _voice_readout: Label
var _speakers := {}
var _tuned_speaker: DialogueSpeaker
var _tuner_grid: GridContainer
var _say_text: LineEdit
var _status: Label


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.12, 0.13, 0.16)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	_make_speakers()

	box = BOX_SCENE.instantiate()
	box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	box.offset_top = -170
	box.offset_left = 40
	box.offset_right = -40
	box.offset_bottom = -20
	box.hide_when_done = false
	add_child(box)
	box.revealer.settings = settings
	box.revealer.player_settings = player
	box.event_reached.connect(_on_event)
	box.queue_finished.connect(func() -> void: _log("(the end: press Restart)"))
	box.revealer.line_started.connect(_show_voice_events)

	_voice_readout = Label.new()
	_voice_readout.position = Vector2(360, 16)
	_voice_readout.custom_minimum_size = Vector2(760, 0)
	_voice_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_voice_readout.add_theme_font_size_override(&"font_size", 13)
	add_child(_voice_readout)

	_build_panel()
	_build_tuner()
	play()


func _make_speakers() -> void:
	var mira := DialogueSpeaker.make("Mira", Color(1.0, 0.75, 0.4))
	mira.voice = VoiceProfile.new()
	mira.voice.base_pitch_hz = 230.0
	mira.voice.moods[&"angry"] = VoiceMood.make(2.0, 1.6, 1.3, 0.25)
	mira.voice.moods[&"calm"] = VoiceMood.make(-1.0, 0.7, 0.9, -0.1)
	_speakers["Mira"] = mira
	var pip := DialogueSpeaker.make("Pip", Color(0.55, 0.9, 0.5))
	pip.reveal_speed_scale = 1.8
	pip.voice = VoiceProfile.new()
	pip.voice.waveform = VoiceProfile.Waveform.PULSE
	pip.voice.pulse_width = 0.25
	pip.voice.base_pitch_hz = 330.0
	pip.voice.pitch_range = 7.0
	pip.voice.formant_shift = 1.25
	pip.voice.max_syllables_per_second = 16.0
	_speakers["Pip"] = pip
	var bram := DialogueSpeaker.make("Old Bram", Color(0.6, 0.75, 1.0))
	bram.reveal_speed_scale = 0.6
	bram.voice = VoiceProfile.new()
	bram.voice.waveform = VoiceProfile.Waveform.SAW
	bram.voice.base_pitch_hz = 100.0
	bram.voice.formant_shift = 0.85
	bram.voice.vibrato_depth = 0.35
	bram.voice.vibrato_rate = 4.5
	bram.voice.volume_db = -3.0
	_speakers["Old Bram"] = bram
	var robot := DialogueSpeaker.make("Beeper", Color(0.8, 0.8, 0.85))
	robot.voice = VoiceProfile.new()
	robot.voice.waveform = VoiceProfile.Waveform.SINE
	robot.voice.consonant_strength = 0.0
	robot.voice.formant_strength = 0.0
	robot.voice.base_pitch_hz = 520.0
	robot.voice.pitch_range = 12.0
	robot.voice.vibrato_depth = 0.0
	_speakers["Beeper"] = robot
	_tuned_speaker = mira


## Plays the sample's conversation from the start.
func play() -> void:
	_event_log.text = "Events:"
	var mira: DialogueSpeaker = _speakers["Mira"]
	var pip: DialogueSpeaker = _speakers["Pip"]
	var bram: DialogueSpeaker = _speakers["Old Bram"]
	var robot: DialogueSpeaker = _speakers["Beeper"]
	box.show_lines([
		DialogueLine.make("Welcome to the dialogue sample. Press [b]Space[/b], [b]Enter[/b] or click to go on; hold to fast-forward.", mira),
		DialogueLine.make("Commas pause a little, full stops more. Questions too? Yes! And this... trails off.", mira),
		DialogueLine.make("I'm Pip and I talk fast, because my speaker's reveal speed is 1.8!", pip),
		DialogueLine.make("And I... [pause=0.6]take my time. [speed=0.5]Very... much... so.[/speed]", bram),
		DialogueLine.make("[mood=angry]I am NOT angry![/mood] I'm calm now. Tags style text too: [color=#ff7070]red[/color], [i]slanted[/i], [wave]wavy[/wave].", mira, &"calm"),
		DialogueLine.make("Something falls.[event=crash] [voice=off]*CRASH*[/voice] Events show on the left as they're reached.", pip),
		DialogueLine.make("Beep boop. I have no consonants and no vowels, only beeps. Is that not lovely?", robot),
		DialogueLine.make("Pi is 3.14, and a dash pauses - like that.[pause] The end.", bram),
	] as Array[DialogueLine])


func _build_panel() -> void:
	var panel := VBoxContainer.new()
	panel.position = Vector2(40, 16)
	panel.custom_minimum_size = Vector2(290, 0)
	add_child(panel)
	_slider(panel, "Letters a second", 0.0, 120.0, 1.0, settings.characters_per_second,
		func(value: float) -> void: settings.characters_per_second = value)
	_slider(panel, "Player text speed", 0.25, 4.0, 0.05, player.text_speed, func(value: float) -> void: player.text_speed = value)
	_slider(panel, "Comma pause (s)", 0.0, 1.0, 0.01, settings.comma_pause, func(value: float) -> void: settings.comma_pause = value)
	_slider(panel, "Sentence pause (s)", 0.0, 1.5, 0.01, settings.sentence_pause,
		func(value: float) -> void: settings.sentence_pause = value)
	_slider(panel, "Ellipsis dot pause (s)", 0.0, 1.0, 0.01, settings.ellipsis_dot_pause,
		func(value: float) -> void: settings.ellipsis_dot_pause = value)
	_slider(panel, "Voice volume", 0.0, 1.0, 0.01, player.voice_volume, func(value: float) -> void:
		player.voice_volume = value
		player.apply_audio())
	var toggles := HBoxContainer.new()
	panel.add_child(toggles)
	var instant := CheckBox.new()
	instant.text = "Instant text"
	instant.focus_mode = Control.FOCUS_NONE
	instant.toggled.connect(func(on: bool) -> void: player.instant_text = on)
	toggles.add_child(instant)
	var voice_on := CheckBox.new()
	voice_on.text = "Voice"
	voice_on.button_pressed = true
	voice_on.focus_mode = Control.FOCUS_NONE
	voice_on.toggled.connect(func(on: bool) -> void:
		player.voice_on = on
		player.apply_audio())
	toggles.add_child(voice_on)
	var restart := Button.new()
	restart.text = "Restart"
	# No focus, so Space and Enter go to the box, not the button.
	restart.focus_mode = Control.FOCUS_NONE
	restart.pressed.connect(play)
	toggles.add_child(restart)
	var note := Label.new()
	note.text = "Speeds apply from the next line."
	panel.add_child(note)
	_event_log = Label.new()
	panel.add_child(_event_log)


func _build_tuner() -> void:
	var tuner := VBoxContainer.new()
	tuner.position = Vector2(360, 110)
	tuner.custom_minimum_size = Vector2(760, 0)
	add_child(tuner)
	var top := HBoxContainer.new()
	tuner.add_child(top)
	var title := Label.new()
	title.text = "Voice tuner:"
	top.add_child(title)
	var picker := OptionButton.new()
	picker.focus_mode = Control.FOCUS_NONE
	for speaker_name in _speakers:
		picker.add_item(speaker_name)
	picker.item_selected.connect(func(index: int) -> void:
		_tuned_speaker = _speakers[picker.get_item_text(index)]
		_fill_tuner())
	top.add_child(picker)
	_say_text = LineEdit.new()
	_say_text.text = "Hello there! How are you doing today? I'm REALLY well, thanks."
	_say_text.custom_minimum_size = Vector2(250, 0)
	_say_text.text_submitted.connect(func(_text: String) -> void: _say())
	top.add_child(_say_text)
	for button_text in ["Say", "Save WAV", "Save profile"]:
		var button := Button.new()
		button.text = button_text
		button.focus_mode = Control.FOCUS_NONE
		top.add_child(button)
		match button_text:
			"Say":
				button.pressed.connect(_say)
			"Save WAV":
				button.pressed.connect(_save_wav)
			_:
				button.pressed.connect(_save_profile)
	_tuner_grid = GridContainer.new()
	_tuner_grid.columns = 3
	_tuner_grid.add_theme_constant_override(&"h_separation", 14)
	tuner.add_child(_tuner_grid)
	_status = Label.new()
	_status.add_theme_font_size_override(&"font_size", 13)
	tuner.add_child(_status)
	_fill_tuner()


func _fill_tuner() -> void:
	for child in _tuner_grid.get_children():
		child.queue_free()
	var profile := _tuned_speaker.voice
	var waveform := OptionButton.new()
	waveform.focus_mode = Control.FOCUS_NONE
	for shape in VoiceProfile.Waveform.keys():
		waveform.add_item(String(shape).capitalize())
	waveform.selected = profile.waveform
	waveform.item_selected.connect(func(index: int) -> void: profile.waveform = index)
	var cell := VBoxContainer.new()
	var label := Label.new()
	label.text = "Waveform"
	cell.add_child(label)
	cell.add_child(waveform)
	_tuner_grid.add_child(cell)
	for dial in [["base_pitch_hz", "Pitch (Hz)", 60.0, 600.0, 1.0], ["pitch_range", "Pitch range (st)", 0.0, 14.0, 0.5],
			["declination", "Drift down (st)", 0.0, 8.0, 0.5], ["question_rise", "Question rise (st)", 0.0, 12.0, 0.5],
			["pulse_width", "Pulse width", 0.05, 0.95, 0.01], ["formant_shift", "Formant shift", 0.5, 2.0, 0.01],
			["formant_strength", "Vowel strength", 0.0, 1.0, 0.01], ["consonant_strength", "Consonant strength", 0.0, 1.0, 0.01],
			["noise_mix", "Noise in hiss", 0.0, 1.0, 0.01], ["vibrato_rate", "Vibrato rate (Hz)", 0.0, 12.0, 0.1],
			["vibrato_depth", "Vibrato depth (st)", 0.0, 2.0, 0.01], ["max_syllables_per_second", "Max syllables a second", 2.0, 30.0, 0.5],
			["syllable_length_max", "Longest syllable (s)", 0.04, 0.6, 0.01], ["attack", "Attack (s)", 0.001, 0.05, 0.001],
			["release", "Release (s)", 0.005, 0.15, 0.001], ["volume_db", "Volume (dB)", -24.0, 12.0, 0.5]]:
		var property: String = dial[0]
		var holder := VBoxContainer.new()
		holder.custom_minimum_size = Vector2(230, 0)
		_tuner_grid.add_child(holder)
		_slider(holder, dial[1], dial[2], dial[3], dial[4], profile.get(property),
			func(value: float) -> void: profile.set(property, value))


# Says the tuner's line in the tuned voice, in the box.
func _say() -> void:
	box.show_line(DialogueLine.make(_say_text.text, _tuned_speaker))


# The tuner's line, voiced offline at the sample's reveal speed.
func _render_tuner_line() -> PackedVector2Array:
	var parsed := DialogueMarkup.parse(_say_text.text)
	var schedule := RevealSchedule.build(parsed, settings, player.text_speed * _tuned_speaker.reveal_speed_scale)
	var events := VoiceScheduler.schedule_events(SyllableSplitter.split(parsed), schedule, _tuned_speaker.voice)
	return VoiceSynth.render_events(events, _tuned_speaker.voice)


func _save_wav() -> void:
	var path := "user://voice_%s.wav" % _tuned_speaker.display_name.to_snake_case()
	var error := VoiceSynth.to_wav(_render_tuner_line()).save_to_wav(path)
	_status.text = ("Saved %s" % ProjectSettings.globalize_path(path)) if error == OK else "Couldn't save the WAV (error %d)" % error


func _save_profile() -> void:
	var path := "user://voice_%s.tres" % _tuned_speaker.display_name.to_snake_case()
	var error := ResourceSaver.save(_tuned_speaker.voice, path)
	_status.text = ("Saved %s" % ProjectSettings.globalize_path(path)) if error == OK else "Couldn't save the profile (error %d)" % error


func _slider(parent: Control, label_text: String, low: float, high: float, step: float, start: float, apply: Callable) -> void:
	var label := Label.new()
	parent.add_child(label)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = start
	slider.focus_mode = Control.FOCUS_NONE
	var show_value := func(value: float) -> void: label.text = "%s: %s" % [label_text, str(snappedf(value, step))]
	slider.value_changed.connect(func(value: float) -> void:
		apply.call(value)
		show_value.call(value))
	show_value.call(start)
	parent.add_child(slider)


# The voice's syllables and their pitches, for the line just started.
func _show_voice_events(line: DialogueLine) -> void:
	var voice := box.voice
	if voice == null or voice.profile == null:
		_voice_readout.text = "Voice: none"
		return
	var words := PackedStringArray()
	var syllables := SyllableSplitter.split(box.revealer.parsed)
	for syllable in syllables:
		var joiner := "-" if syllable.index_in_word > 0 else (" " if not words.is_empty() else "")
		words.append(joiner + syllable.text + syllable.sentence_mark)
	var sounds := PackedStringArray()
	for event in voice.events:
		sounds.append("%s %d" % [event.syllable.text, roundi(event.pitch_hz)])
	_voice_readout.text = "%s's syllables: %s\nVoiced (Hz), %d of %d before the live rate cap: %s" % [line.speaker.display_name,
		"".join(words), voice.events.size(), syllables.size(), "  ".join(sounds)]


func _on_event(event_name: StringName) -> void:
	_log("reached [event=%s]" % event_name)


func _log(text: String) -> void:
	_event_log.text += "\n" + text
