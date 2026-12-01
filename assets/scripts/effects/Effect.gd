# Written by Claude (claude-opus-5-5), 2026-11-10. History: effects/CHANGELOG.md.
## One effect, such as a sword hit, a poison or a combo boost: what it does to the pawn it's applied to.
##
## A Resource, saved as a .tres and tuned in one place however many abilities use it. Instant (duration 0) fires its
## [member effectors] once; over time stays on the pawn for [member duration_ticks] (or until removed), its [member modifiers] holding,
## its [member granted_tags] owned and its effectors firing again each period. Apply one with [method StatusManager.apply_effect];
## effectors fire on the authority only, modifiers and tags hold on every machine.
## Design: pawn spec 8.11.
class_name Effect
extends Resource

## How a second application of the same effect, on the same pawn, combines with the one already there.
enum Stacking {
	REFRESH,   ## its time starts again; it stays one stack
	ADD_STACK, ## one more stack up to max_stacks, and its time starts again; each stack adds its parts' amounts again
	IGNORE,    ## the one already there carries on, and the new one does nothing
}

## A name for readouts and the debug timeline; also how a client recognises an effect made in code (a saved one goes by its path).
@export var effect_name: StringName = &""
## What kind of effect it is, as effect tags ([code]Tags.EFFECT[/code]) such as effect.damage.elemental.fire. Resistances and removing by tag go by these.
@export var tags: Array[StringName] = []
## Tags the pawn owns while it lasts, such as status.parrying: what it puts the pawn in, where [member tags] say what it is. Over
## time only.
@export var granted_tags: Array[StringName] = []
## On: resistances apply and invulnerability (a dash) stops it. Off: it helps, and gets through both.
@export var is_harmful := true
## Ticks at 60 a second it lasts. 0: instant (unless it lasts until removed).
@export_range(0, 36000, 1, "or_greater") var duration_ticks := 0
## On: it lasts until removed (its ability ending, a cleanse, death), whatever duration_ticks says: a parry's stance.
@export var lasts_until_removed := false
## Over time: its effectors fire when first applied, then every this many ticks at 60 a second. 0: only when first applied.
@export_range(0, 3600, 1, "or_greater") var period_ticks := 0
## What a second application on the same pawn does.
@export var stacking := Stacking.REFRESH
## With ADD_STACK: the most stacks it can have.
@export_range(1, 99, 1, "or_greater") var max_stacks := 1
## What it holds while it lasts (slows, boosts, resistances), on every machine. They take hold before the effectors fire.
@export var modifiers: Array[EffectModifier] = []
## What it does when applied and at each period (damage, heals, pushes), in order, on the authority only.
@export var effectors: Array[EffectEffector] = []
@export_group("Presentation")
## A pose held on the character while it lasts (stunned, guarding), over walking ([PawnAnimator]). Empty: none.
@export var held_animation: ActionClip
## The cue fired as it's applied, and as it goes ([GameplayCues]), on every machine with a display. Empty: none.
@export var applied_cue: StringName = &""
@export var removed_cue: StringName = &""
@export_group("")

# Every over-time effect seen on this machine, by id, so an id a rollback or snapshot loads into a pawn's active list finds its effect.
static var _by_id := {}
var _id := 0
var _mask := -1 # its tags as one mask, parents included; -1 until first worked out
var _mask_generation := -1 # the TagRegistry.generation _mask was worked out for: tags added since can change a parent's bits


## True if it's instant: its effectors fire once and it isn't kept.
func is_instant() -> bool:
	return duration_ticks <= 0 and not lasts_until_removed


## Its tags as one mask, parents included ([method TagRegistry.full_mask_of_list]), worked out once.
func get_tag_mask() -> int:
	if _mask < 0 or _mask_generation != TagRegistry.generation:
		_mask = TagRegistry.full_mask_of_list(tags)
		_mask_generation = TagRegistry.generation
	return _mask


## True if it has this tag, or a tag inside it: an effect tagged effect.damage.elemental.fire has effect.damage.elemental.
func has_tag(tag: StringName) -> bool:
	return TagRegistry.has_tag(tag) and get_tag_mask() & TagRegistry.own_bit(tag) != 0


## True if it has modifiers, which hold while it lasts.
func has_modifiers() -> bool:
	for modifier in modifiers:
		if modifier:
			return true
	return false


## How much its StatChangeEffectors change a stat in one go, before resistances; damage is negative. For readouts before a hit lands.
func planned_change(stat: StringName) -> float:
	var total := 0.0
	for effector in effectors:
		if effector is StatChangeEffector and effector.stat == stat:
			total += effector.amount
	return total


