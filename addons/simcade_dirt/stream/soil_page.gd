extends RefCounted

# One page can cover the old pad or a padded streaming tile. The shared
# rasterizer receives precisely the pressure and metrical segments sent to RD.
var height := PackedFloat32Array()
var density := PackedFloat32Array()
var touched := PackedFloat32Array()
var size: int
var pitch: float
var origin: Vector2

func _init(side: int, step_m: float, corner: Vector2, bytes: PackedByteArray = PackedByteArray()) -> void:
	size = side
	pitch = step_m
	origin = corner
	var n := size * size
	if bytes.is_empty():
		height.resize(n)
		density.resize(n)
		touched.resize(n)
		clear()
	else:
		height = bytes.slice(0, n * 4).to_float32_array()
		density = bytes.slice(n * 4, n * 8).to_float32_array()
		touched = bytes.slice(n * 8).to_float32_array()

func clear() -> void:
	height.fill(0.0)
	density.fill(0.0)
	touched.fill(-1.0)

func snapshot() -> PackedByteArray:
	var bytes := height.to_byte_array()
	bytes.append_array(density.to_byte_array())
	bytes.append_array(touched.to_byte_array())
	return bytes

func sample(p: Vector2, packing: bool) -> float:
	var grid := density if packing else height
	var uv := ((p - origin) / pitch - Vector2.ONE * 0.5).clampf(0.0, size - 1.001)
	var x := int(uv.x)
	var z := int(uv.y)
	var k := z * size + x
	return lerpf(lerpf(grid[k], grid[k + 1], uv.x - x),
			lerpf(grid[k + size], grid[k + size + 1], uv.x - x), uv.y - z)

func raster(a: Vector2, p: Vector2, raw: float, spin: float, bank: float, load_ratio: float, now_s: float) -> void:
	var margin := Vector2.ONE * 0.28
	var low := Vector2i(((a.min(p) - origin - margin) / pitch).floor()).clampi(0, size)
	var high := Vector2i(((a.max(p) - origin + margin) / pitch).ceil()).clampi(0, size)
	var ab := p - a
	var inv := 1.0 / maxf(1e-9, ab.length_squared())
	var right := Vector2(-ab.y, ab.x).normalized()
	# The swept footprint integrates to 0.059 + 0.151 m along its centre.
	# Share one pass between overlapping strokes, including the full tread
	# after the lightly loaded leading edge. A stopped tyre only seats once.
	var travel := ab.length()
	var fraction := travel / (0.210 + travel)
	var squeeze := clampf(0.31 * load_ratio - 0.095 * spin, 0.04, 0.52)
	for row in range(low.y, high.y):
		var z := (row + 0.5) * pitch + origin.y
		for col in range(low.x, high.x):
			var delta := Vector2((col + 0.5) * pitch + origin.x, z) - a
			var off := delta - ab * clampf(delta.dot(ab) * inv, 0.0, 1.0)
			var d := off.length()
			if d >= 0.271:
				continue
			var k := row * size + col
			var h := height[k]
			if d < 0.151:
				var floor_weight := 1.0 - smoothstep(0.059, 0.151, d)
				var next := minf(h, -raw * floor_weight)
				var fresh := now_s - touched[k] > 0.12
				if fresh and h < -0.008:
					next = minf(next, maxf(-0.081, h * 1.045))
				var share := 1.0 if fresh and travel < 0.005 else fraction
				density[k] += (1.0 - density[k]) * squeeze * floor_weight * share
				height[k] = next
				touched[k] = now_s
			elif h >= 0.0:
				var side := bank * clampf(off.dot(right) / 0.14, -1.0, 1.0)
				var rim := 1.0 - smoothstep(0.0, 0.068, absf(d - 0.190 - 0.012 * side))
				height[k] = maxf(h, raw * (0.44 + 0.14 * side) * rim)
