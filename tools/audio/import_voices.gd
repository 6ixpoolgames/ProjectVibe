# Written by Claude (claude-opus-5-5), 2026-11-30: imports every character's voice recordings in assets/audio/voices/ (dialogue
# proposal step 5). For each character with files named <name>_aah.wav, <name>_eeh.wav, <name>_ooh.wav and <name>_beep1.wav to
# _beep3.wav (any may be missing), it writes <name>_voice.res beside them: a VoiceRecording to set on that character's VoiceProfile.
# Run it again after re-recording. From the project folder, under the run lock:
#   bash tools/godot_run.sh --headless --path . --script res://tools/audio/import_voices.gd
# Another folder: add -- <res:// folder> at the end.
extends SceneTree

const DEFAULT_FOLDER := "res://assets/audio/voices"
const SUFFIXES := ["_aah.wav", "_eeh.wav", "_ooh.wav", "_beep1.wav", "_beep2.wav", "_beep3.wav"]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var folder: String = args[0] if not args.is_empty() else DEFAULT_FOLDER
	var names := {}
	for file in DirAccess.get_files_at(folder):
		for suffix in SUFFIXES:
			if file.to_lower().ends_with(suffix):
				names[file.left(file.length() - suffix.length())] = true
	if names.is_empty():
		print("import_voices: no recordings in %s (expected <name>_aah.wav, <name>_beep1.wav and so on)" % folder)
		quit(1)
		return
	var failed := 0
	for character in names:
		var recording := VoiceRecordingImporter.import_character(folder, character)
		if recording == null:
			print("import_voices: %s: nothing usable" % character)
			failed += 1
			continue
		var path := folder.path_join("%s_voice.res" % character)
		var error := ResourceSaver.save(recording, path)
		var vowels := PackedStringArray()
		for key in recording.vowel_loops:
			vowels.append("%s %.0f Hz (%.2f s loop)" % [key, recording.vowel_pitches[key],
				recording.vowel_loops[key].size() / recording.sample_rate])
		var beeps := PackedStringArray()
		for i in recording.beeps.size():
			beeps.append("%.0f Hz %.2f s" % [recording.beep_pitches[i], recording.beeps[i].size() / recording.sample_rate])
		print("import_voices: %s -> %s%s | vowels: %s | beeps: %s" % [character, path, "" if error == OK else " (SAVE FAILED)",
			", ".join(vowels) if not vowels.is_empty() else "none", ", ".join(beeps) if not beeps.is_empty() else "none"])
		if error != OK:
			failed += 1
	quit(0 if failed == 0 else 1)
