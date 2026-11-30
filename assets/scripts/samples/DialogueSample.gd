# Written by Claude (claude-opus-5-5), 2026-11-30: the dialogue sample, built on the UI framework (dialogue proposal steps 2 to 5;
# UI proposal steps 1 and 2): a few speakers talking through the DialogueScreen, with lines that use every tag and punctuation rule;
# a Reveal window with the designer's reveal speeds; and a Voice tuner window with every VoiceProfile dial for the chosen speaker,
# heard live (the voice re-plans the line as a slider moves; Repeat keeps a line going), a line to type and hear, and Save WAV and
# Save profile. Every control has a tooltip. The player's own settings (text speed, instant text, voices, volumes, UI scale, font,
# opacity) are in Escape > Options, as in a game. A test bed: what it does for convenience isn't a rule of the base.
# Space, Enter or a click advances; hold to fast-forward.
extends Control

## The designer's reveal speeds, shared by every line the sample plays.
var settings := DialogueRevealSettings.new()
## The dialogue screen while it's open, else null.
var screen: DialogueScreen = null
var _speakers := {}
var _tuned_speaker: DialogueSpeaker
var _tuner_grid: GridContainer
var _say_text: LineEdit
var _repeat: CheckBox
var _status: Label
var _event_log: Label
var _voice_readout: Label
var _last_line: DialogueLine = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	UIManager.apply_preset(null)
	var game := ColorRect.new()
	game.color = Color(0.12, 0.13, 0.16)
	game.set_anchors_preset(Control.PRESET_FULL_RECT)
	game.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(game)
	_make_speakers()
	UIManager.screen_opened.connect(_on_screen_opened)
	UIManager.screen_closed.connect(_on_screen_closed)
	_open_reveal_window()
	_open_tuner_window()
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
	if _event_log:
		_event_log.text = "Events:"
	var mira: DialogueSpeaker = _speakers["Mira"]
	var pip: DialogueSpeaker = _speakers["Pip"]
	var bram: DialogueSpeaker = _speakers["Old Bram"]
	var robot: DialogueSpeaker = _speakers["Beeper"]
	_say([
		DialogueLine.make("Welcome to the dialogue sample. Press [b]Space[/b], [b]Enter[/b] or click to go on; hold to fast-forward. Escape opens the pause menu, where Options has the player's own settings.", mira),
		DialogueLine.make("Commas pause a little, full stops more. Questions too? Yes! And this... trails off.", mira),
		DialogueLine.make("I'm Pip and I talk fast, because my speaker's reveal speed is 1.8!", pip),
		DialogueLine.make("And I... [pause=0.6]take my time. [speed=0.5]Very... much... so.[/speed]", bram),
		DialogueLine.make("[mood=angry]I am NOT angry![/mood] I'm calm now. Tags style text too: [color=#ff7070]red[/color], [i]slanted[/i], [wave]wavy[/wave].", mira, &"calm"),
		DialogueLine.make("Something falls.[event=crash] [voice=off]*CRASH*[/voice] Events show in the Reveal window as they're reached.", pip),
		DialogueLine.make("Beep boop. I have no consonants and no vowels, only beeps. Is that not lovely?", robot),
		DialogueLine.make("Pi is 3.14, and a dash pauses - like that.[pause] The end.", bram),
	] as Array[DialogueLine])


func _say(lines: Array[DialogueLine]) -> void:
	DialogueScreen.say(lines)


# Runs inside DialogueScreen.say, before its first line starts: so the reveal settings and the readout catch the first line too.
func _on_screen_opened(opened: UIScreen) -> void:
	var dialogue := opened as DialogueScreen
	if dialogue:
		screen = dialogue
		dialogue.box.revealer.settings = settings
		dialogue.box.event_reached.connect(func(event_name: StringName) -> void: _log("reached [event=%s]" % event_name))
		dialogue.box.revealer.line_started.connect(_show_voice_events)
		dialogue.box.queue_finished.connect(_on_lines_done)


func _on_screen_closed(closed: UIScreen) -> void:
	if closed == screen:
		screen = null


func _on_lines_done() -> void:
	if _repeat and _repeat.button_pressed and _last_line:
		# Said again just after this screen closes (it closes itself when done).
		get_tree().create_timer(0.4).timeout.connect(func() -> void:
			if _repeat.button_pressed and screen == null:
				_say([_last_line] as Array[DialogueLine]))
	else:
		_log("(the end: Restart in this window)")


