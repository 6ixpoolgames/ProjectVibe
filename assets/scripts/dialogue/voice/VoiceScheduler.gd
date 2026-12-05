# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Turns a line's syllables into [VoiceEvent]s: when each sounds and for how long (from the [RevealSchedule], so the voice follows the
## text), and its pitch, loudness and brightness (the speech melody, or prosody, from the [VoiceProfile]).
##
## The rules, each a dial on the profile:[br]
## - Each syllable's pitch is somewhere in [member VoiceProfile.pitch_range], picked from its word's hash: the same word always
## sounds the same, on every machine.[br]
## - Pitch drifts down over a sentence ([member VoiceProfile.declination]) and resets at the next.[br]
## - A question's last syllable rises ([member VoiceProfile.question_rise]), the one before half as far.[br]
## - A sentence ending in ! is louder, brighter and livelier; a word in CAPITALS louder and higher.[br]
## - Moods change pitch, range, loudness and brightness ([VoiceMood]).[br]
## - At most [member VoiceProfile.max_syllables_per_second], skipping evenly; syllables with too little time aren't voiced.[br]
## - For a voice made of beeps, each syllable's beep is picked from its word, and it lasts the beep's own length at its pitch (cut
## short only by the next syllable), not [member VoiceProfile.syllable_length_max].[br]
## - A word's stressed syllable (its first, in a word of two or more) is higher ([member VoiceProfile.stress_lift]); stressed and
## phrase-final syllables (before a pause, or the line's end) may last longer ([member VoiceProfile.stress_length]).[br]
## - Within a word, syllables stretch toward the next ([member VoiceProfile.legato]); at 1 they join into one sound.
class_name VoiceScheduler
extends RefCounted

# Salts telling apart the rolls made for one syllable.
const SALT_PITCH := 1
const SALT_BEEP := 2
# A gap to the next syllable this many times the longest syllable is a pause: the syllable before it is phrase-final.
const PAUSE_SHARE := 2.0


## The events for [param syllables], timed by [param schedule], voiced as [param profile].
static func schedule_events(syllables: Array[VoiceSyllable], schedule: RevealSchedule, profile: VoiceProfile) -> Array[VoiceEvent]:
	var events: Array[VoiceEvent] = []
	# How many syllables each sentence has, for the drift over it, and each sentence's end mark.
	var sentence_sizes := {}
	var sentence_marks := {}
	for syllable in syllables:
		sentence_sizes[syllable.sentence_index] = int(sentence_sizes.get(syllable.sentence_index, 0)) + 1
		if not syllable.sentence_mark.is_empty():
			sentence_marks[syllable.sentence_index] = syllable.sentence_mark
	var place_in_sentence := 0
	var last_sentence := -1
	var min_gap := 1.0 / profile.max_syllables_per_second
	var last_kept_start := -INF
	var beeps := profile.source_in_use() == VoiceProfile.Source.BEEPS
	for s in syllables.size():
		var syllable := syllables[s]
		if syllable.sentence_index != last_sentence:
			last_sentence = syllable.sentence_index
			place_in_sentence = 0
		else:
			place_in_sentence += 1
		var start := schedule.time_of(syllable.start_index)
		var next_start := schedule.time_of(syllables[s + 1].start_index) if s + 1 < syllables.size() else INF
		var stressed := syllable.word_syllable_count > 1 and syllable.index_in_word == 0
		# Phrase-final: the next syllable is a pause away (a comma, a sentence's end) or there's none.
		var phrase_final := next_start - start > PAUSE_SHARE * profile.syllable_length_max
		var longest := profile.syllable_length_max * (profile.stress_length if stressed or phrase_final else 1.0)
		var duration := minf(next_start - start, INF if beeps else longest)
		if duration < profile.syllable_length_min or start - last_kept_start < min_gap - 0.000001:
			continue
		last_kept_start = start

		var mark: String = sentence_marks.get(syllable.sentence_index, "")
		var exclaimed := mark == "!"
		var mood: VoiceMood = profile.moods.get(syllable.mood)
		var spread := profile.pitch_range * (1.5 if exclaimed else 1.0) * (mood.range_scale if mood else 1.0)
		var semitones := DeterministicRandom.unit_seeded(profile.voice_seed, syllable.word_hash, syllable.index_in_word, SALT_PITCH) \
			* spread - spread * 0.5
		var size: int = sentence_sizes[syllable.sentence_index]
		var progress := float(place_in_sentence) / float(size - 1) if size > 1 else 0.0
		semitones -= profile.declination * progress
		if mark == "?":
			var from_end := size - 1 - place_in_sentence
			if from_end == 0:
				semitones += profile.question_rise
			elif from_end == 1:
				semitones += profile.question_rise * 0.5
		var loudness := 1.0
		var brightness := 0.5
		if exclaimed:
			loudness *= profile.exclaim_loudness
			brightness += 0.25
		if syllable.word_in_caps:
			loudness *= profile.caps_loudness
			semitones += profile.caps_pitch
		if stressed:
			semitones += profile.stress_lift
		if mood:
			semitones += mood.pitch_semitones
			loudness *= mood.loudness_scale
			brightness += mood.brightness_offset

		var event := VoiceEvent.new()
		event.syllable = syllable
		event.start = start
		event.duration = duration
		event.pitch_hz = profile.base_pitch_hz * pow(2.0, semitones / 12.0)
		event.loudness = loudness
		event.brightness = clampf(brightness, 0.0, 1.0)
		if beeps:
			var recording := profile.recording
			event.variant = mini(floori(DeterministicRandom.unit_seeded(profile.voice_seed, syllable.word_hash, syllable.index_in_word,
				SALT_BEEP) * recording.beeps.size()), recording.beeps.size() - 1)
			var beep_pitch := recording.beep_pitches[event.variant]
			var speed_up := event.pitch_hz / beep_pitch if beep_pitch > 0.0 else 1.0
			event.duration = minf(duration, recording.beeps[event.variant].size() / recording.sample_rate / speed_up)
		events.append(event)
	if not beeps and profile.legato > 0.0:
		_join_words(events, profile.legato)
	return events


# Legato: each event stretches across the gap to the next event of its word (after any skipped syllables), by legato's share; at 1
# it reaches it and the two join.
static func _join_words(events: Array[VoiceEvent], legato: float) -> void:
	for e in events.size() - 1:
		var event := events[e]
		var next := events[e + 1]
		if next.syllable.word_hash != event.syllable.word_hash or next.syllable.index_in_word <= event.syllable.index_in_word \
				or next.syllable.sentence_index != event.syllable.sentence_index:
			continue
		var gap := next.start - event.start
		event.duration = lerpf(minf(event.duration, gap), gap, legato)
		event.joins_next = legato >= 0.999