## The number a pawn's active list stores for this effect, the same on every machine: a hash of its file path, else its effect_name. Never 0.
func get_id() -> int:
	if _id == 0:
		var key := resource_path if resource_path != "" else String(effect_name)
		if key == "":
			key = "unnamed effect %d" % get_instance_id() # differs between machines, so offline only
		# hash() is 32-bit; the mask keeps it positive.
		var number := key.hash() & 0x7FFFFFFF
		_id = number if number != 0 else 1
	return _id


## Makes this effect findable by its id on this machine. Two different effects with the same id is an error: rename one.
## The AbilityManager registers every effect its abilities can apply; the StatusManager registers any other it's given.
func register() -> void:
	var id := get_id()
	var known: Effect = _by_id.get(id)
	if known == null:
		_by_id[id] = self
	elif known != self:
		push_error("[Effect] '%s' and '%s' have the same id; one of them won't be recognised. Rename one." % [known.describe(), describe()])


## The registered effect with this id, or null.
static func find(id: int) -> Effect:
	return _by_id.get(id)


## A short name for readouts: effect_name, or the file's name.
func describe() -> String:
	if effect_name != &"":
		return String(effect_name)
	return resource_path.get_file().get_basename() if resource_path != "" else "effect"


## An instant effect that takes this much Health, for hits made in code (a trap, a test). Tagged effect.damage.physical unless given tags.
static func make_damage(amount: float, damage_tags: Array[StringName] = [Tags.EFFECT.DAMAGE_PHYSICAL]) -> Effect:
	var effect := Effect.new()
	effect.effect_name = &"damage"
	effect.tags = damage_tags
	var damage := StatChangeEffector.new()
	damage.stat = StatusManager.HEALTH
	damage.amount = -absf(amount)
	effect.effectors = [damage]
	return effect


## An effect that makes the pawn invulnerable for this many ticks (at 60 a second): it grants status.invulnerable. A Dash's default.
static func make_invulnerable(ticks: int) -> Effect:
	var effect := Effect.new()
	effect.effect_name = StringName("invulnerable_%d" % ticks) # one id per length, the same on every machine
	effect.is_harmful = false
	effect.duration_ticks = ticks
	effect.granted_tags = [Tags.STATUS.INVULNERABLE]
	return effect


## An effect that parries until removed, with this front and reply: it grants status.parrying and holds a [ParryModifier]. A Parry's
## default (120 degrees, no reply). Effects made in code are recognised by name, so make one per front and reply, and keep it.
static func make_parrying(front_degrees := 120.0, reply: Array[Effect] = []) -> Effect:
	var effect := Effect.new()
	# Named by everything that makes it differ, so two different parries never share a name (and so an id).
	var reply_names := PackedStringArray()
	for replied in reply:
		reply_names.append(String(replied.effect_name) if replied else "")
	effect.effect_name = StringName("parrying_%d_%s" % [roundi(front_degrees), ",".join(reply_names)] if not reply.is_empty() else "parrying_%d" % roundi(front_degrees))
	effect.is_harmful = false
	effect.lasts_until_removed = true
	effect.granted_tags = [Tags.STATUS.PARRYING]
	var parry := ParryModifier.new()
	parry.front_degrees = front_degrees
	parry.reply_effects = reply
	effect.modifiers = [parry]
	return effect


## A held effect that guards (status.guarding, a [GuardModifier]): for a guard made in code, or a Parry with no effects of its own.
static func make_guarding(front_degrees := 120.0, threshold := 50, damage_reduction := 0.7) -> Effect:
	var effect := Effect.new()
	effect.effect_name = StringName("guarding_%d_%d_%d" % [roundi(front_degrees), threshold, roundi(damage_reduction * 100.0)])
	effect.is_harmful = false
	effect.lasts_until_removed = true
	effect.granted_tags = [Tags.STATUS.GUARDING]
	var guard := GuardModifier.new()
	guard.front_degrees = front_degrees
	guard.threshold = threshold
	guard.damage_reduction = damage_reduction
	effect.modifiers = [guard]
	return effect


## An instant effect that pushes the pawn along the hit's direction, for hits made in code. ticks are written for 60 a second.
static func make_knockback(speed: float, ticks: int, hop := 0.0) -> Effect:
	var effect := Effect.new()
	effect.effect_name = &"knockback"
	var push := KnockbackEffector.new()
	push.speed = speed
	push.ticks = ticks
	push.hop_speed = hop
	effect.effectors = [push]
	return effect