# The Reveal window: the designer's reveal speeds and the events log.
func _open_reveal_window() -> void:
	var window := UIWindow.new()
	window.title = "Reveal"
	window.default_size = Vector2(320, 400)
	window.placement = UIWindow.Placement.TOP_LEFT
	var rows := VBoxContainer.new()
	window.add_child(rows)
	_slider(rows, "Letters a second", "How many letters appear each second (spaces take no time). 0 shows every line whole at once.",
		0.0, 120.0, 1.0, settings.characters_per_second, func(v: float) -> void: settings.characters_per_second = v)
	_slider(rows, "Comma pause (s)", "The pause after a comma, semicolon, colon or dash.", 0.0, 1.0, 0.01, settings.comma_pause,
		func(v: float) -> void: settings.comma_pause = v)
	_slider(rows, "Sentence pause (s)", "The pause after a full stop, question mark or exclamation mark that ends a sentence.",
		0.0, 1.5, 0.01, settings.sentence_pause, func(v: float) -> void: settings.sentence_pause = v)
	_slider(rows, "Ellipsis dot pause (s)", "The pause after each dot of an ellipsis (...), so trailing off reads slowly.",
		0.0, 1.0, 0.01, settings.ellipsis_dot_pause, func(v: float) -> void: settings.ellipsis_dot_pause = v)
	var note := Label.new()
	note.theme_type_variation = UISkin.SMALL
	note.text = "Speeds apply from the next line."
	rows.add_child(note)
	var restart := Button.new()
	restart.text = "Restart"
	restart.tooltip_text = "Play the sample's conversation again from the start."
	restart.focus_mode = Control.FOCUS_NONE
	restart.pressed.connect(play)
	rows.add_child(restart)
	_event_log = Label.new()
	_event_log.theme_type_variation = UISkin.SMALL
	_event_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_event_log)
	UIManager.open_screen(window, null, &"dialogue_sample_reveal")


# The Voice tuner window: every VoiceProfile dial for the chosen speaker, heard live.
func _open_tuner_window() -> void:
	var window := UIWindow.new()
	window.title = "Voice tuner"
	window.default_size = Vector2(720, 480)
	window.placement = UIWindow.Placement.TOP_RIGHT
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	window.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	var top := HBoxContainer.new()
	rows.add_child(top)
	var picker := OptionButton.new()
	picker.tooltip_text = "Which speaker's voice the sliders change."
	picker.focus_mode = Control.FOCUS_NONE
	for speaker_name in _speakers:
		picker.add_item(speaker_name)
	picker.item_selected.connect(func(index: int) -> void:
		_tuned_speaker = _speakers[picker.get_item_text(index)]
		_fill_tuner())
	top.add_child(picker)
	_say_text = LineEdit.new()
	_say_text.text = "Hello there! How are you doing today? I'm REALLY well, thanks."
	_say_text.tooltip_text = "A line to hear in the chosen voice. Press Enter or Say."
	_say_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_say_text.text_submitted.connect(func(_text: String) -> void: _say_tuner_line())
	top.add_child(_say_text)
	var buttons := HBoxContainer.new()
	rows.add_child(buttons)
	_button(buttons, "Say", "Say the line in the chosen voice.", _say_tuner_line)
	_repeat = CheckBox.new()
	_repeat.text = "Repeat"
	_repeat.tooltip_text = "Keep saying the line, so slider changes can be heard as they're made."
	_repeat.focus_mode = Control.FOCUS_NONE
	buttons.add_child(_repeat)
	_button(buttons, "Save WAV", "Save the line in this voice as a WAV file in the user folder.", _save_wav)
	_button(buttons, "Save profile", "Save this voice as a VoiceProfile (.tres) in the user folder, to set on a speaker.", _save_profile)
	_tuner_grid = GridContainer.new()
	_tuner_grid.columns = 3
	_tuner_grid.add_theme_constant_override(&"h_separation", 14)
	rows.add_child(_tuner_grid)
	_status = Label.new()
	_status.theme_type_variation = UISkin.SMALL
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_status)
	_voice_readout = Label.new()
	_voice_readout.theme_type_variation = UISkin.SMALL
	_voice_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_voice_readout)
	UIManager.open_screen(window, null, &"dialogue_sample_tuner")
	_fill_tuner()


# The dials, with what each does: [property, label, low, high, step, tooltip].
const DIALS := [
	["base_pitch_hz", "Pitch (Hz)", 60.0, 600.0, 1.0, "The voice's usual pitch. About 110 Hz is a low voice, 200 a high one, 220 to 300 a female or young voice."],
	["pitch_range", "Pitch range (st)", 0.0, 14.0, 0.5, "How far syllables' pitches spread around the usual pitch, in semitones. The same word always lands in the same place."],
	["declination", "Drift down (st)", 0.0, 8.0, 0.5, "How far pitch sinks over a sentence, in semitones, as real speech does. It resets at the next sentence."],
	["question_rise", "Question rise (st)", 0.0, 12.0, 0.5, "How far a question's last syllable rises, in semitones (the one before rises half as far)."],
	["pulse_width", "Pulse width", 0.05, 0.95, 0.01, "For the Pulse waveform: 0.5 is hollow, lower is thinner and more nasal."],
	["formant_shift", "Formant shift", 0.5, 2.0, 0.01, "Moves every vowel's resonances: below 1 sounds like a bigger creature, above 1 a smaller one. Separate from pitch."],
	["formant_strength", "Vowel strength", 0.0, 1.0, 0.01, "How strongly the tone is shaped into vowels: 0 is a plain beep, 1 full vowels."],
	["consonant_strength", "Consonant strength", 0.0, 1.0, 0.01, "How strongly consonants shape each syllable: 0 gives plain beeps, 1 full consonants (gaps, hisses, hums, rolls)."],
	["noise_mix", "Noise in hiss", 0.0, 1.0, 0.01, "Real noise added to hissing consonants (s, f, sh). 0 keeps the voice to its one tone."],
	["vibrato_rate", "Vibrato rate (Hz)", 0.0, 12.0, 0.1, "How fast the pitch wobbles, in wobbles a second."],
	["vibrato_depth", "Vibrato depth (st)", 0.0, 2.0, 0.01, "How far the pitch wobbles, in semitones either way."],
	["max_syllables_per_second", "Max syllables a second", 2.0, 30.0, 0.5, "At most this many syllables sound each second; with fast text, syllables are skipped evenly rather than crammed."],
	["syllable_length_max", "Longest syllable (s)", 0.04, 0.6, 0.01, "The longest a syllable sounds, however long the gap before the next."],
	["attack", "Attack (s)", 0.001, 0.05, 0.001, "How fast each syllable fades in. Very short is clicky, longer is softer."],
	["release", "Release (s)", 0.005, 0.15, 0.001, "How fast each syllable fades out."],
	["volume_db", "Volume (dB)", -24.0, 12.0, 0.5, "This voice's own volume, on top of the player's Voices volume."],
]


