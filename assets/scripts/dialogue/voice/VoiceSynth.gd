# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Makes the mumble voice's sound: renders [VoiceEvent]s into audio frames, one syllable at a time, from one tone.
##
## The source-filter model: a tone (the source: [member VoiceProfile.waveform] at the event's pitch, with vibrato) shaped into a vowel
## by two band-pass filters at its first two resonances, or formants (the filter). Consonants are gestures on that same tone
## ([VoiceGesture]): a gap in its loudness, frequency modulation deep enough to hiss, a low-pass, a tremolo, a slide of the formants.
## [br][br]
## With a recording ([member VoiceProfile.source]), the tone is the character's own: their held vowels, looped at the event's pitch
## and crossfaded to match its vowel, with the same consonant gestures (the hiss swings the read position back and forth, the
## sampled form of frequency modulation); or one of their beeps, played whole at the event's pitch.
## [br][br]
## The flow ([VoiceProfile] Flow dials): each note slides into its pitch from the last one's (portamento) and falls a little over its
## length; notes joined by legato run into each other with no fade between; a slow, irregular wander in pitch and loudness (jitter,
## shimmer) keeps it from sounding mechanical. All of it is worked out from frame numbers, so it stays deterministic.
## [br][br]
## It plays one note at a time: a note never starts before the last has ended, so sounds can't pile up. [method fade_out] ends what's
## sounding within [constant FADE_SECONDS] and drops what's waiting. Frames come from [method render], which moves [member frame] on;
## live, [DialogueVoice] feeds them to the audio server, and offline [method render_events] writes a whole line into one buffer (for
## tests and WAV files). The same notes always give the same frames.
class_name VoiceSynth
extends RefCounted

## How long a fade-out takes.
const FADE_SECONDS := 0.03
## Each vowel's first two formants (F1, F2) in Hz. y as a vowel is i.
const VOWEL_FORMANTS := {"a": Vector2(800.0, 1200.0), "e": Vector2(500.0, 1900.0), "i": Vector2(300.0, 2300.0),
	"o": Vector2(500.0, 900.0), "u": Vector2(300.0, 800.0), "y": Vector2(300.0, 2300.0)}
## Frames worked out together: the controls (pitch, loudness, filters) hold for a block, the tone and filters move every frame.
const BLOCK := 32
# A syllable's level at loudness 1 and 0 dB, leaving headroom for loud syllables.
const LEVEL := 0.3
# The raw source's scale before the formant mix: a synthesized triangle's loudness (RMS) is about 0.58, a recording's is brought to 0.25
# on import, so both come out about as loud.
const SYNTH_SOURCE_GAIN := 0.5
const RECORDED_SOURCE_GAIN := 1.15
# How much louder the formant filters' output is made, since a band-pass passes only part of the tone.
const FORMANT_GAIN := 2.4
# Formant bandwidths in Hz (a filter's Q is its frequency over its bandwidth).
const F1_BANDWIDTH := 90.0
const F2_BANDWIDTH := 120.0
# The hiss's modulator runs at this multiple of the pitch: not a whole number, so the hiss isn't a chord.
const HISS_RATIO := 2.71
# A low-pass this high or more is off.
const OPEN_LOWPASS_HZ := 9000.0
# Shares of a syllable its consonants may take, before and after the vowel.
const ONSET_SHARE := 0.45
const CODA_SHARE := 0.3
# How much shorter a consonant is after the vowel than before it.
const CODA_LENGTH := 0.6
# A note glides from the last one's pitch only if it starts within this long of that note's end; after a longer pause it starts fresh.
const GLIDE_REACH := 0.25
# The jitter and shimmer wanders: three sines each, at rates that never line up, so the wander never repeats audibly.
const JITTER_RATES := [3.1, 5.3, 8.7]
const SHIMMER_RATES := [4.3, 6.9, 11.1]
const WANDER_WEIGHTS := [0.5, 0.3, 0.2]

