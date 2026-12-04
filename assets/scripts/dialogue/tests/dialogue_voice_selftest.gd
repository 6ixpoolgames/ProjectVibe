# Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for dialogue step 3 (docs/dialogue/DIALOGUE_PROPOSAL.md 4): the
# syllable splitter against a word list, digits, other scripts, skipped text and sentence ends; and the voice scheduler's timing and
# prosody rules (the same word sounds the same, drift, questions, exclamations, capitals, moods, the rate cap).
# Exits 0 on success, 1 on failure. Run from the project folder:
#   godot --headless --path . "res://assets/scripts/dialogue/tests/dialogue_voice_selftest.tscn"
extends SelfTest


func _ready() -> void:
	print("--- Dialogue voice self-test ---")
	_test_word_splits()
	_test_sounds_and_indices()
	_test_digits_scripts_and_skips()
	_test_sentences()
	_test_timing()
	_test_flow()
	_test_prosody()
	_finish()
	get_tree().quit(0 if _failures == 0 else 1)


func _split(text: String) -> Array[VoiceSyllable]:
	return SyllableSplitter.split(DialogueMarkup.parse(text))


# The syllables of a text, as shown: "hel-lo there".
func _shown(text: String) -> String:
	var out := ""
	for syllable in _split(text):
		if not out.is_empty():
			out += "-" if syllable.index_in_word > 0 else " "
		out += syllable.text
	return out


func _test_word_splits() -> void:
	var expected := {
		"hello": "hel-lo", "banana": "ba-na-na", "welcome": "wel-come", "make": "make", "the": "the", "be": "be",
		"table": "ta-ble", "chocolate": "cho-co-late", "dialogue": "dia-lo-gue", "happy": "hap-py", "rhythm": "rhythm",
		"yes": "yes", "eye": "eye", "street": "street", "quick": "quick", "shh": "shh", "don't": "don't", "Café": "Ca-fé",
		"sister": "sis-ter",
	}
	for word in expected:
		_check_equal(_shown(word), expected[word], "%s splits as %s" % [word, expected[word]])


func _test_sounds_and_indices() -> void:
	var syllables := _split("Hello, there")
	_check_equal(syllables.size(), 3, "three syllables")
	_check(syllables[0].start_index == 0 and syllables[0].end_index == 3, "hel is characters 0 to 3")
	_check(syllables[1].start_index == 3 and syllables[1].end_index == 5, "lo is 3 to 5")
	_check_equal(syllables[2].start_index, 7, "there starts after the comma and space")
	_check(syllables[0].index_in_word == 0 and syllables[1].index_in_word == 1 and syllables[1].word_syllable_count == 2, "places in the word")
	_check_equal(syllables[2].onset, PackedStringArray(["th"]), "th is one consonant")
	_check_equal(syllables[2].vowels, "e", "there's vowel")
	_check_equal(syllables[2].coda, PackedStringArray(["r"]), "its silent e is spelled, not sounded")
	var street := _split("street")[0]
	_check_equal(street.onset, PackedStringArray(["s", "t", "r"]), "street's onset")
	_check_equal(street.vowels, "ee", "a vowel group is one vowel")
	_check_equal(_split("shh")[0].vowels, "", "a word with no vowel is a hum")
	_check_equal(_split("Hello")[0].word_hash, _split("hello")[1 - 1].word_hash, "the word hash ignores case")
	_check(_split("NO way")[0].word_in_caps and not _split("NO way")[1].word_in_caps, "a word in capitals is marked")
	_check(not _split("I")[0].word_in_caps, "a single capital letter isn't shouting")


func _test_digits_scripts_and_skips() -> void:
	var digits := _split("42")
	_check_equal(digits.size(), 2, "each digit is a syllable")
	_check(digits[0].onset == PackedStringArray(["f"]) and digits[0].vowels == "o", "4 sounds like fo")
	_check_equal(_shown("3.5"), "3 5", "a decimal point is between two digits")
	_check_equal(_split("日本語").size(), 3, "other scripts: one syllable a character")
	_check_equal(_split("日本語")[0].vowels, _split("日")[0].vowels, "and the same character gets the same vowel")
	_check_equal(_shown("Oh [voice=off]*crash*[/voice] no"), "Oh no", "text inside [voice=off] is skipped")
	_check_equal(_split("I [mood=sad]know[/mood]")[1].mood, &"sad", "a syllable takes the mood at its first character")


