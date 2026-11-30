extends RefCounted

const MASK := 0xffffffff


static func rand01(a: int, b: int, c: int) -> float:
	var h := ((a * 73856093) ^ (b * 19349663) ^ (c * 83492791)) & MASK
	h ^= h >> 16
	h = (h * 0x7feb352d) & MASK
	h ^= h >> 15
	h = (h * 0x846ca68b) & MASK
	h ^= h >> 16
	return float(h) / 4294967296.0


static func noise1(x: float, seed: int, channel: int = 0) -> float:
	var i := floori(x)
	var f := x - float(i)
	var w := f * f * (3.0 - 2.0 * f)
	return lerpf(rand01(seed, i, channel), rand01(seed, i + 1, channel), w)
