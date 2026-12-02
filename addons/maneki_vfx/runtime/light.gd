extends "layers.gd".Base

const Values := preload("values.gd")
const Rand := preload("rand.gd")

const FALLOFF_SIZE := 256
static var _falloff: Texture2D

var _color
var _flicker := 0.0 # its flicker's amount, rate and seed, read once
var _flicker_rate := 10.0
var _flicker_seed := 1


func build(parent: Node) -> void:
	if is_3d:
		var l := OmniLight3D.new()
		l.omni_attenuation = float(def.get("attenuation", 1.0))
		l.shadow_enabled = bool(def.get("shadows", false))
		node = l
	else:
		var l2 := PointLight2D.new()
		l2.texture = falloff()
		l2.shadow_enabled = bool(def.get("shadows", false))
		l2.blend_mode = Light2D.BLEND_MODE_ADD
		l2.range_z_min = RenderingServer.CANVAS_ITEM_Z_MIN
		l2.range_z_max = RenderingServer.CANVAS_ITEM_Z_MAX
		node = l2
	node.name = def["id"]
	parent.add_child(node)
	_color = Values.resolve_color(def.get("color", "$primary"), ctx.palette)
	_flicker = float(def.get("flicker", 0.0))
	_flicker_rate = float(def.get("flicker_rate", 10.0))
	_flicker_seed = int(def.get("seed", 1))
	if curves != null:
		curves.set_slot(SLOT_ENERGY, def.get("energy", 2.0))
		curves.set_slot(SLOT_RANGE, def.get("range", 4.0))
		curves.set_slot(SLOT_COLOR, _color)


static func falloff() -> Texture2D:
	if _falloff == null:
		var img := Image.create(FALLOFF_SIZE, FALLOFF_SIZE, false, Image.FORMAT_RGBA8)
		var half := FALLOFF_SIZE * 0.5
		for y in FALLOFF_SIZE:
			for x in FALLOFF_SIZE:
				var r := Vector2(float(x) + 0.5 - half, float(y) + 0.5 - half).length() / half
				var k := clampf(1.0 - r, 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, k * k))
		_falloff = ImageTexture.create_from_image(img)
	return _falloff


func flicker_at(clock: float) -> float:
	var amount := float(def.get("flicker", 0.0))
	if amount <= 0.0:
		return 1.0
	var rate := float(def.get("flicker_rate", 10.0))
	var seed := int(def.get("seed", 1))
	var n := 0.65 * Rand.noise1(clock * rate, seed, 0) + 0.35 * Rand.noise1(clock * rate * 2.7, seed, 1)
	return 1.0 - amount * n


func apply(u: float, time: float, abs_time: float) -> void:
	_place(u)
	if is_3d and curves != null:
		var flicker: float = curves.flicker(_clock(time, abs_time), _flicker, _flicker_rate, _flicker_seed) if _flicker > 0.0 else 1.0
		curves.light_3d(node, u, float(ctx.style.get("emission_scale", 1.0)), flicker, SLOT_ENERGY, SLOT_OPACITY, SLOT_COLOR, SLOT_RANGE)
		return
	var energy := Values.f(def.get("energy", 2.0), u) * Values.f(def.get("opacity", 1), u) * float(ctx.style.get("emission_scale", 1.0)) * flicker_at(_clock(time, abs_time))
	var c := Values.col(_color, u)
	var peak := maxf(maxf(c.r, c.g), maxf(c.b, 1.0))
	var shown := Color(c.r / peak, c.g / peak, c.b / peak)
	if is_3d or not ctx.hdr_2d:
		shown = shown.linear_to_srgb()
	energy *= peak
	var reach := Values.f(def.get("range", 4.0), u)
	if is_3d:
		var l: OmniLight3D = node
		l.light_energy = energy
		l.light_color = shown
		# A light's range ignores its node's scale, so a scaled effect (its "scale", or the game's spawn scale) scales it here.
		l.omni_range = reach * (l.global_basis.get_scale().x if l.is_inside_tree() else 1.0)
	else:
		var l2: PointLight2D = node
		l2.energy = energy
		l2.color = shown
		l2.texture_scale = reach / (FALLOFF_SIZE * 0.5)
