## Written by Claude (claude-opus-5-5), 2026-11-30: headless self-test for parry and guard on one button (pawn spec 8.20, the owner's
## design): a perfect parry deflects any push from the front but an unparryable attack; the parry after it deflects pushes up to 60;
## the guard while the button is held takes 70% off damage from the front and holds pushes under 50, and a stronger push breaks it;
## hits from behind land in full; the button held keeps the guard, let go ends it after the parry window; a knockback's own strength
## decides what it interrupts.
## Exits 0 on success, 1 on failure. Run from the project folder:
##   godot --headless --path . "res://assets/scripts/abilities/tests/guard_parry_selftest.tscn"
extends SelfTest

const PAWN_SCENE := "res://assets/scenes/samples/faction_player.tscn" # its abilities include Parry (faction_parry.tres)
const NO_AI: Array[StringName] = [&"AISensingManager", &"AIMemory", &"AITargetSelector", &"AIStateManager", &"AIBehaviourManager"]
const PERFECT := "res://assets/scripts/resources/effects/parry_perfect.tres"
const WINDOW := "res://assets/scripts/resources/effects/parry_stance.tres"
const GUARD := "res://assets/scripts/resources/effects/guard_stance.tres"


func _ready() -> void:
	print("--- Guard and parry self-test ---")
	TickDriver.tick_rate = TickDriver.REFERENCE_RATE
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(200, 1, 200)
	shape.shape = box
	shape.position.y = -0.5
	floor_body.add_child(shape)
	add_child(floor_body)
	await _test_windows()
	await _test_guard()
	await _test_one_button()
	print("--- ALL PASSED ---" if _failures == 0 else "--- %d FAILED ---" % _failures)
	get_tree().quit(0 if _failures == 0 else 1)


# Each window on its own, by applying its effect: what it deflects.
func _test_windows() -> void:
	var defender := _make_pawn(Vector3(0, 0.1, 0), 0)
	var attacker := _make_pawn(Vector3(0, 0.1, -1.5), 1) # in front: the defender faces -Z at yaw 0
	await _ticks(5)
	var stats := defender.status_manager
	stats.apply_effect(load(PERFECT), defender)
	_check(_blocked(defender, _push_hit(attacker, defender, 20, 55)) and _blocked(defender, _push_hit(attacker, defender, 20, 200)),
		"a perfect parry deflects any push from the front (55, 200)")
	var unparryable := _push_hit(attacker, defender, 20, 30)
	unparryable.ability = _unparryable_swing(attacker)
	_check(unparryable.is_unparryable() and not _blocked(defender, unparryable), "but not an attack tagged ability.unparryable")
	# Claude 2026-12-11: every pawn of a kind shares its tag masks (AbilityBase.KindLayout); a tag on one pawn's own settings stays its own.
	var plain := _push_hit(defender, attacker, 20, 30)
	plain.ability = defender.ability_manager.get_node("MeleeAttack")
	_check(not plain.is_unparryable(), "another pawn's attack of the same kind isn't unparryable (the tag is that pawn's own)")
	await _test_shared_definition_edit(attacker, defender)
	stats.remove_all()
	stats.fill_current(&"Health")
	stats.apply_effect(load(WINDOW), defender)
	_check(_blocked(defender, _push_hit(attacker, defender, 20, 55)) and _blocked(defender, _push_hit(attacker, defender, 20, 60)),
		"the parry window deflects pushes up to 60: everything today (the smash is 55)")
	_check(not _blocked(defender, _push_hit(attacker, defender, 20, 61)), "and not a stronger one (61)")
	defender.queue_free()
	attacker.queue_free()
	await _ticks(2)


# The guard on its own: what it takes off, what it holds, what breaks it, and the back.
func _test_guard() -> void:
	var defender := _make_pawn(Vector3(20, 0.1, 0), 0)
	var front := _make_pawn(Vector3(20, 0.1, -1.5), 1)
	var behind := _make_pawn(Vector3(20, 0.1, 1.5), 1)
	await _ticks(5)
	var stats := defender.status_manager
	var pushed := [0]
	defender.ability_manager.ability_started.connect(func(ability: AbilityBase) -> void:
		if ability is KnockbackAbility:
			pushed[0] += 1)
	stats.apply_effect(load(GUARD), defender)
	_check(defender.owned_tags.has(Tags.STATUS.GUARDING), "(guarding)")
	var light := _push_hit(front, defender, 20, 30)
	defender.ability_manager.receive_hit(light)
	await _ticks(2)
	_check(is_equal_approx(stats.get_health(), 94.0) and pushed[0] == 0 and light.knockback_blocked,
		"a light hit from the front: 70%% off its damage (Health %.0f) and no push" % stats.get_health())
	var smash := _push_hit(front, defender, 20, 55)
	defender.ability_manager.receive_hit(smash)
	await _ticks(2)
	_check(is_equal_approx(stats.get_health(), 88.0) and pushed[0] == 1, "a smash (55) breaks the guard: still 70%% off (Health %.0f), and it pushes" % stats.get_health())
	await _ticks(30)
	stats.apply_effect(load(GUARD), defender)
	stats.fill_current(&"Health")
	defender.ability_manager.receive_hit(_push_hit(behind, defender, 20, 30))
	await _ticks(2)
	_check(is_equal_approx(stats.get_health(), 80.0) and pushed[0] == 2, "a hit from behind lands in full (Health %.0f), and pushes" % stats.get_health())
	for pawn in [defender, front, behind]:
		pawn.queue_free()
	await _ticks(2)


