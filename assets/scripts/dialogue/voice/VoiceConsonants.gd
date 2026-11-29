# Written by Claude (claude-opus-5-5), 2026-11-30. History: dialogue/CHANGELOG.md.
## The consonants' gestures: one [VoiceGesture] per kind of consonant, and which letters are which kind.
##
## The defaults come from how each kind is made in real speech, simplified. A [VoiceProfile] can carry its own copy to change them.
class_name VoiceConsonants
extends Resource

## p, t, k: a closure, then a sharp burst.
@export var stop_voiceless: VoiceGesture
## b, d, g: a shorter closure, then a softer burst.
@export var stop_voiced: VoiceGesture
## s, sh, x: a high hiss with no tone under it.
@export var hiss_high: VoiceGesture
## f, th: a lower, softer hiss.
@export var hiss_low: VoiceGesture
## z: a high hiss with the tone under it.
@export var buzz_high: VoiceGesture
## v: a low hiss with the tone under it.
@export var buzz_low: VoiceGesture
## h: a breathy, quiet hiss.
@export var breath: VoiceGesture
## m, n, ng: a muffled hum.
@export var nasal: VoiceGesture
## l: a quick slide into the vowel.
@export var liquid: VoiceGesture
## r: a rolled tremolo.
@export var roll: VoiceGesture
## w: a slide from an oo shape.
@export var glide_w: VoiceGesture
## y: a slide from an ee shape.
@export var glide_y: VoiceGesture
## ch, j: a stop, then a hiss.
@export var affricate: VoiceGesture

# Which gesture each consonant (letter or digraph, lower case) uses, by property name.
const KINDS := {
	"p": &"stop_voiceless", "t": &"stop_voiceless", "k": &"stop_voiceless", "c": &"stop_voiceless", "ck": &"stop_voiceless",
	"q": &"stop_voiceless", "qu": &"stop_voiceless", "b": &"stop_voiced", "d": &"stop_voiced", "g": &"stop_voiced",
	"s": &"hiss_high", "sh": &"hiss_high", "x": &"hiss_high", "f": &"hiss_low", "ph": &"hiss_low", "th": &"hiss_low",
	"z": &"buzz_high", "v": &"buzz_low", "h": &"breath", "m": &"nasal", "n": &"nasal", "ng": &"nasal", "l": &"liquid",
	"r": &"roll", "w": &"glide_w", "wh": &"glide_w", "y": &"glide_y", "ch": &"affricate", "j": &"affricate",
}

static var _defaults: VoiceConsonants = null


func _init() -> void:
	stop_voiceless = VoiceGesture.make({"length": 0.045, "silence": 0.025, "loudness": 1.2, "hiss": 3.0, "hiss_hz": 3000.0,
		"voicing": 0.3, "pitch_drop": 3.0})
	stop_voiced = VoiceGesture.make({"length": 0.03, "silence": 0.012, "loudness": 1.0, "pitch_drop": 2.0})
	hiss_high = VoiceGesture.make({"length": 0.07, "loudness": 0.55, "hiss": 9.0, "hiss_hz": 5500.0, "voicing": 0.0})
	hiss_low = VoiceGesture.make({"length": 0.06, "loudness": 0.4, "hiss": 7.0, "hiss_hz": 2200.0, "voicing": 0.0})
	buzz_high = VoiceGesture.make({"length": 0.06, "loudness": 0.6, "hiss": 6.0, "hiss_hz": 4500.0, "voicing": 0.6})
	buzz_low = VoiceGesture.make({"length": 0.05, "loudness": 0.55, "hiss": 5.0, "hiss_hz": 2000.0, "voicing": 0.6})
	breath = VoiceGesture.make({"length": 0.05, "loudness": 0.3, "hiss": 6.0, "hiss_hz": 1500.0, "voicing": 0.1})
	nasal = VoiceGesture.make({"length": 0.06, "loudness": 0.7, "lowpass_hz": 450.0})
	liquid = VoiceGesture.make({"length": 0.045, "loudness": 0.85, "slide_from": Vector2(360.0, 1300.0)})
	roll = VoiceGesture.make({"length": 0.06, "loudness": 0.85, "tremolo_hz": 28.0, "tremolo_depth": 0.8})
	glide_w = VoiceGesture.make({"length": 0.06, "loudness": 0.8, "slide_from": Vector2(300.0, 700.0)})
	glide_y = VoiceGesture.make({"length": 0.06, "loudness": 0.85, "slide_from": Vector2(280.0, 2300.0)})
	affricate = VoiceGesture.make({"length": 0.07, "silence": 0.02, "loudness": 0.6, "hiss": 8.0, "hiss_hz": 4000.0,
		"voicing": 0.2})


## The gesture for [param consonant] (a letter or digraph, lower case), or null for one it doesn't know.
func gesture_for(consonant: String) -> VoiceGesture:
	var kind: StringName = KINDS.get(consonant, &"")
	return get(kind) as VoiceGesture if kind != &"" else null


## The shared defaults, for a profile with none of its own.
static func defaults() -> VoiceConsonants:
	if _defaults == null:
		_defaults = VoiceConsonants.new()
	return _defaults
