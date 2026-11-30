extends RefCounted

const RATE := 240.0
const BUDGET := 32768
const NONE := -9223372036854775807

var tracks: Array = []
var rate := RATE
var columns := 4
var rows := 1
var image: Image
var texture: ImageTexture
var written := 0
var _held := PackedInt64Array()
var _revision := -1


func setup(track_list: Array, span: float) -> void:
	tracks = track_list.duplicate()
	rows = maxi(tracks.size(), 1)
	var need := int(ceil(maxf(span, 0.0) * RATE)) + 4
	var cap := maxi(16, BUDGET / rows)
	columns = mini(need, cap)
	rate = RATE if need <= cap else float(columns - 4) / maxf(span, 0.0001)
	image = Image.create_empty(columns, rows, false, Image.FORMAT_RGBAF)
	texture = ImageTexture.create_from_image(image)
	texture.set_meta("mvfx_image", image)
	_held.resize(columns)
	_held.fill(NONE)
	_revision = -1


func column(k: int) -> int:
	return posmod(k, columns)


func update(anchors, lo: float, hi: float) -> bool:
	written = 0
	var k1 := floori(hi * rate) + 1
	var k0 := mini(floori(lo * rate) - 1, k1)
	if k1 - k0 + 1 > columns:
		k0 = k1 - columns + 1
	var rev: int = anchors.revision()
	if rev != _revision:
		_held.fill(NONE)
		_revision = rev
	var settled := INF
	for track in tracks:
		settled = minf(settled, anchors.settled_until(track))
	for k in range(k0, k1 + 1):
		var col := column(k)
		var t := float(k) / rate
		if _held[col] == k and t <= settled:
			continue
		for r in tracks.size():
			var p: Vector4 = anchors.raw_point(tracks[r], t)
			image.set_pixel(col, r, Color(p.x, p.y, p.z, p.w))
		_held[col] = k
		written += 1
	if written > 0:
		texture.update(image)
	return written > 0


func texel(k: int, r: int) -> Vector4:
	var c := image.get_pixel(column(k), r)
	return Vector4(c.r, c.g, c.b, c.a)


func holds(k: int) -> bool:
	return _held[column(k)] == k
