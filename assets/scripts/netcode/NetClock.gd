# Written by Claude (claude-opus-5-5), 2026-11-04. History: netcode/CHANGELOG.md.
## A client's estimate of the server's clock (netcode spec section 4).
##
## The client feeds it pongs ([method add_sample]); it estimates the server's tick from the fastest recent ping and the round trip from
## the average. It also feeds it each new snapshot's tick ([method add_snapshot_tick]), which measures how fast the server's ticks
## really go ([method get_pace]). Times are microseconds; the tick length is the match's.
## Design: netcode spec 4.
class_name NetClock
extends RefCounted

## How many recent pings count (about 4 s at the usual ping rate).
const MAX_SAMPLES := 16
## The shortest span of pongs the server's pace is measured over; shorter, it counts as on time.
const PACE_MIN_SPAN_USEC := 1000000
## The slowest pace believed: below it the server is all but stopped (a breakpoint, a long load), and the client waits on resyncs.
const PACE_SLOWEST := 0.1
## Paces this close to 1 count as 1, so ping noise doesn't nudge a server keeping real time.
const PACE_ON_TIME := 0.97
## The span the pace is measured over when the pongs reach back that far: the newest this long, so one server hitch stops counting
## once it's this old, rather than for every remembered pong (about 4 s).
const PACE_SPAN_USEC := 2000000
## A pong whose round trip is more than this many times the fastest's (plus 20 ms) isn't used for the pace: a server hitch or a lag
## spike delays it, and its tick says little about the server's pace.
const PACE_RTT_FACTOR := 1.5
## The span the pace is measured over from snapshots: the newest snapshot's tick against the oldest's within it. Shorter than the
## pongs', as snapshots come every tick or few.
const SNAPSHOT_PACE_SPAN_USEC := 1000000

var _samples: Array[Dictionary] = [] # {rtt: usec, server_tick_at_receive: float, received: usec}
var _snapshot_ticks := PackedInt64Array() # each new snapshot's tick, and when it was read: the newest SNAPSHOT_PACE_SPAN_USEC or so
var _snapshot_usecs := PackedInt64Array()


## Forgets everything, for a new connection.
func reset() -> void:
	_samples.clear()
	_snapshot_ticks.clear()
	_snapshot_usecs.clear()


## Records a new snapshot's tick (the first part read of a newer tick) and when it was read (microseconds), for [method get_pace].
func add_snapshot_tick(tick: int, received_usec: int) -> void:
	_snapshot_ticks.append(tick)
	_snapshot_usecs.append(received_usec)
	# Kept a little past the span, so there's always one about the span old to measure from.
	var keep_from := 0
	while keep_from < _snapshot_usecs.size() - 2 and received_usec - _snapshot_usecs[keep_from + 1] >= SNAPSHOT_PACE_SPAN_USEC:
		keep_from += 1
	if keep_from > 0:
		_snapshot_ticks = _snapshot_ticks.slice(keep_from)
		_snapshot_usecs = _snapshot_usecs.slice(keep_from)


## Records a pong: when the ping was sent and the pong received (microseconds), the server tick it carried, and the length of a tick.
func add_sample(sent_usec: int, received_usec: int, server_tick: int, tick_usec: float) -> void:
	var rtt := maxi(received_usec - sent_usec, 0)
	_samples.append({
		"rtt": rtt,
		"server_tick_at_receive": server_tick + (rtt * 0.5) / tick_usec,
		"received": received_usec,
	})
	if _samples.size() > MAX_SAMPLES:
		_samples.pop_front()


## How many pongs are being remembered, up to [constant MAX_SAMPLES].
func get_sample_count() -> int:
	return _samples.size()


## The average round trip in microseconds. 0 before any sample.
func get_rtt_usec() -> float:
	if _samples.is_empty():
		return 0.0
	var total := 0
	for sample: Dictionary in _samples:
		total += sample["rtt"]
	return float(total) / _samples.size()


