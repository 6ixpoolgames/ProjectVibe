# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## Turns a character's WAV files into a [VoiceRecording]: reads them, mixes them to mono at the voice's rate, trims the silence,
## levels them, measures their pitch, and makes each held vowel a seamless loop.
##
## The files, in one folder, named after the character: [code]<name>_aah.wav[/code], [code]<name>_eeh.wav[/code],
## [code]<name>_ooh.wav[/code] and [code]<name>_beep1.wav[/code] to [code]_beep3.wav[/code]; any may be missing. WAV files must be
## PCM (16, 24 or 32 bits) or 32-bit float, mono or stereo. Run [code]tools/audio/import_voices.gd[/code] to import every character
## in [code]assets/audio/voices/[/code].
class_name VoiceRecordingImporter
extends RefCounted

## The level every sample is brought to, as its loudness (RMS) over its steady part.
const TARGET_RMS := 0.25
## Quieter than this share of the peak is silence, for trimming.
const SILENCE_SHARE := 0.03
## The pitches it looks for, in Hz.
const LOWEST_PITCH := 60.0
const HIGHEST_PITCH := 1000.0
## How long the crossfade that hides a loop's seam is, in seconds.
const LOOP_CROSSFADE := 0.012
## The middle share of a held vowel taken as its steady part.
const STEADY_FROM := 0.2
const STEADY_TO := 0.8

const VOWEL_FILES := {&"a": "aah", &"e": "eeh", &"u": "ooh"}
const BEEP_COUNT := 3


## Imports the character [param character] from the WAV files in [param folder]. Null if none of their files are there; problems
## with single files are pushed as warnings and those files skipped.
static func import_character(folder: String, character: String, rate := 22050.0) -> VoiceRecording:
	var recording := VoiceRecording.new()
	recording.sample_rate = rate
	for key in VOWEL_FILES:
		var path := folder.path_join("%s_%s.wav" % [character, VOWEL_FILES[key]])
		if not FileAccess.file_exists(path):
			continue
		var samples := read_wav(path, rate)
		var vowel := make_loop(samples, rate)
		if vowel.is_empty():
			push_warning("VoiceRecordingImporter: %s has no steady pitched part to loop, so it's skipped" % path)
			continue
		recording.vowel_loops[key] = vowel["loop"]
		recording.vowel_pitches[key] = vowel["pitch"]
	for i in BEEP_COUNT:
		var path := folder.path_join("%s_beep%d.wav" % [character, i + 1])
		if not FileAccess.file_exists(path):
			continue
		var beep := level(trim(read_wav(path, rate)))
		if beep.size() < roundi(0.02 * rate):
			push_warning("VoiceRecordingImporter: %s is silent or under 20 ms, so it's skipped" % path)
			continue
		recording.beeps.append(beep)
		recording.beep_pitches.append(measure_pitch(beep, rate))
	return recording if recording.has_vowels() or recording.has_beeps() else null


## A WAV file's samples, mixed to mono and resampled to [param rate]. Empty, with a warning, if it can't be read.
static func read_wav(path: String, rate := 22050.0) -> PackedFloat32Array:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 44 or bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		push_warning("VoiceRecordingImporter: %s isn't a WAV file" % path)
		return PackedFloat32Array()
	var format := 0
	var channels := 0
	var file_rate := 0
	var bits := 0
	var data_at := -1
	var data_size := 0
	var at := 12
	while at + 8 <= bytes.size():
		var chunk := bytes.slice(at, at + 4).get_string_from_ascii()
		var size := bytes.decode_u32(at + 4)
		if chunk == "fmt ":
			format = bytes.decode_u16(at + 8)
			channels = bytes.decode_u16(at + 10)
			file_rate = bytes.decode_u32(at + 12)
			bits = bytes.decode_u16(at + 22)
			# WAVE_FORMAT_EXTENSIBLE: the real format is the first two bytes of its sub-format.
			if format == 0xFFFE and size >= 26:
				format = bytes.decode_u16(at + 32)
		elif chunk == "data":
			data_at = at + 8
			data_size = mini(size, bytes.size() - data_at)
		at += 8 + size + (size & 1)
	var readable := (format == 1 and bits in [16, 24, 32]) or (format == 3 and bits == 32)
	if data_at < 0 or channels < 1 or file_rate <= 0 or not readable:
		push_warning("VoiceRecordingImporter: %s isn't PCM (16, 24 or 32 bits) or 32-bit float" % path)
		return PackedFloat32Array()
	var step := bits / 8
	var frames := data_size / (step * channels)
	var mono := PackedFloat32Array()
	mono.resize(frames)
	for f in frames:
		var total := 0.0
		for c in channels:
			var offset := data_at + (f * channels + c) * step
			match bits:
				16:
					total += bytes.decode_s16(offset) / 32768.0
				24:
					var value := bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16)
					if value & 0x800000:
						value -= 0x1000000
					total += value / 8388608.0
				_:
					total += bytes.decode_float(offset) if format == 3 else bytes.decode_s32(offset) / 2147483648.0
		mono[f] = total / channels
	return resample(mono, float(file_rate), rate)