## One syllable to sound: its event, its frames, and its consonants laid out in time.
class Note:
	extends RefCounted
	## The event it sounds.
	var event: VoiceEvent
	## The first frame it sounds.
	var start_frame := 0
	## The frame it's silent from.
	var end_frame := 0
	## Frames its fade at the end takes: the profile's release, or shorter when it's faded out early.
	var release_frames := 1
	## Its consonants before the vowel, as [gesture, start seconds, end seconds].
	var onset: Array = []
	## Its consonants after the vowel, the same way.
	var coda: Array = []
	## When its vowel starts and ends, in seconds from its start.
	var vowel_start := 0.0
	var vowel_end := 0.0
	## Its vowel's formants at the start and end of the vowel (a vowel group glides).
	var formants_from := Vector2.ZERO
	var formants_to := Vector2.ZERO
	## A word with no vowel: a hum.
	var hum := false
	## For held tones: the recorded vowels its vowel glides from and to, and their pitches in Hz.
	var held_from := PackedFloat32Array()
	var held_to := PackedFloat32Array()
	var held_from_pitch := 0.0
	var held_to_pitch := 0.0
	## For beeps: the beep it plays, and its pitch in Hz (0: played as recorded).
	var beep := PackedFloat32Array()
	var beep_pitch := 0.0
	## The pitch it glides in from (the last note's, where it ended), or 0 for none.
	var glide_from_hz := 0.0
	## The last note joined into it (legato): it starts at full loudness, with no fade in.
	var joined_in := false

## The frames a second it renders at. Lo-fi suits a mumble voice and halves the work.
var mix_rate := 22050.0
## The voice it renders.
var profile: VoiceProfile
## Frames rendered so far: where the next [method render] starts.
var frame := 0

var _notes: Array[Note] = []
var _consonants: VoiceConsonants
var _source := VoiceProfile.Source.SYNTH
var _recording_rate := 22050.0
# Read positions, in samples, in the held vowels (keyed by loop length, since arrays can't be keys) and in the beep.
var _held_heads := {}
var _beep_head := 0.0
var _phase := 0.0
var _hiss_phase := 0.0
var _bp1 := PackedFloat64Array([0.0, 0.0])
var _bp2 := PackedFloat64Array([0.0, 0.0])
var _lowpassed := 0.0
var _noise := 22222
# The last note queued, for the next one's glide and join (it may have finished sounding already).
var _last_note: Note = null


func _init(voice_profile: VoiceProfile = null, rate := 22050.0) -> void:
	mix_rate = rate
	set_profile(voice_profile if voice_profile else VoiceProfile.new())


## Speaks in [param voice_profile] from now on. Notes already queued take it too.
func set_profile(voice_profile: VoiceProfile) -> void:
	profile = voice_profile
	_consonants = profile.consonants if profile.consonants else VoiceConsonants.defaults()
	_source = profile.source_in_use()
	if profile.recording:
		_recording_rate = profile.recording.sample_rate


## Renders [param events] (a whole line, timed from its start) into one buffer, with the tail of the last syllable.
static func render_events(events: Array[VoiceEvent], voice_profile: VoiceProfile, rate := 22050.0) -> PackedVector2Array:
	var synth := VoiceSynth.new(voice_profile, rate)
	for event in events:
		synth.add_note(event, roundi(event.start * rate), event.duration)
	return synth.render(synth.busy_until())


## [param frames] as a 16-bit WAV stream, ready to play or save with [method AudioStreamWAV.save_to_wav].
static func to_wav(frames: PackedVector2Array, rate := 22050.0) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(frames.size() * 2)
	for i in frames.size():
		data.encode_s16(i * 2, clampi(roundi(frames[i].x * 32767.0), -32768, 32767))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = roundi(rate)
	wav.stereo = false
	wav.data = data
	return wav


## Queues [param event] to sound from [param start_frame] for [param seconds]. It starts no earlier than the frame being rendered
## and the end of the note before it. Gives the frames it got, as (start, end).
func add_note(event: VoiceEvent, start_frame: int, seconds: float) -> Vector2i:
	var note := Note.new()
	note.event = event
	var last := _last_note
	# A join starts exactly where the last note ends: rounding can leave a frame between them, which would click.
	if last and last.event.joins_next and absi(start_frame - last.end_frame) <= 2:
		start_frame = last.end_frame
	note.start_frame = maxi(start_frame, maxi(frame, busy_until()))
	note.end_frame = note.start_frame + maxi(roundi(seconds * mix_rate), 1)
	note.release_frames = maxi(roundi(profile.release * mix_rate), 1)
	if last:
		note.joined_in = last.event.joins_next and note.start_frame == last.end_frame
		if profile.pitch_glide > 0.0 and note.start_frame - last.end_frame <= roundi(GLIDE_REACH * mix_rate):
			note.glide_from_hz = last.event.pitch_hz * pow(2.0, -profile.syllable_fall / 12.0)
	_lay_out(note, seconds)
	_notes.append(note)
	_last_note = note
	return Vector2i(note.start_frame, note.end_frame)


