extends RefCounted

# Four silhouettes per family, four extra families in 05B. Each stroke is a pair
# of (x, y, radius) triples. Positive X points along the ejection direction.
const TILE := 128
const SIZE := 4 * TILE
const SHAPES := [
	# Heavy impacts: toothed crown, joined masses, broken crescent, broad fan.
	[49,64,23,77,60,26, 55,51,12,39,24,2, 80,53,15,101,30,3,
	 65,73,16,84,101,4, 57,74,12,31,92,3, 45,64,11,13,58,2, 78,57,11,111,66,4],
	[42,53,19,54,61,20, 65,67,13,83,78,22, 44,55,9,23,31,4,
	 79,67,8,98,46,6, 70,81,7,40,100,2, 81,80,11,97,98,2, 42,61,9,19,74,3],
	[48,43,16,73,36,14, 68,34,12,101,55,4, 50,42,13,36,65,18,
	 39,72,16,69,89,17, 65,89,15,103,75,3, 54,84,8,26,102,2, 62,74,8,78,63,3],
	[26,66,10,76,62,23, 40,63,12,86,35,12, 67,50,11,102,21,2,
	 55,74,12,96,95,9, 84,71,11,110,76,3, 62,54,10,108,42,3, 49,66,9,82,105,2],
	# Droplet clusters: dense core, two islands, diagonal chain, halo.
	[43,55,10,54,57,12, 61,73,9,66,79,10, 76,48,8,80,47,7, 85,65,6,91,65,5,
	 32,79,7,38,76,6, 56,32,6,62,33,4, 77,98,5,86,100,2, 23,45,4,25,44,4],
	[24,40,5,38,43,11, 46,57,7,53,57,6, 28,62,5,29,66,4, 53,23,5,60,22,3,
	 75,74,7,86,79,13, 88,57,4,98,55,7, 61,98,8,67,96,6, 101,95,3,108,98,4],
	[19,91,4,24,92,6, 39,83,8,46,79,9, 60,68,11,66,65,12, 81,55,6,87,50,8,
	 93,35,4,104,32,5, 41,59,4,45,58,4, 71,89,3,78,88,5, 64,39,3,71,36,2],
	[46,68,3,73,57,14, 83,89,8,89,90,5, 56,31,6,63,30,5, 30,50,8,34,50,7,
	 40,90,6,50,94,5, 92,42,5,99,46,6, 97,69,4,109,72,2, 14,75,3,22,77,4],
	# Drawn-out impacts: spear, fork, hooked ribbon, three trailing fingers.
	[14,71,2,67,61,9, 64,61,9,94,62,15, 74,55,6,48,41,2,
	 83,72,5,60,81,1, 99,60,7,115,55,2],
	[14,57,3,56,63,10, 48,63,10,89,40,11, 83,42,9,108,30,2,
	 55,66,8,99,81,12, 72,70,5,101,99,2, 24,77,2,48,70,4],
	[13,84,2,51,79,5, 47,80,5,78,66,10, 74,68,9,93,43,13,
	 87,39,8,63,30,3, 93,46,8,111,60,2, 48,65,2,69,56,4],
	[17,36,2,80,49,8, 10,62,1,103,65,11, 34,91,2,87,80,7,
	 80,51,6,96,62,7, 95,69,7,106,86,3, 64,71,4,79,76,5],
	# Scattered spray: starburst, oblique comb, torn fan, off-centre arc.
	[43,60,6,63,66,13, 61,62,6,80,20,2, 52,64,6,29,35,2,
	 70,67,7,108,48,3, 64,72,8,92,103,2, 51,71,5,21,94,1, 66,80,5,64,109,3],
	[21,67,4,39,59,9, 35,58,6,85,24,2, 43,70,5,101,40,4,
	 51,77,7,75,66,9, 90,62,4,107,54,1, 64,96,5,103,79,2, 80,101,3,97,94,1],
	[16,64,3,47,60,9, 49,54,7,74,31,4, 86,22,4,98,17,2,
	 54,64,7,79,62,10, 86,58,5,111,49,2, 51,71,8,68,83,7, 80,91,6,94,105,3],
	[29,86,5,35,70,7, 34,60,7,51,42,9, 65,34,6,76,29,7,
	 88,32,4,104,42,1, 49,69,3,62,59,7, 78,55,4,90,59,5, 49,103,3,74,80,7],
	# 05B. Single, heavy, cohesive impacts with a high centre of mass.
	[45,70,28,72,57,34, 58,45,21,38,23,8, 77,74,19,91,90,14, 52,80,16,37,105,4],
	[19,57,6,76,69,34, 67,59,25,93,35,12, 55,75,15,44,94,9, 85,80,18,108,84,3],
	[42,44,22,69,71,31, 53,73,22,46,89,18, 73,48,16,99,50,13, 75,76,13,92,99,5],
	[32,66,17,83,66,28, 65,74,22,84,96,6, 52,57,20,71,37,18, 26,58,12,19,44,4],
	# Ropes and curling runnels with contrasting widths.
	[10,51,1,58,65,9, 56,65,9,93,73,20, 85,62,6,104,40,2, 34,44,2,81,55,6],
	[12,93,4,52,86,9, 49,86,10,84,58,16, 90,49,10,75,24,3, 68,64,7,44,59,1],
	[12,78,3,44,58,6, 43,58,6,78,63,14, 78,63,14,104,43,8, 61,73,6,97,88,3],
	[13,63,3,61,61,14, 60,62,12,96,40,11, 59,64,9,105,83,13, 51,78,5,87,98,2],
	# Broad, asymmetric fans with contiguous roots.
	[20,62,7,57,62,19, 43,55,10,88,24,7, 51,58,12,102,47,10,
	 52,65,9,94,73,14, 45,70,10,79,103,6, 84,76,8,109,93,2],
	[30,85,15,70,62,25, 34,77,11,58,23,7, 55,55,16,87,25,13,
	 58,62,14,108,47,5, 72,71,13,104,81,7, 57,80,8,83,103,4],
	[21,61,5,48,64,16, 47,63,12,74,33,18, 51,65,15,88,65,16,
	 44,73,10,71,99,13, 72,86,9,103,92,3, 74,49,6,109,39,2],
	[22,48,10,55,55,20, 35,54,11,69,96,15, 53,60,14,98,79,11,
	 45,46,11,95,32,8, 76,57,8,109,53,4, 58,74,9,49,100,3],
	# Broken slabs: a leading clod with fragments torn off the trailing edge.
	[63,42,22,91,65,18, 59,57,19,67,88,19, 22,78,10,32,73,7,
	 20,49,5,41,44,7, 79,100,8,97,100,3],
	[49,60,16,83,49,24, 62,77,22,100,79,9, 15,33,4,36,49,7,
	 24,72,6,32,73,4, 37,95,9,56,104,3],
	[40,41,20,56,60,15, 68,82,21,87,75,20, 78,32,10,96,44,6,
	 16,79,4,35,89,12, 84,96,5,109,97,3],
	[27,74,12,66,78,24, 65,72,18,83,46,21, 95,74,8,109,91,4,
	 18,43,6,41,32,9, 62,36,5,54,20,2],
]