## [param samples] at [param from_rate] turned to [param to_rate], by straight lines between samples (enough for a voice going to
## a lo-fi rate). A low-pass first would be cleaner; a hard filter isn't needed for mumble.
static func resample(samples: PackedFloat32Array, from_rate: float, to_rate: float) -> PackedFloat32Array:
	if is_equal_approx(from_rate, to_rate) or samples.is_empty():
		return samples
	var ratio := from_rate / to_rate
	var count := floori((samples.size() - 1) / ratio) + 1
	var out := PackedFloat32Array()
	out.resize(count)
	for i in count:
		var position := i * ratio
		var low := floori(position)
		var high := mini(low + 1, samples.size() - 1)
		out[i] = lerpf(samples[low], samples[high], position - low)
	return out


## [param samples] without the silence at either end.
static func trim(samples: PackedFloat32Array) -> PackedFloat32Array:
	var peak := 0.0
	for value in samples:
		peak = maxf(peak, absf(value))
	if peak <= 0.0:
		return PackedFloat32Array()
	var floor_level := peak * SILENCE_SHARE
	var first := 0
	while first < samples.size() and absf(samples[first]) < floor_level:
		first += 1
	var last := samples.size() - 1
	while last > first and absf(samples[last]) < floor_level:
		last -= 1
	return samples.slice(first, last + 1)


## [param samples] scaled to [constant TARGET_RMS] over their middle (the steady part, not the start and end).
static func level(samples: PackedFloat32Array) -> PackedFloat32Array:
	var from := floori(samples.size() * STEADY_FROM)
	var to := maxi(ceili(samples.size() * STEADY_TO), from + 1)
	var total := 0.0
	for i in range(from, mini(to, samples.size())):
		total += samples[i] * samples[i]
	var rms := sqrt(total / maxf(to - from, 1.0))
	if rms <= 0.0:
		return samples
	var scaled := samples.duplicate()
	var gain := TARGET_RMS / rms
	for i in scaled.size():
		scaled[i] = clampf(scaled[i] * gain, -1.0, 1.0)
	return scaled


## The pitch of [param samples] in Hz, from the strongest repeat (autocorrelation) over their middle; 0 if there's none.
static func measure_pitch(samples: PackedFloat32Array, rate := 22050.0) -> float:
	var period := _period(samples, rate)
	return rate / period if period > 0.0 else 0.0


## A held vowel made ready: trimmed, levelled, and its steady middle cut to a whole number of its periods and crossfaded at the seam,
## so it loops with no click. [code]{"loop": PackedFloat32Array, "pitch": float}[/code], or empty if it has no steady pitch.
static func make_loop(samples: PackedFloat32Array, rate := 22050.0) -> Dictionary:
	var trimmed := level(trim(samples))
	var from := floori(trimmed.size() * STEADY_FROM)
	var to := floori(trimmed.size() * STEADY_TO)
	var steady := trimmed.slice(from, to)
	var period := _period(steady, rate)
	var fade := roundi(LOOP_CROSSFADE * rate)
	if period <= 0.0 or steady.size() < period * 4.0 + fade:
		return {}
	# A whole number of periods, leaving room after the loop for the crossfade to read.
	var length := roundi(floorf((steady.size() - fade) / period) * period)
	var loop := steady.slice(0, length)
	# The loop's start fades in from what follows its end, so its last sample runs on into its first.
	for i in mini(fade, length):
		var t := float(i) / fade
		loop[i] = steady[i] * t + steady[length + i] * (1.0 - t)
	return {"loop": loop, "pitch": rate / period}


# The strongest repeat's length in samples (fractional), over up to 4096 samples from the middle. 0 if nothing repeats clearly.
static func _period(samples: PackedFloat32Array, rate: float) -> float:
	var window := mini(samples.size(), 4096)
	if window < 64:
		return 0.0
	var start := (samples.size() - window) / 2
	var shortest := maxi(floori(rate / HIGHEST_PITCH), 2)
	var longest := mini(ceili(rate / LOWEST_PITCH), window / 2)
	var energy := 0.0
	for i in window:
		energy += samples[start + i] * samples[start + i]
	if energy <= 0.0:
		return 0.0
	var scores := PackedFloat32Array()
	scores.resize(longest + 2)
	var best_lag := 0
	var best := 0.0
	for lag in range(shortest, longest + 1):
		var total := 0.0
		var count := window - lag
		for i in count:
			total += samples[start + i] * samples[start + i + lag]
		var score := total / count
		scores[lag] = score
		if score > best:
			best = score
			best_lag = lag
	if best_lag == 0 or best < energy / window * 0.3:
		return 0.0
	# Prefer the shortest lag nearly as strong as the best, so an octave down isn't taken for the pitch.
	for lag in range(shortest, best_lag):
		if scores[lag] > best * 0.9 and lag > shortest and scores[lag] >= scores[lag - 1] and scores[lag] >= scores[lag + 1]:
			best_lag = lag
			break
	# A parabola through the peak and its neighbours gives the lag to a fraction of a sample.
	var lag := float(best_lag)
	if best_lag > shortest and best_lag < longest:
		var left := scores[best_lag - 1]
		var middle := scores[best_lag]
		var right := scores[best_lag + 1]
		var bend := left - 2.0 * middle + right
		if bend < 0.0:
			lag += 0.5 * (left - right) / bend
	return lag