func _test_sentences() -> void:
	var syllables := _split("Hi there. Is it? Yes! Well... ok")
	var marks := PackedStringArray()
	for syllable in syllables:
		marks.append("%d%s" % [syllable.sentence_index, syllable.sentence_mark])
	_check_equal(" ".join(marks), "0 0. 1 1? 2! 3. 4.", "sentence ends and their marks, the line's end too")
	_check_equal(_split("Pi is 3.14 ok")[2].sentence_mark, "", "a decimal point doesn't end a sentence")
	_check_equal(_split("\"Go!\" she said")[0].sentence_mark, "!", "a mark before a closing quote still ends it")


func _settings() -> DialogueRevealSettings:
	var settings := DialogueRevealSettings.new()
	settings.characters_per_second = 10.0
	settings.comma_pause = 0.0
	settings.sentence_pause = 0.0
	return settings


func _events(text: String, profile: VoiceProfile, settings := _settings()) -> Array[VoiceEvent]:
	var parsed := DialogueMarkup.parse(text)
	return VoiceScheduler.schedule_events(SyllableSplitter.split(parsed), RevealSchedule.build(parsed, settings), profile)


func _test_timing() -> void:
	var profile := VoiceProfile.new()
	profile.syllable_length_max = 0.18
	# The plain timing, without the flow's stretches (_test_flow has those).
	profile.legato = 0.0
	profile.stress_length = 1.0
	var events := _events("banana go", profile)
	_check_equal(events.size(), 4, "one event a syllable")
	_check_near(events[0].start, 0.0, 0.0001, "ba starts when b appears")
	_check_near(events[1].start, 0.2, 0.0001, "na starts when its n appears, 0.2 s later at 10 a second")
	_check_near(events[0].duration, 0.18, 0.0001, "a syllable with time to spare lasts the profile's longest")
	_check_near(events[3].duration, 0.18, 0.0001, "so does the last")
	profile.syllable_length_max = 1.0
	events = _events("banana", profile)
	_check_near(events[0].duration, 0.2, 0.0001, "otherwise it lasts until the next syllable starts")
	var fast := _settings()
	# 30 a second: syllables 1/15 s apart, under the cap's 1/12 s, but with enough time each to be voiced.
	fast.characters_per_second = 30.0
	profile.max_syllables_per_second = 12.0
	events = _events("banana banana banana banana", profile, fast)
	_check(events.size() < 12 and events.size() > 4, "fast text: the rate cap skips syllables (%d of 12 kept)" % events.size())
	for e in range(1, events.size()):
		if events[e].start - events[e - 1].start < 1.0 / 12.0 - 0.0001:
			_check(false, "no two kept syllables closer than 1/12 s")
	var instant := _settings()
	instant.characters_per_second = 0.0
	events = _events("banana go now", profile, instant)
	_check_equal(events.size(), 1, "instant text: only the last syllable has time to sound")


# The flow dials: legato joins a word's syllables, stressed and phrase-final syllables last longer, the stressed one is higher.
func _test_flow() -> void:
	var profile := VoiceProfile.new()
	profile.syllable_length_max = 0.18
	var events := _events("banana go", profile)
	_check(events[0].joins_next and events[1].joins_next, "legato 1 joins a word's syllables (ba-na-na)")
	_check_near(events[0].duration, 0.2, 0.0001, "a joined syllable lasts until the next starts")
	_check(not events[2].joins_next, "but not across words (na, go)")
	_check_near(events[3].duration, 0.18 * profile.stress_length, 0.0001, "the phrase-final syllable lasts longer")
	var half := VoiceProfile.new()
	half.syllable_length_max = 0.1
	half.legato = 0.5
	var halfway := _events("banana", half)
	_check(not halfway[0].joins_next, "legato under 1 stretches without joining")
	_check_near(halfway[1].duration, 0.15, 0.0001, "halfway across the gap at 0.5 (0.1 s to 0.2 s)")
	var flat := VoiceProfile.new()
	flat.stress_lift = 0.0
	_check_near(_events("banana", profile)[0].pitch_hz / _events("banana", flat)[0].pitch_hz, pow(2.0, profile.stress_lift / 12.0), 0.0001,
		"a word's first syllable is lifted by stress_lift")
	_check_near(_events("banana", profile)[1].pitch_hz, _events("banana", flat)[1].pitch_hz, 0.0001, "its other syllables aren't")


