# Written by Claude (claude-opus-5-5), 2026-11-30. History: audio/CHANGELOG.md.
# Makes the base's placeholder sounds, synthesised in code until a game has real ones: sword swings, hits, a death, a jump, a dash
# and footsteps (several takes each), their SoundDefinitions, the four SoundAttenuation presets, and a PawnSounds set naming them;
# and for rooms (the audio rooms sample): room tone and wind loops, and a bird's chirp.
# Two runs, as new sound files have to be imported before resources can point at them:
#   bash tools/godot_run.sh --headless --path . --script res://tools/audio/make_placeholder_sounds.gd -- --sounds
#   bash tools/godot_run.sh --headless --import --path .
#   bash tools/godot_run.sh --headless --path . --script res://tools/audio/make_placeholder_sounds.gd -- --resources
extends SceneTree

const SOUNDS := "res://assets/audio/placeholder/"
const ATTENUATION := "res://assets/audio/attenuation/"
const RATE := 44100

var _noise := RandomNumberGenerator.new()


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	DirAccess.make_dir_recursive_absolute(SOUNDS)
	DirAccess.make_dir_recursive_absolute(ATTENUATION)
	if "--sounds" in args:
		for take in 3:
			_save("swing_%d" % take, _whoosh(0.2 + take * 0.02, 700.0 + take * 150.0, 2600.0 + take * 300.0, 11 + take))
			_save("hit_%d" % take, _hit(0.2, 95.0 - take * 10.0, 21 + take))
		_save("death", _death())
		_save("jump", _jump())
		_save("dash", _whoosh(0.32, 900.0, 4200.0, 31))
		for take in 4:
			_save("footstep_%d" % take, _footstep(41 + take, 1.0 + take * 0.08))
		_save("room_tone", _noise_loop(4.0, 180.0, 0.0, 61))
		_save("wind", _noise_loop(6.0, 700.0, 0.6, 71))
		_save("chirp", _chirp())
		print("make_placeholder_sounds: sounds written to %s; import, then run again with --resources" % SOUNDS)
	if "--resources" in args:
		var voice := _attenuation("voice", 2.5, 30.0, -10.0)
		var small := _attenuation("sfx_small", 2.0, 25.0, -14.0)
		var large := _attenuation("sfx_large", 6.0, 80.0, -8.0)
		_attenuation("ambience", 10.0, 60.0, -4.0)
		var set := PawnSounds.new()
		var swing := _definition("swing", ["swing_0", "swing_1", "swing_2"], small, &"swings", 8, -4.0)
		# Every attack swings: the arena's, and the faction arena's combo and heavy attacks.
		for attack in [&"MeleeAttack", &"SecondSwing", &"FinisherSwing", &"HeavyAttack", &"HeavySmash"]:
			set.abilities[attack] = swing
		set.abilities[&"Jump"] = _definition("jump", ["jump"], small, &"movement", 8, -8.0)
		set.abilities[&"Dash"] = _definition("dash", ["dash"], small, &"movement", 8, -5.0)
		set.hit = _definition("hit", ["hit_0", "hit_1", "hit_2"], large, &"hits", 10, -2.0)
		set.death = _definition("death", ["death"], voice, &"deaths", 4, -3.0)
		set.footstep = _definition("footstep", ["footstep_0", "footstep_1", "footstep_2", "footstep_3"], small, &"footsteps", 10, -14.0)
		print("make_placeholder_sounds: pawn sounds (%s)" % error_string(ResourceSaver.save(set, SOUNDS + "pawn_sounds.tres")))
		_definition("chirp", ["chirp"], large, &"birds", 4, -6.0)
	quit()


func _attenuation(file: String, full: float, far: float, air: float) -> SoundAttenuation:
	var preset := SoundAttenuation.new()
	preset.full_volume_distance = full
	preset.max_distance = far
	preset.air_db = air
	var path := ATTENUATION + file + ".tres"
	ResourceSaver.save(preset, path)
	return load(path)


func _definition(file: String, takes: Array, fade: SoundAttenuation, group: StringName, voices: int, volume: float) -> SoundDefinition:
	var definition := SoundDefinition.new()
	for take in takes:
		definition.streams.append(load(SOUNDS + take + ".wav"))
	definition.attenuation = fade
	definition.group = group
	definition.max_voices = voices
	definition.volume_db = volume
	var path := SOUNDS + file + ".tres"
	ResourceSaver.save(definition, path)
	return load(path)