func _fill_tuner() -> void:
	for child in _tuner_grid.get_children():
		child.queue_free()
	var profile := _tuned_speaker.voice
	var waveform := OptionButton.new()
	waveform.tooltip_text = "The tone every syllable is made from: Sine is soft, Triangle fuller, Saw buzzy and bright, Pulse reedy."
	waveform.focus_mode = Control.FOCUS_NONE
	for shape in VoiceProfile.Waveform.keys():
		waveform.add_item(String(shape).capitalize())
	waveform.selected = profile.waveform
	waveform.item_selected.connect(func(index: int) -> void:
		profile.waveform = index
		_voice_changed())
	var cell := VBoxContainer.new()
	cell.custom_minimum_size = Vector2(180, 0)
	var label := Label.new()
	label.text = "Waveform"
	label.tooltip_text = waveform.tooltip_text
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	cell.add_child(label)
	cell.add_child(waveform)
	_tuner_grid.add_child(cell)
	for dial in DIALS:
		var property: String = dial[0]
		var holder := VBoxContainer.new()
		holder.custom_minimum_size = Vector2(180, 0)
		_tuner_grid.add_child(holder)
		_slider(holder, dial[1], dial[5], dial[2], dial[3], dial[4], profile.get(property), func(value: float) -> void:
			profile.set(property, value)
			_voice_changed())


# A slider moved: the line being said re-plans its voice from here on, so the change is heard at once.
func _voice_changed() -> void:
	if screen and screen.box.voice and screen.box.voice.profile == _tuned_speaker.voice:
		screen.box.voice.reschedule()


func _say_tuner_line() -> void:
	_last_line = DialogueLine.make(_say_text.text, _tuned_speaker)
	if screen:
		screen.close()
	_say([_last_line] as Array[DialogueLine])


# The tuner's line, voiced offline at the sample's reveal speed and the player's text speed.
func _render_tuner_line() -> PackedVector2Array:
	var parsed := DialogueMarkup.parse(_say_text.text)
	var speed := DialoguePlayerSettings.shared().text_speed * _tuned_speaker.reveal_speed_scale
	var schedule := RevealSchedule.build(parsed, settings, speed)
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


func _button(parent: Control, text: String, tooltip: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.tooltip_text = tooltip
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)


func _slider(parent: Control, label_text: String, tooltip: String, low: float, high: float, step: float, start: float,
		apply: Callable) -> void:
	var label := Label.new()
	label.tooltip_text = tooltip
	label.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(label)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = start
	slider.tooltip_text = tooltip
	slider.focus_mode = Control.FOCUS_NONE
	var show_value := func(value: float) -> void: label.text = "%s: %s" % [label_text, str(snappedf(value, step))]
	slider.value_changed.connect(func(value: float) -> void:
		apply.call(value)
		show_value.call(value))
	show_value.call(start)
	parent.add_child(slider)


# The voice's syllables and their pitches, for the line just started.
func _show_voice_events(line: DialogueLine) -> void:
	if screen == null or _voice_readout == null:
		return
	var voice := screen.box.voice
	if voice == null or voice.profile == null:
		_voice_readout.text = "Voice: none"
		return
	var words := PackedStringArray()
	for syllable in SyllableSplitter.split(screen.box.revealer.parsed):
		var joiner := "-" if syllable.index_in_word > 0 else (" " if not words.is_empty() else "")
		words.append(joiner + syllable.text + syllable.sentence_mark)
	var sounds := PackedStringArray()
	for event in voice.events:
		sounds.append("%s %d" % [event.syllable.text, roundi(event.pitch_hz)])
	_voice_readout.text = "%s's syllables: %s\nVoiced (Hz): %s" % [line.speaker.display_name, "".join(words), "  ".join(sounds)]


func _log(text: String) -> void:
	if _event_log:
		_event_log.text += "\n" + text
