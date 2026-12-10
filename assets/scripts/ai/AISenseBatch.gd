# Written by Claude (claude-opus-5-5), 2026-12-10. History: ai/CHANGELOG.md.
## The AI batcher's sense phase: every batched pawn's sensing passes due this tick, run in one C++ call.
##
## The [AIBatchRunner] makes one and hands it to each pawn's [method AISensingManager.tick_sensing] in its sense phase. A pawn whose
## pass can run in C++ ([method AISensingManager.can_batch]) is queued here as a row, with its senses as operations; the rest pass on
## their own, as before. Then [method run] makes one call, [code]AIMemoryWriter.sense_batch[/code], which does each row as the
## pawn's own calls would (sight's and hearing's full passes from the sensing job's results, or sight's refresh of the current target,
## then forgetting), and applies what came back: a decision woken, [signal AIMemory.entity_became_certain], and the passes C++ handed
## back (a pawn with no job result this tick runs its pass in GDScript then). Noises ([AINoise]) are gathered once a tick, not once a
## listener. The batch adds loops, not rules: the GDScript twins are the senses' own passes. Design:
## docs/pawn/AI_BATCHER_PROPOSAL.md, round 2.
class_name AISenseBatch
extends RefCounted

## Rows run in C++ and rows handed back since the game started (for tests).
static var rows_sensed := 0
static var rows_handed_back := 0

# AIMemoryWriter's numbers (ai_memory_writer.h), which GDScript can't name without the library.
const SIGHT_FULL := 0
const HEARING_FULL := 1
const SIGHT_REFRESH := 2
const ROW_WAKE := 1
const ROW_HANDED_BACK := 2

# The rows: each pawn's sensing manager, whether it's a full pass, and the call's columns (ai_memory_writer.h, sense_batch).
var _managers: Array[AISensingManager] = []
var _full := PackedByteArray()
var _writers: Array = []
var _row_op_ends := PackedInt32Array()
var _row_numbers := PackedInt64Array()
var _row_forget := PackedByteArray()
var _op_kinds := PackedByteArray()
var _op_notices := PackedByteArray()
var _op_settings_at := PackedInt32Array()
var _settings := PackedFloat64Array()
var _op_numbers := PackedInt64Array()
var _op_reals := PackedFloat64Array()
var _op_targets: Array = []
var _hearing := false # a hearing operation is queued, so the noises are gathered


## True when the C++ library is there to run a batch.
static func available() -> bool:
	return ClassDB.class_exists(&"AIMemoryWriter")


## Empties the batch for a new tick.
func clear() -> void:
	_managers.clear()
	_full.clear()
	_writers.clear()
	_row_op_ends.clear()
	_row_numbers.clear()
	_row_forget.clear()
	_op_kinds.clear()
	_op_notices.clear()
	_op_settings_at.clear()
	_settings.clear()
	_op_numbers.clear()
	_op_reals.clear()
	_op_targets.clear()
	_hearing = false


## True if nothing is queued.
func is_empty() -> bool:
	return _managers.is_empty()


## Queues a pawn's full pass: each sense's, in tree order ([method AISensingManager.full_pass]), then forgetting.
func add_full(manager: AISensingManager, tick: int) -> void:
	var start := _op_kinds.size()
	for i in manager.batch_senses.size():
		var sense: AISenseBase = manager.batch_senses[i]
		match manager.batch_kinds[i]:
			AISenseBase.BatchKind.SIGHT:
				_add_op(SIGHT_FULL, sense.notices, (sense as SightSense).batch_settings(), 0, 0, 0.0, 0.0, null)
			AISenseBase.BatchKind.HEARING:
				var hearing := sense as HearingSense
				_add_op(HEARING_FULL, sense.notices, hearing.batch_settings(), hearing.window_start(tick), hearing.salt(), 0.0, 0.0, null)
				_hearing = true
	if _op_kinds.size() > start:
		_add_row(manager, true)
	else:
		manager.full_pass(tick) # nothing for the call to do (can_batch needs a sight sense, so this shouldn't happen): as before