## Which tick the server is on right now, from the fastest recent ping, moving on at the server's measured pace ([method get_pace]).
## 0 before any sample.
func estimate_server_tick(now_usec: int, tick_usec: float) -> float:
	if _samples.is_empty():
		return 0.0
	# The fastest pong of the newest PACE_SPAN_USEC, the span the pace is measured over: an older one would be carried forward
	# across a stretch the pace doesn't describe (a hitch since), far enough to set off a resync.
	var newest: int = _samples[_samples.size() - 1]["received"]
	var best: Dictionary = {}
	for sample: Dictionary in _samples:
		if newest - int(sample["received"]) > PACE_SPAN_USEC:
			continue
		if best.is_empty() or sample["rtt"] < best["rtt"]:
			best = sample
	var since: int = now_usec - best["received"]
	return best["server_tick_at_receive"] + since / tick_usec * get_pace(tick_usec)


## How fast the server's ticks really go, against its tick rate: 1 keeping real time, 0.3 for an overloaded host managing 18 of 60.
## From the snapshots' ticks over about [constant SNAPSHOT_PACE_SPAN_USEC] once they span half of it, within [constant PACE_SLOWEST]
## and 1. Before that (joining, or no snapshots coming), between pongs with a quick round trip (within [constant PACE_RTT_FACTOR] of
## the fastest): from the newest back about [constant PACE_SPAN_USEC] (at least [constant PACE_MIN_SPAN_USEC], else 1).
## [br]Pongs alone missed an overloaded server: its replies wait for its slow frames, so few round trips count as quick, and a
## 50-client server running 30 ticks a second read as 0.85-1.0. The client ran ahead and resynced 4-5 times in its first seconds.
func get_pace(tick_usec: float) -> float:
	var from_snapshots := _snapshot_pace(tick_usec)
	if from_snapshots >= 0.0:
		return 1.0 if from_snapshots >= PACE_ON_TIME else clampf(from_snapshots, PACE_SLOWEST, 1.0)
	if _samples.size() < 2:
		return 1.0
	var quick_rtt := get_lowest_rtt_usec() * PACE_RTT_FACTOR + 20000.0
	var last: Dictionary = {}
	for i in range(_samples.size() - 1, -1, -1):
		if float(_samples[i]["rtt"]) <= quick_rtt:
			last = _samples[i]
			break
	var first: Dictionary = {}
	for sample: Dictionary in _samples: # oldest first: the newest quick one at least PACE_SPAN_USEC older, else the oldest quick one
		if float(sample["rtt"]) > quick_rtt or last.is_empty():
			continue
		var age: int = last["received"] - sample["received"]
		if age >= PACE_SPAN_USEC or first.is_empty():
			first = sample
	if first.is_empty():
		return 1.0
	var span: int = last["received"] - first["received"]
	if span < PACE_MIN_SPAN_USEC:
		return 1.0
	var pace: float = (last["server_tick_at_receive"] - first["server_tick_at_receive"]) * tick_usec / span
	return 1.0 if pace >= PACE_ON_TIME else clampf(pace, PACE_SLOWEST, 1.0)


# The pace from the snapshots' ticks ([method add_snapshot_tick]), or -1 while they span less than half of SNAPSHOT_PACE_SPAN_USEC.
func _snapshot_pace(tick_usec: float) -> float:
	if _snapshot_usecs.size() < 2:
		return -1.0
	var span := _snapshot_usecs[_snapshot_usecs.size() - 1] - _snapshot_usecs[0]
	if span < SNAPSHOT_PACE_SPAN_USEC / 2:
		return -1.0
	return (_snapshot_ticks[_snapshot_ticks.size() - 1] - _snapshot_ticks[0]) * tick_usec / span


## The fastest recent round trip in microseconds, which a lag spike doesn't inflate. 0 before any sample.
func get_lowest_rtt_usec() -> float:
	if _samples.is_empty():
		return 0.0
	var lowest: int = _samples[0]["rtt"]
	for sample: Dictionary in _samples:
		lowest = mini(lowest, sample["rtt"])
	return float(lowest)


## How many ticks ahead of the server a client should run: half the round trip plus [code]margin_ticks[/code].
## [br][code]from_lowest[/code] uses the fastest ping instead of the average, since time dilation adds whatever more is needed.
func get_lead_ticks(tick_usec: float, margin_ticks: int, from_lowest: bool = false) -> int:
	var rtt := get_lowest_rtt_usec() if from_lowest else get_rtt_usec()
	return ceili(rtt * 0.5 / tick_usec * get_pace(tick_usec)) + margin_ticks # half a round trip of the server's real ticks