func _save(file: String, samples: PackedFloat32Array) -> void:
	var peak := 0.0001
	for value in samples:
		peak = maxf(peak, absf(value))
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] / peak * 0.85, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = data
	wav.save_to_wav(ProjectSettings.globalize_path(SOUNDS + file + ".wav"))


# A swish: noise through a low-pass whose cutoff sweeps up then down, swelling then fading.
func _whoosh(seconds: float, low_hz: float, high_hz: float, noise_seed: int) -> PackedFloat32Array:
	_noise.seed = noise_seed
	var out := PackedFloat32Array()
	var held := 0.0
	var count := int(seconds * RATE)
	for i in count:
		var t := float(i) / count
		var cutoff := lerpf(low_hz, high_hz, sin(t * PI))
		var k := 1.0 - exp(-TAU * cutoff / RATE)
		held += (_noise.randf_range(-1.0, 1.0) - held) * k
		out.append(held * pow(sin(t * PI), 1.6))
	return out


# A thud: a falling low tone, a short noise crack on top, a quick decay.
func _hit(seconds: float, low_hz: float, noise_seed: int) -> PackedFloat32Array:
	_noise.seed = noise_seed
	var out := PackedFloat32Array()
	var phase := 0.0
	var held := 0.0
	var count := int(seconds * RATE)
	for i in count:
		var t := float(i) / RATE
		phase += TAU * low_hz * (1.0 - 0.5 * t / seconds) / RATE
		held += (_noise.randf_range(-1.0, 1.0) - held) * 0.35
		var body := sin(phase) * exp(-t * 18.0)
		var crack := held * exp(-t * 90.0) * 0.9
		out.append(body + crack)
	return out


# A falling groan: a buzzy tone sliding down, softened, fading.
func _death() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var phase := 0.0
	var held := 0.0
	var count := int(0.7 * RATE)
	for i in count:
		var t := float(i) / count
		phase += TAU * lerpf(210.0, 85.0, t) / RATE
		var buzz := fposmod(phase / TAU, 1.0) * 2.0 - 1.0
		held += (buzz - held) * 0.08
		out.append(held * (1.0 - t) * minf(t * 20.0, 1.0))
	return out


# A hop: a short rising tone with a breath of noise.
func _jump() -> PackedFloat32Array:
	_noise.seed = 51
	var out := PackedFloat32Array()
	var phase := 0.0
	var count := int(0.14 * RATE)
	for i in count:
		var t := float(i) / count
		phase += TAU * lerpf(260.0, 520.0, t) / RATE
		out.append((sin(phase) * 0.6 + _noise.randf_range(-1.0, 1.0) * 0.15) * sin(t * PI))
	return out


# A loop of low-passed noise: room tone (dark, steady) or wind (brighter, gusting by [param gusts]). Its ends fade into each other,
# so it loops without a click.
func _noise_loop(seconds: float, cutoff_hz: float, gusts: float, noise_seed: int) -> PackedFloat32Array:
	_noise.seed = noise_seed
	var out := PackedFloat32Array()
	var held := 0.0
	var count := int(seconds * RATE)
	var k := 1.0 - exp(-TAU * cutoff_hz / RATE)
	for i in count:
		var t := float(i) / count
		held += (_noise.randf_range(-1.0, 1.0) - held) * k
		var swell := 1.0 - gusts * 0.5 * (1.0 + sin(t * TAU * 2.0 + sin(t * TAU * 5.0)))
		out.append(held * swell)
	var blend := int(0.25 * RATE)
	for i in blend:
		var w := float(i) / blend
		out[i] = out[i] * w + out[count - blend + i] * (1.0 - w)
	out.resize(count - blend)
	return out


# A bird: two quick rising whistles.
func _chirp() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var phase := 0.0
	for note in 2:
		var count := int(0.09 * RATE)
		for i in count:
			var t := float(i) / count
			phase += TAU * lerpf(2600.0, 3900.0, t) / RATE
			out.append(sin(phase) * sin(t * PI))
		for i in int(0.05 * RATE):
			out.append(0.0)
	return out


# A footfall: a dull low knock and a scuff of muffled noise, very short.
func _footstep(noise_seed: int, pitch: float) -> PackedFloat32Array:
	_noise.seed = noise_seed
	var out := PackedFloat32Array()
	var phase := 0.0
	var held := 0.0
	var count := int(0.09 * RATE)
	for i in count:
		var t := float(i) / RATE
		phase += TAU * 70.0 * pitch / RATE
		held += (_noise.randf_range(-1.0, 1.0) - held) * 0.08
		out.append(sin(phase) * exp(-t * 60.0) * 0.8 + held * exp(-t * 35.0) * 1.4)
	return out