func _test_prosody() -> void:
	var profile := VoiceProfile.new()
	profile.declination = 0.0
	var first := _events("hello hello", profile)
	_check_near(first[0].pitch_hz, first[2].pitch_hz, 0.001, "the same word sounds the same twice in a line")
	_check_near(first[0].pitch_hz, _events("well hello", profile)[1].pitch_hz, 0.001, "and in another line")
	var other_seed := VoiceProfile.new()
	other_seed.declination = 0.0
	other_seed.voice_seed = 7
	_check(absf(_events("hello", other_seed)[0].pitch_hz - first[0].pitch_hz) > 0.01, "another seed says it differently")
	var flat := VoiceProfile.new()
	flat.pitch_range = 0.0
	flat.question_rise = 0.0
	flat.declination = 3.0
	var drift := _events("ba ba ba ba", flat)
	_check_near(drift[0].pitch_hz, flat.base_pitch_hz, 0.001, "with no range, a sentence starts at the base pitch")
	_check_near(drift[3].pitch_hz, flat.base_pitch_hz * pow(2.0, -3.0 / 12.0), 0.001, "and drifts down 3 semitones by its end")
	_check(drift[1].pitch_hz < drift[0].pitch_hz and drift[2].pitch_hz < drift[1].pitch_hz, "steadily")
	var two := _events("ba ba. ba ba", flat)
	_check_near(two[2].pitch_hz, flat.base_pitch_hz, 0.001, "the next sentence starts again")
	flat.declination = 0.0
	flat.question_rise = 4.0
	var question := _events("ba ba ba ba?", flat)
	_check_near(question[3].pitch_hz, flat.base_pitch_hz * pow(2.0, 4.0 / 12.0), 0.001, "a question's last syllable rises")
	_check_near(question[2].pitch_hz, flat.base_pitch_hz * pow(2.0, 2.0 / 12.0), 0.001, "the one before, half as far")
	_check_near(question[1].pitch_hz, flat.base_pitch_hz, 0.001, "the rest don't")
	var shout := _events("ba ba! ba NO", flat)
	_check(shout[0].loudness > 1.0 and shout[0].brightness > 0.5, "an exclaimed sentence is louder and brighter")
	_check_near(shout[2].loudness, 1.0, 0.0001, "the next sentence isn't")
	_check(shout[3].loudness > 1.0 and shout[3].pitch_hz > flat.base_pitch_hz, "a word in capitals is louder and higher")
	flat.moods[&"angry"] = VoiceMood.make(3.0, 1.0, 1.5, 0.3)
	var angry := _events("ba [mood=angry]ba[/mood]", flat)
	_check_near(angry[1].pitch_hz, flat.base_pitch_hz * pow(2.0, 3.0 / 12.0), 0.001, "a mood's pitch")
	_check(angry[1].loudness > 1.4 and angry[1].brightness > 0.75, "and loudness and brightness")
	_check_near(angry[0].loudness, 1.0, 0.0001, "a syllable outside the mood is unchanged")
	_check_near(_events("ba [mood=unknown]ba[/mood]", flat)[1].pitch_hz, flat.base_pitch_hz, 0.001, "a mood the profile lacks changes nothing")
	var speaker := DialogueSpeaker.make("Narrator")
	_check(speaker.voice_profile() != null, "a speaker with no profile set uses the default voice")
	speaker.has_voice = false
	_check(speaker.voice_profile() == null, "one with the voice off has none")
