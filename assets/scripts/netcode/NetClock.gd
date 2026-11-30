# Written by Claude (claude-opus-5-5), 2026-11-04. History: netcode/CHANGELOG.md.
## A client's estimate of the server's clock (netcode spec section 4).
##
## The client feeds it pongs ([method add_sample]); it estimates the server's tick from the fastest recent ping and the round trip from
## the average. Times are microseconds; the tick length is the match's.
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

var _samples: Array[Dictionary] = [] # {rtt: usec, server_tick_at_receive: float, received: usec}


## Forgets everything, for a new connection.
func reset() -> void:
	_samples.clear()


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
	var best: Dictionary = _samples[0]
	for sample: Dictionary in _samples:
		if sample["rtt"] < best["rtt"]:
			best = sample
	var since: int = now_usec - best["received"]
	return best["server_tick_at_receive"] + since / tick_usec * get_pace(tick_usec)


## How fast the server's ticks really go, against its tick rate: 1 keeping real time, 0.3 for an overloaded host managing 18 of 60.
## Measured from the oldest and newest remembered pongs (at least [constant PACE_MIN_SPAN_USEC] apart, else 1), within
## [constant PACE_SLOWEST] and 1.
func get_pace(tick_usec: float) -> float:
	if _samples.size() < 2:
		return 1.0
	var first: Dictionary = _samples[0]
	var last: Dictionary = _samples[_samples.size() - 1]
	var span: int = last["received"] - first["received"]
	if span < PACE_MIN_SPAN_USEC:
		return 1.0
	var pace: float = (last["server_tick_at_receive"] - first["server_tick_at_receive"]) * tick_usec / span
	return 1.0 if pace >= PACE_ON_TIME else clampf(pace, PACE_SLOWEST, 1.0)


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
