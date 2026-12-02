# Written by Claude (claude-opus-5-5), 2026-12-02. History: vfx/CHANGELOG.md.
## The graphics quality of effects: a preset of dials that cut what effects cost on weaker machines, set in the graphics settings.
## [VfxManager] builds every effect with it. Changing it rebuilds effects from then on (the cache and the pool are emptied).
##
## Measured in docs/vfx/VFX_QUALITY_PROPOSAL.md: effect lights matter most (12 to 58% of a lit effect's cost), then dropping
## ambient and smoke layers; glow size helps large effects on a weak GPU. Layers that carry gameplay information are authored with
## role "core", which no preset drops, and any layer can opt out with "keep": "always" or set its own "drop_below".
## [codeblock]
## GameMode.get_module(VfxManager).set_quality(VfxQuality.preset(&"low"))
## [/codeblock]
class_name VfxQuality
extends Resource

## Which effects keep their lights.
enum Lights {
	ALL, ## Every effect.
	HERO, ## Only the local player's own cues (the hero budget class).
	NONE, ## None.
}

## The presets from lowest to highest; a layer's "drop_below" names one of them.
const LEVELS: Array[StringName] = [&"low", &"medium", &"high", &"ultra"]

## Which preset this is (one of [constant LEVELS]): a layer with "drop_below" set to a higher preset isn't built.
@export var level: StringName = &"ultra"
## Which effects keep their lights.
@export var lights := Lights.ALL
## Layers of these roles aren't built (core is never dropped, even if listed).
@export var drop_roles: PackedStringArray = []
## Screen distortion layers on or off.
@export var distortion := true
## Glow layers' scale is multiplied by this.
@export_range(0.1, 1.0, 0.05) var glow_scale := 1.0
## The budget classes' furthest drawing distance is multiplied by this.
@export_range(0.1, 1.0, 0.05) var distance_scale := 1.0
## The most effects playing at once (VfxManager.max_live_total).
@export_range(1, 1024, 1) var max_live_total := 96


## A preset by name (low, medium, high, ultra), as measured. An unknown name gives ultra.
static func preset(preset_name: StringName) -> VfxQuality:
	var q := VfxQuality.new()
	q.level = preset_name if LEVELS.has(preset_name) else &"ultra"
	match q.level:
		&"high":
			q.lights = Lights.HERO
		&"medium":
			q.lights = Lights.NONE
			q.drop_roles = PackedStringArray(["ambient", "smoke"])
			q.distortion = false
			q.distance_scale = 0.7
			q.max_live_total = 64
		&"low":
			q.lights = Lights.NONE
			q.drop_roles = PackedStringArray(["ambient", "smoke", "distortion"])
			q.distortion = false
			q.glow_scale = 0.7
			q.distance_scale = 0.5
			q.max_live_total = 40
	return q


## The options the effects runtime builds an effect with (maneki_vfx's "quality" option), for a cue that keeps its lights or not.
func runtime_options(with_lights: bool) -> Dictionary:
	return {"level": LEVELS.find(level), "lights": with_lights, "drop_roles": drop_roles, "distortion": distortion,
		"glow_scale": glow_scale}


## Whether a cue in this budget class keeps its lights.
func lights_for(budget_name: StringName) -> bool:
	return lights == Lights.ALL or (lights == Lights.HERO and budget_name == &"hero")