## Ends what's sounding within [constant FADE_SECONDS] of [param at_frame] (or of now, if that's later), and drops what's waiting.
func fade_out(at_frame := -1) -> void:
	var from := maxi(frame, at_frame)
	var fade_frames := maxi(roundi(FADE_SECONDS * mix_rate), 1)
	var kept: Array[Note] = []
	for note in _notes:
		if note.start_frame >= from:
			continue
		if note.end_frame > from + fade_frames:
			note.end_frame = from + fade_frames
			note.release_frames = mini(note.release_frames, fade_frames)
		kept.append(note)
	_notes = kept
	_last_note = _notes.back() if not _notes.is_empty() else null


## The frame after the last queued note ends, or [member frame] if nothing is queued.
func busy_until() -> int:
	return _notes.back().end_frame if not _notes.is_empty() else frame


## True while a note is sounding or waiting.
func is_busy() -> bool:
	return not _notes.is_empty()


## The next [param count] frames, moving [member frame] on.
func render(count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(count)
	var i := 0
	while i < count:
		var at := frame + i
		while not _notes.is_empty() and _notes[0].end_frame <= at:
			_notes.pop_front()
		if _notes.is_empty():
			_rest()
			break
		var note: Note = _notes[0]
		if note.start_frame > at:
			# Silence until the next note.
			i += mini(note.start_frame - at, count - i)
			_rest()
			continue
		var length := mini(mini(BLOCK, count - i), note.end_frame - at)
		_render_block(note, at, out, i, length)
		i += length
	frame += count
	return out


# Between notes the filters settle to silence, so the next note starts clean.
func _rest() -> void:
	_bp1[0] = 0.0
	_bp1[1] = 0.0
	_bp2[0] = 0.0
	_bp2[1] = 0.0
	_lowpassed = 0.0


# Lays a note's consonants out in time: the onset's before the vowel, the coda's after, each scaled down if they'd take more than
# their share. consonant_strength 0 leaves only the vowel.
func _lay_out(note: Note, seconds: float) -> void:
	var syllable := note.event.syllable
	var vowels := syllable.vowels if syllable else "a"
	note.hum = vowels.is_empty()
	var first := VOWEL_FORMANTS.get(vowels.left(1), VOWEL_FORMANTS["u"]) as Vector2
	var last := VOWEL_FORMANTS.get(vowels.right(1), first) as Vector2
	note.formants_from = first * profile.formant_shift
	note.formants_to = last * profile.formant_shift
	if _source == VoiceProfile.Source.HELD_TONES:
		var recording := profile.recording
		var from_key := recording.vowel_key_for("u" if note.hum else vowels.left(1))
		var to_key := recording.vowel_key_for("u" if note.hum else vowels.right(1))
		note.held_from = recording.vowel_loops[from_key]
		note.held_to = recording.vowel_loops[to_key]
		note.held_from_pitch = recording.vowel_pitches[from_key]
		note.held_to_pitch = recording.vowel_pitches[to_key]
	elif _source == VoiceProfile.Source.BEEPS:
		var variant := clampi(note.event.variant, 0, profile.recording.beeps.size() - 1)
		note.beep = profile.recording.beeps[variant]
		note.beep_pitch = profile.recording.beep_pitches[variant]
	var onset: Array[VoiceGesture] = []
	var coda: Array[VoiceGesture] = []
	# A beep is its own shape: no consonants are laid on it.
	if syllable and profile.consonant_strength > 0.0 and not note.hum and _source != VoiceProfile.Source.BEEPS:
		for consonant in syllable.onset:
			var gesture := _consonants.gesture_for(consonant)
			if gesture:
				onset.append(gesture)
		for consonant in syllable.coda:
			var gesture := _consonants.gesture_for(consonant)
			if gesture:
				coda.append(gesture)
	var t := 0.0
	var onset_length := 0.0
	for gesture in onset:
		onset_length += gesture.length
	var onset_scale := minf(1.0, seconds * ONSET_SHARE / onset_length) if onset_length > 0.0 else 1.0
	for gesture in onset:
		var length := gesture.length * onset_scale
		note.onset.append([gesture, t, t + length])
		t += length
	note.vowel_start = t
	var coda_length := 0.0
	for gesture in coda:
		coda_length += gesture.length * CODA_LENGTH
	var coda_scale := minf(1.0, seconds * CODA_SHARE / coda_length) if coda_length > 0.0 else 1.0
	var end := seconds
	for c in range(coda.size() - 1, -1, -1):
		var length := coda[c].length * CODA_LENGTH * coda_scale
		note.coda.push_front([coda[c], end - length, end])
		end -= length
	note.vowel_end = maxf(end, note.vowel_start)


# The controls for a block starting `t` seconds into the note: [loudness, pitch Hz, F1, F2, hiss, hiss centre Hz, voicing,
# low-pass Hz, how far through the vowel]. Loudness includes the envelope and the event's loudness.
func _controls(note: Note, t: float, at_frame: int) -> PackedFloat32Array:
	var event := note.event
	var vowel_progress := clampf((t - note.vowel_start) / maxf(note.vowel_end - note.vowel_start, 0.001), 0.0, 1.0)
	var formants := note.formants_from.lerp(note.formants_to, vowel_progress)
	var loudness := 1.0
	var semitones := 0.0
	var hiss := 0.0
	var hiss_hz := 0.0
	var voicing := 1.0
	var lowpass := OPEN_LOWPASS_HZ
	if note.hum:
		lowpass = 450.0
		loudness = 0.7
	var strength := profile.consonant_strength
	for side in 2:
		var before_vowel := side == 0
		for placed in (note.onset if before_vowel else note.coda):
			var start: float = placed[1]
			var finish: float = placed[2]
			if t < start or t >= finish:
				continue
			var gesture: VoiceGesture = placed[0]
			var progress := (t - start) / maxf(finish - start, 0.0001)
			# How much the gesture shows: full at its far end, easing into (or out of) the vowel.
			var weight := (1.0 - progress * progress) if before_vowel else progress * progress
			weight *= strength
			var silence := gesture.silence * (finish - start) / maxf(gesture.length, 0.0001)
			var silent := (t - start < silence) if before_vowel else (finish - t < silence)
			loudness *= lerpf(1.0, 0.0 if silent else gesture.loudness, strength if silent else weight)
			semitones += gesture.pitch_drop * weight
			hiss = gesture.hiss * weight
			hiss_hz = gesture.hiss_hz
			voicing = lerpf(1.0, gesture.voicing, weight)
			if gesture.lowpass_hz > 0.0:
				lowpass = lerpf(lowpass, gesture.lowpass_hz, weight)
			if gesture.tremolo_depth > 0.0:
				loudness *= 1.0 - gesture.tremolo_depth * weight * (0.5 + 0.5 * sin(TAU * gesture.tremolo_hz * t))
			if gesture.slide_from != Vector2.ZERO:
				formants = formants.lerp(gesture.slide_from * profile.formant_shift, weight)
			if hiss > 0.0 and hiss_hz > 0.0:
				formants = formants.lerp(Vector2(hiss_hz, hiss_hz * 1.3), weight)
	# The envelope: a fade in, and a fade out at the note's end; none where legato joins two notes.
	var frames_in := at_frame - note.start_frame
	if not note.joined_in:
		loudness *= minf(1.0, frames_in / maxf(profile.attack * mix_rate, 1.0))
	if not event.joins_next:
		loudness *= clampf(float(note.end_frame - at_frame) / float(note.release_frames), 0.0, 1.0)
	var seconds_now := at_frame / mix_rate
	semitones += profile.vibrato_depth * sin(TAU * profile.vibrato_rate * seconds_now)
	# The flow: the fall over the note, the glide in from the last note's pitch (easing out), the jitter and shimmer.
	var note_seconds := maxf((note.end_frame - note.start_frame) / mix_rate, 0.001)
	semitones -= profile.syllable_fall * clampf(t / note_seconds, 0.0, 1.0)
	if note.glide_from_hz > 0.0 and t < profile.pitch_glide:
		var remaining := 1.0 - t / profile.pitch_glide
		semitones += 12.0 * log(note.glide_from_hz / event.pitch_hz) / log(2.0) * remaining * remaining
	semitones += profile.jitter * wander(seconds_now, profile.voice_seed, JITTER_RATES)
	loudness *= 1.0 + profile.shimmer * wander(seconds_now, profile.voice_seed + 1, SHIMMER_RATES)
	loudness *= event.loudness * LEVEL * db_to_linear(profile.volume_db)
	return PackedFloat32Array([loudness, event.pitch_hz * pow(2.0, semitones / 12.0), formants.x, formants.y, hiss, hiss_hz,
		voicing, lowpass, vowel_progress])


func _render_block(note: Note, at_frame: int, out: PackedVector2Array, offset: int, length: int) -> void:
	var t := (at_frame - note.start_frame) / mix_rate
	var controls := _controls(note, t, at_frame)
	var loudness := controls[0]
	var step := controls[1] / mix_rate
	var hiss := controls[4]
	var voicing := controls[6]
	var hiss_step := step * HISS_RATIO
	var hiss_cycles := hiss / TAU
	var noise_amount := profile.noise_mix * minf(hiss / 8.0, 1.0)
	var strength := profile.formant_strength
	var bright := 0.3 + 0.9 * note.event.brightness
	var waveform := profile.waveform
	var width := profile.pulse_width
	var mode := _source
	var raw_gain := SYNTH_SOURCE_GAIN
	# Held tones: two loops read at the pitch, mixed by how far through the vowel the block is.
	var loop_a := note.held_from
	var loop_b := note.held_to
	var mix_b := controls[8]
	var head_a := 0.0
	var head_b := 0.0
	var step_a := 0.0
	var step_b := 0.0
	var period_a := 0.0
	var period_b := 0.0
	if mode == VoiceProfile.Source.HELD_TONES:
		raw_gain = RECORDED_SOURCE_GAIN
		head_a = _held_heads.get(loop_a.size(), 0.0)
		head_b = _held_heads.get(loop_b.size(), 0.0)
		step_a = controls[1] / note.held_from_pitch * _recording_rate / mix_rate
		step_b = controls[1] / note.held_to_pitch * _recording_rate / mix_rate
		period_a = _recording_rate / note.held_from_pitch
		period_b = _recording_rate / note.held_to_pitch
	var beep := note.beep
	var beep_step := 0.0
	# A beep starts from its beginning at its note's first frame.
	var beep_head := _beep_head if at_frame > note.start_frame else 0.0
	if mode == VoiceProfile.Source.BEEPS:
		raw_gain = RECORDED_SOURCE_GAIN
		beep_step = (controls[1] / note.beep_pitch if note.beep_pitch > 0.0 else 1.0) * _recording_rate / mix_rate
	var bp1 := _band_pass(controls[2], F1_BANDWIDTH)
	var bp2 := _band_pass(controls[3], F2_BANDWIDTH)
	var lowpass_on := controls[7] < OPEN_LOWPASS_HZ
	var lowpass_a := 1.0 - exp(-TAU * controls[7] / mix_rate)
	var phase := _phase
	var hiss_phase := _hiss_phase
	var s1a := _bp1[0]
	var s2a := _bp1[1]
	var s1b := _bp2[0]
	var s2b := _bp2[1]
	var lowpassed := _lowpassed
	for k in length:
		phase += step
		if phase >= 1.0:
			phase -= floorf(phase)
		var source := 0.0
		if mode == VoiceProfile.Source.SYNTH:
			source = _wave(phase, waveform, width)
		elif mode == VoiceProfile.Source.HELD_TONES:
			head_a = fposmod(head_a + step_a, loop_a.size())
			head_b = fposmod(head_b + step_b, loop_b.size())
			source = lerpf(_read_loop(loop_a, head_a), _read_loop(loop_b, head_b), mix_b)
		else:
			source = _read_beep(beep, beep_head)
			beep_head += beep_step
		if hiss > 0.0:
			hiss_phase += hiss_step
			if hiss_phase >= 1.0:
				hiss_phase -= floorf(hiss_phase)
			var swing := hiss_cycles * sin(TAU * hiss_phase)
			var hissed := 0.0
			if mode == VoiceProfile.Source.SYNTH:
				var modulated := phase + swing
				hissed = _wave(modulated - floorf(modulated), waveform, width)
			else:
				# A recording's frequency modulation: its read position swung back and forth by the same share of a period.
				hissed = lerpf(_read_loop(loop_a, fposmod(head_a + swing * period_a, loop_a.size())),
					_read_loop(loop_b, fposmod(head_b + swing * period_b, loop_b.size())), mix_b)
			source = voicing * source + (1.0 - voicing) * hissed
			if noise_amount > 0.0:
				_noise = (_noise * 1103515245 + 12345) & 0x7fffffff
				source += noise_amount * (_noise / 1073741824.0 - 1.0)
		# Two band-passes (transposed direct form II; b1 is 0, b2 is -b0).
		var y1 := bp1[0] * source + s1a
		s1a = -bp1[1] * y1 + s2a
		s2a = -bp1[0] * source - bp1[2] * y1
		var y2 := bp2[0] * source + s1b
		s1b = -bp2[1] * y2 + s2b
		s2b = -bp2[0] * source - bp2[2] * y2
		var value := lerpf(source * raw_gain, (y1 + y2 * bright) * FORMANT_GAIN * raw_gain * 2.0, strength)
		if lowpass_on:
			lowpassed += lowpass_a * (value - lowpassed)
			value = lowpassed
		value = clampf(value * loudness, -1.0, 1.0)
		out[offset + k] = Vector2(value, value)
	_phase = phase
	_hiss_phase = hiss_phase
	if mode == VoiceProfile.Source.HELD_TONES:
		_held_heads[loop_a.size()] = head_a
		_held_heads[loop_b.size()] = head_b
	_beep_head = beep_head
	_bp1[0] = s1a
	_bp1[1] = s2a
	_bp2[0] = s1b
	_bp2[1] = s2b
	_lowpassed = lowpassed


# A band-pass with 0 dB at its peak, as [b0, a1, a2] (normalised; b1 is 0 and b2 is -b0).
func _band_pass(centre_hz: float, bandwidth_hz: float) -> PackedFloat64Array:
	var centre := clampf(centre_hz, 50.0, mix_rate * 0.45)
	var w0 := TAU * centre / mix_rate
	var alpha := sin(w0) * bandwidth_hz / (2.0 * centre)
	var a0 := 1.0 + alpha
	return PackedFloat64Array([alpha / a0, -2.0 * cos(w0) / a0, (1.0 - alpha) / a0])


## A slow, irregular wander between about -1 and 1 at [param seconds]: three sines at [param rates], their phases set by
## [param seed]. The jitter and shimmer.
static func wander(seconds: float, seed: int, rates: Array) -> float:
	var total := 0.0
	for i in rates.size():
		total += WANDER_WEIGHTS[i] * sin(TAU * float(rates[i]) * seconds + float(seed) * (1.618 + i * 0.7))
	return total


static func _wave(phase: float, waveform: int, width: float) -> float:
	match waveform:
		VoiceProfile.Waveform.SINE:
			return sin(TAU * phase)
		VoiceProfile.Waveform.TRIANGLE:
			return 4.0 * absf(phase - 0.5) - 1.0
		VoiceProfile.Waveform.SAW:
			return 2.0 * phase - 1.0
		_:
			# Minus its average, so a narrow pulse doesn't push the signal off centre.
			return (1.0 if phase < width else -1.0) - (2.0 * width - 1.0)


# A loop's sample at a fractional position, between its two nearest samples, wrapping at the end.
static func _read_loop(loop: PackedFloat32Array, head: float) -> float:
	var low := floori(head)
	var size := loop.size()
	return lerpf(loop[low % size], loop[(low + 1) % size], head - low)


# A beep's sample at a fractional position; silence past its end.
static func _read_beep(beep: PackedFloat32Array, head: float) -> float:
	var low := floori(head)
	if low + 1 >= beep.size():
		return 0.0
	return lerpf(beep[low], beep[low + 1], head - low)