var _data := PackedByteArray()
var _noise := FastNoiseLite.new()

func build(extended: bool = false) -> ImageTexture:
	var height := SIZE * 2 if extended else SIZE
	_data.resize(SIZE * height)
	_noise.seed = 46841
	_noise.frequency = 0.118
	_noise.fractal_octaves = 3
	var rng := RandomNumberGenerator.new()
	rng.seed = 751927
	for tile in range(SHAPES.size() if extended else 16):
		var origin := Vector2i(tile % 4, tile >> 2) * TILE
		var strokes: Array = SHAPES[tile]
		for k in range(0, strokes.size(), 6):
			_stroke(origin, Vector2(strokes[k], strokes[k+1]), strokes[k+2],
					Vector2(strokes[k+3], strokes[k+4]), strokes[k+5])
		# Satellite beads follow an authored stroke rather than filling empty space.
		var count: int = [15, 30, 12, 24, 2, 5, 10, 7][tile >> 2]
		for j in count:
			var k := 6 * rng.randi_range(0, floori(strokes.size() / 6.0) - 1)
			var anchor := Vector2(strokes[k+3], strokes[k+4])
			var p := anchor + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(9.0, 32.0)
			var r := rng.randf_range(1.1, 4.2)
			_stroke(origin, p - Vector2(rng.randf_range(0.0, 5.0), 0.0), 0.44 * r, p, r)
	var image := Image.create_from_data(SIZE, height, false, Image.FORMAT_R8, _data)
	return ImageTexture.create_from_image(image)

func _stroke(origin: Vector2i, a: Vector2, r0: float, b: Vector2, r1: float) -> void:
	var reach := Vector2.ONE * (maxf(r0, r1) * 1.34 + 1.5)
	var low := Vector2i((a.min(b) - reach).floor()).clampi(5, TILE - 5)
	var high := Vector2i((a.max(b) + reach).ceil()).clampi(5, TILE - 5)
	var axis := b - a
	var projection := axis / maxf(0.001, axis.length_squared())
	for y in range(low.y, high.y):
		for x in range(low.x, high.x):
			var offset := Vector2(x + 0.5, y + 0.5) - a
			var t := clampf(offset.dot(projection), 0.0, 1.0)
			var r := lerpf(r0, r1, t)
			var d := (offset - axis * t).length()
			if d > 1.34 * r + 1.0:
				continue
			var rough := _noise.get_noise_2d(origin.x + x, origin.y + y)
			var edge := r * (1.0 + 0.35 * rough)
			var alpha := 1.0 - smoothstep(0.62 * edge - 0.45, edge + 0.65, d)
			alpha *= smoothstep(5.0, 10.0, minf(minf(x, y), TILE - 1 - maxf(x, y)))
			var index := (origin.y + y) * SIZE + origin.x + x
			_data[index] = maxi(_data[index], roundi(alpha * 255.0))
