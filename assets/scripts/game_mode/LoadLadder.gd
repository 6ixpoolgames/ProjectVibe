# Written by Claude (claude-opus-5-5), 2026-11-29 (the rule moved here from TickDriver, where it was built 2026-11-15). History: game_mode/CHANGELOG.md.
## The load ladder's rule: how often every AI pawn may run (TickDriver.load_step: 1, 2 or 4), from how loaded the ticks are.
##
## A designer resource the [SignificanceManager] owns and hands to the tick driver ([member TickDriverSingleton.load_ladder]); the driver
## measures each tick's cost and applies the step this works out. It steps up after [member raise_after_ticks] ticks over
## [member raise_above], and down after [member lower_after_ticks] ticks with the lower step predicted to fit, using what stepping up
## saved last time; after a long comfortable spell it tries the lower step anyway, waiting longer after each try that fails. Without a
## significance manager the driver stays at step 1. Design: pawn spec 8.21; docs/pawn/ENTITIES_PROPOSAL.md, "The significance
## manager"; the README's load ladder section.
class_name LoadLadder
extends Resource

## On, the step follows how loaded the ticks are. Off, it stays at 1.
@export var enabled := true
## The highest step it goes to: 1, 2 or 4.
@export_enum("1:1", "2:2", "4:4") var max_load_step := 4
## The share of a tick's budget above which it steps up, after [member raise_after_ticks] in a row.
@export_range(0.1, 2.0, 0.05) var raise_above := 0.85
## Ticks in a row over [member raise_above] before it steps up, at 60 a second. 30: half a second.
@export_range(1, 600, 1) var raise_after_ticks := 30
## The share of a tick's budget below which it steps down, after [member lower_after_ticks] in a row. It also steps down when it
## predicts the lower step fits ([member step_down_headroom]), as much of a tick doesn't shrink with the AI's step.
@export_range(0.0, 1.0, 0.05) var lower_below := 0.4
## It also steps down when the load predicted for the lower step is under [member raise_above] minus this. Predicted: the load now plus
## what stepping up saved last time; with no measurement yet, twice the load.
@export_range(0.0, 1.0, 0.05) var step_down_headroom := 0.15
## Ticks after a step up before the load is measured to work out what it saved, at 60 a second. About three times what the average
## takes to settle.
@export_range(1, 600, 1) var saving_measured_after_ticks := 30
## A measured saving under this share of the budget counts as not measured (the load likely rose for another reason), so stepping down
## assumes the load doubles; this stops the ladder bouncing.
@export_range(0.0, 1.0, 0.01) var smallest_believable_saving := 0.05
## Ticks in a row under [member lower_below] (or with the lower step predicted to fit) before it steps down, at 60 a second. 180: three
## seconds.
@export_range(1, 3600, 1) var lower_after_ticks := 180
## After this many ticks comfortably loaded (under [member raise_above] less [member step_down_headroom]), at 60 a second, it tries the
## lower step even if its prediction says no; a failed try doubles the wait, up to [member probe_wait_max_ticks]. 0: never.
@export_range(0, 36000, 1, "or_greater") var probe_after_ticks := 600
## The longest wait between tries of the lower step, at 60 a second.
@export_range(1, 72000, 1, "or_greater") var probe_wait_max_ticks := 9600

const SLOW_AVERAGE_WEIGHT := 0.01

# The prediction: step -> budget share that stepping up to it saved, measured once the average settled; then the step being measured.
var _saving_at := {}
var _measuring_step := 0
var _load_before_raise := 0.0
var _measure_ticks_left := 0
var _over_ticks := 0
var _under_ticks := 0
var _comfortable_ticks := 0 # ticks in a row comfortably loaded at a step above 1, towards trying the lower step
var _probe_wait := -1 # comfortable ticks a try waits for now; -1: probe_after_ticks
# Its own clock: ticks it has measured. Deadlines count on it rather than on the tick, which doesn't move during a rollback or in a
# driver that isn't running.
var _ladder_tick := 0
var _probe_until := -1 # a step up before this ladder tick means the last try of the lower step failed; -1: no try pending
var _slow_load_average := 0.0 # the load average's slower twin, over about 2 s, for judging when to try the lower step


## The step for the next tick, from this tick's share of its budget, the driver's smoothed load and the step now. driver: for its tick
## rate ([method TickDriverSingleton.ticks_at_rate]).
func next_step(share: float, load_average: float, step: int, driver: Node) -> int:
	if not enabled:
		return 1
	# The prediction: once the average has settled after a step up, note what that step saved.
	if _measure_ticks_left > 0:
		_measure_ticks_left -= 1
		if _measure_ticks_left == 0 and step == _measuring_step:
			var saving := _load_before_raise - load_average
			if saving >= smallest_believable_saving:
				_saving_at[_measuring_step] = saving
			else:
				_saving_at.erase(_measuring_step) # not believable; assume the load doubles
	_ladder_tick += 1
	_over_ticks = _over_ticks + 1 if load_average > raise_above else 0
	_under_ticks = _under_ticks + 1 if _lower_step_fits(load_average, step) else 0
	# Judged on the slow average: respawns and other hitches every few seconds would break a run of comfortable ticks on the fast one.
	_slow_load_average = lerpf(_slow_load_average, share, SLOW_AVERAGE_WEIGHT)
	var comfortable := step > 1 and _slow_load_average < raise_above - step_down_headroom
	_comfortable_ticks = _comfortable_ticks + 1 if comfortable else 0
	var base_wait: int = driver.ticks_at_rate(probe_after_ticks)
	if _probe_wait < 0:
		_probe_wait = base_wait
	# A try of the lower step that held for its whole window worked: the next waits only the base time again.
	if _probe_until >= 0 and _ladder_tick >= _probe_until:
		_probe_until = -1
		_probe_wait = base_wait
	if _over_ticks >= driver.ticks_at_rate(raise_after_ticks) and step < max_load_step:
		if _probe_until >= 0: # stepping up right after trying the lower step: it didn't fit, so wait longer before the next try
			_probe_wait = mini(_probe_wait * 2, driver.ticks_at_rate(probe_wait_max_ticks))
			_probe_until = -1
		_over_ticks = 0
		_under_ticks = 0
		_comfortable_ticks = 0
		_load_before_raise = load_average
		var raised := _allowed(step * 2)
		_measuring_step = raised
		_measure_ticks_left = driver.ticks_at_rate(saving_measured_after_ticks)
		return raised
	if _under_ticks >= driver.ticks_at_rate(lower_after_ticks) and step > 1:
		_under_ticks = 0
		_comfortable_ticks = 0
		return _allowed(step >> 1)
	if base_wait > 0 and _comfortable_ticks >= _probe_wait:
		# The prediction says no, but the load has been comfortable for a long while: try the lower step. Its saving is forgotten, since
		# it no longer explains the load; if the step has to go up again, that step up measures a fresh one.
		_saving_at.erase(step)
		_under_ticks = 0
		_comfortable_ticks = 0
		_probe_until = _ladder_tick + base_wait
		return _allowed(step >> 1)
	return step


# True if the next step down looks safe now: load under lower_below, or the predicted load for the lower step (load now plus what this
# step saved, or twice the load if unknown) under raise_above less step_down_headroom.
func _lower_step_fits(load_average: float, step: int) -> bool:
	if step <= 1:
		return false
	if load_average < lower_below:
		return true
	var predicted: float = load_average + float(_saving_at.get(step, load_average))
	return predicted < raise_above - step_down_headroom


static func _allowed(wanted: int) -> int:
	return 4 if wanted >= 4 else (2 if wanted >= 2 else 1)