## Queues a pawn's refresh: sight's check of the current target ([method SightSense.refresh]). Nothing is queued without a target.
func add_refresh(manager: AISensingManager, _tick: int) -> void:
	var start := _op_kinds.size()
	var ai := manager.pawn.ai
	# has_target() first: the target can be freed between AI steps, and casting a freed object is a script error.
	var target := ai.current_target as Pawn if ai.has_target() else null
	if target == null or not target.is_inside_tree():
		return
	for i in manager.batch_senses.size():
		if manager.batch_kinds[i] == AISenseBase.BatchKind.SIGHT:
			var sight := manager.batch_senses[i] as SightSense
			_add_op(SIGHT_REFRESH, sight.notices, sight.batch_settings(), target.entity_number(), 0, sight.eye_yaw(),
					StatusManager.detectability_of(target), target)
	if _op_kinds.size() > start:
		_add_row(manager, false)


## Runs every queued row in one C++ call, then applies the answers row by row, in the order queued. tick: this tick.
func run(tick: int) -> void:
	if _managers.is_empty():
		return
	var noises: Array = AINoise.batch_columns(tick) if _hearing else [PackedInt64Array(), PackedInt64Array(), PackedVector3Array(),
			PackedFloat64Array(), PackedInt64Array(), PackedInt64Array()]
	var calling := PerfScopes.begin_detailed()
	var answers: Array = ClassDB.class_call_static(&"AIMemoryWriter", &"sense_batch", _writers, _row_op_ends, _row_numbers, _row_forget,
			_op_kinds, _op_notices, _op_settings_at, _settings, _op_numbers, _op_reals, _op_targets, AISensingManager.shared_job(),
			SightGeometryFeeder.get_geometry(), noises[0], noises[1], noises[2], noises[3], noises[4], noises[5], tick,
			TickDriver.get_tick_rate())
	PerfScopes.end(&"ai.sense.batch", calling)
	var applying := PerfScopes.begin_detailed()
	var flags: PackedByteArray = answers[0] if answers.size() > 0 else PackedByteArray()
	var certain: Array = answers[1] if answers.size() > 1 else []
	var next_certain := 0
	for row in _managers.size():
		var manager := _managers[row]
		if not is_instance_valid(manager) or manager.pawn == null or manager.pawn.ai == null:
			continue
		var ai := manager.pawn.ai
		AIManager.stepping = ai
		var row_flags: int = flags[row] if row < flags.size() else ROW_HANDED_BACK
		if row_flags & ROW_HANDED_BACK:
			# Untouched in C++ (no job result, say): the pass in GDScript, as the pawn's own step runs it.
			rows_handed_back += 1
			if _full[row]:
				manager.full_pass(tick)
			ai.refresh_shared_inputs()
			continue
		rows_sensed += 1
		var memory := ai.memory
		if _full[row]:
			manager.batch_pass_done(tick)
			if _row_forget[row] == 0:
				memory.forget_old(tick) # someone listens to entity_forgotten: forgotten here, after the senses, as in a pass
		if row_flags & ROW_WAKE:
			ai.request_decision()
		while next_certain + 1 < certain.size() and int(certain[next_certain]) == row:
			var entity: Variant = certain[next_certain + 1]
			if is_instance_valid(entity):
				memory.entity_became_certain.emit(entity)
			next_certain += 2
		# Sensing can forget rows, which moves the target's: anything read before it this tick is worked out again.
		ai.refresh_shared_inputs()
	PerfScopes.end(&"ai.sense.apply", applying)
	PerfScopes.add(&"ai.sense.rows", 0, _managers.size())


func _add_op(kind: int, notices: int, op_settings: PackedFloat64Array, number_a: int, number_b: int, real_a: float, real_b: float,
		target: Object) -> void:
	_op_kinds.append(kind)
	_op_notices.append(notices)
	_op_settings_at.append(_settings.size())
	_settings.append_array(op_settings)
	_op_numbers.append(number_a)
	_op_numbers.append(number_b)
	_op_reals.append(real_a)
	_op_reals.append(real_b)
	_op_targets.append(target)


func _add_row(manager: AISensingManager, full: bool) -> void:
	var pawn := manager.pawn
	var memory := pawn.ai.memory
	memory.follow_tick_rate()
	_managers.append(manager)
	_full.append(1 if full else 0)
	_writers.append(memory.native_writer())
	_row_op_ends.append(_op_kinds.size())
	_row_numbers.append(pawn.ai.effective_seed())
	_row_numbers.append(pawn.entity_number())
	_row_numbers.append(TickDriver.ticks_at_rate(memory.continuous_sighting_ticks))
	_row_numbers.append(pawn.team)
	# Forgetting in C++ unless someone listens for what's forgotten (AIMemory.forget_old names the entities, which needs GDScript).
	_row_forget.append(0 if memory.entity_forgotten.has_connections() else 1)