# The real button: pressed and held, the windows then the guard; let go, it ends after the window.
func _test_one_button() -> void:
	var defender := _make_pawn(Vector3(40, 0.1, 0), 0)
	var attacker := _make_pawn(Vector3(40, 0.1, -1.5), 1)
	await _ticks(10)
	var ai := defender.controller_manager.ai_controller as AIController
	var parry: AbilityBase = null
	for ability in defender.ability_manager.get_abilities():
		if ability is ParryAbility:
			parry = ability
	ai.hold(&"parry")
	await _ticks(2)
	var owned := defender.owned_tags
	_check(parry.is_running_timed() and owned.has(Tags.STATUS.PARRYING) and owned.has(Tags.STATUS.GUARDING), "pressed: parrying and guarding at once")
	await _ticks(30)
	_check(parry.is_running_timed() and not owned.has(Tags.STATUS.PARRYING) and owned.has(Tags.STATUS.GUARDING),
		"held past the window: no longer parrying, still guarding")
	ai.hold(&"parry", false)
	await _ticks(3)
	_check(not parry.is_running_timed() and not owned.has(Tags.STATUS.GUARDING), "let go: the guard ends")
	await _ticks(120)
	ai.press(&"parry")
	await _ticks(2)
	ai.hold(&"parry", false)
	await _ticks(30)
	_check(not parry.is_running_timed() and not owned.has(Tags.STATUS.PARRYING) and not owned.has(Tags.STATUS.GUARDING),
		"a tap: the parry window, then it ends, with no guard held on")
	defender.queue_free()
	attacker.queue_free()
	await _ticks(2)


# A hit from attacker with a damage effect and a push of this strength (KnockbackEffector.interrupt_priority).
func _push_hit(attacker: Pawn, target: Pawn, damage: int, priority: int) -> HitInfo:
	var push := Effect.make_knockback(6.0, 10)
	for effector in push.effectors:
		if effector is KnockbackEffector:
			effector.interrupt_priority = priority
	push.effect_name = StringName("push_%d" % priority)
	var hit := HitInfo.new()
	hit.attacker = attacker
	hit.target = target
	hit.tick = TickDriver.tick
	hit.effects = [Effect.make_damage(damage), push]
	var away := target.global_position - attacker.global_position
	away.y = 0.0
	hit.direction = away.normalized()
	return hit


# Whether the hit ability blocks this hit now (asked directly; nothing lands).
func _blocked(target: Pawn, hit: HitInfo) -> bool:
	var receiving: ReceiveHitAbility = null
	for ability in target.ability_manager.get_abilities():
		if ability is ReceiveHitAbility:
			receiving = ability
	return receiving.blocked_by(hit) == ReceiveHitAbility.BLOCKED_PARRIED


# An attack of the attacker's, tagged ability.unparryable (in its own settings: other pawns using its definition don't get it).
# Claude 2026-12-11: the tag goes into its own variant in place, then settings_changed: the manager must work its settings and masks out
# again even though its definition is the same object (this edited the shared definition before, and broke when gathering stopped
# working settings out again).
func _unparryable_swing(attacker: Pawn) -> AbilityBase:
	var swing: AbilityBase = attacker.ability_manager.get_node("MeleeAttack")
	var own := swing.make_definition_unique()
	var extra: Array[StringName] = own.extra_categories.duplicate()
	extra.append(Tags.ABILITY.UNPARRYABLE)
	own.extra_categories = extra
	attacker.ability_manager.settings_changed()
	return swing


# Claude 2026-12-11: a shared definition edited in place while playing (a designer's live tweak), then settings_changed on a pawn whose
# ability runs with it: its masks follow, though its kind's layout (keyed by that same resource) had them cached. Put back after.
func _test_shared_definition_edit(attacker: Pawn, defender: Pawn) -> void:
	var swing: AbilityBase = defender.ability_manager.get_node("MeleeAttack")
	_check(not swing.has_own_settings() and swing.kind_layout() != null, "the defender's swing runs with its kind's shared layout")
	var shared: AbilityDefinition = swing.definition
	var before: Array[StringName] = shared.extra_categories.duplicate()
	var extra: Array[StringName] = before.duplicate()
	extra.append(Tags.ABILITY.UNPARRYABLE)
	shared.extra_categories = extra
	defender.ability_manager.settings_changed()
	var hit := _push_hit(defender, attacker, 20, 30)
	hit.ability = swing
	_check(hit.is_unparryable(), "a shared definition edited in place, then settings_changed: the masks follow, not the kind's cached ones")
	shared.extra_categories = before
	defender.ability_manager.settings_changed()
	_check(not hit.is_unparryable(), "and put back, they follow again")
	await _ticks(1)


func _make_pawn(at: Vector3, team: int) -> Pawn:
	var pawn: Pawn = load(PAWN_SCENE).instantiate()
	pawn.skip_default_parts = NO_AI
	pawn.team = team
	pawn.position = at
	add_child(pawn)
	return pawn


func _ticks(count: int) -> void:
	for i in count:
		await get_tree().physics_frame
