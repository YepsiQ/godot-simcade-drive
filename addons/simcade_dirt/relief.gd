extends RefCounted

# DirtLab 08A dry base, sampled once on the test lane without persistent ruts.
const RELIEF_RANGE := 0.16
var _noise := FastNoiseLite.new()

func _init() -> void:
	_noise.seed = 41129
	_noise.frequency = 1.0
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE

func height(x: float, z: float) -> float:
	var broad := _noise.get_noise_2d(x * 0.115 + 2.1, z * 0.115 - 4.7)
	var patch := _noise.get_noise_2d(x * 0.48 + 7.2, z * 0.34 + broad * 0.25)
	var loam := _noise.get_noise_2d(x * 0.225 - 9.3, z * 0.29 + 6.2)
	var lane := 1.0 - smoothstep(4.65, 7.15, absf(x) + 1.07 * patch + 0.77 * loam)
	return _relief(x, z, absf(x), lane, broad, loam, patch) * RELIEF_RANGE * 1.75

# Relative to the undisturbed road. No cell coordinates, stamps or time here.
func _relief(x: float, z: float, distance: float, lane: float, broad: float, loam: float, patch: float) -> float:
	# Long rises carry shorter, skewed hollows. Break up the hollows with
	# patches of deposited earth rather than spreading grit over every crest.
	var swell := _noise.get_noise_2d(0.143 * x + 0.31 * broad - 21.6, 0.169 * z + 0.22 * loam + 12.7)
	var hollow := _noise.get_noise_2d(0.31 * x - 0.27 * swell + 4.3, 0.26 * z + 0.32 * broad - 18.2)
	var y := 0.053 * broad + 0.038 * swell + 0.019 * loam
	y += 0.015 * patch * (1.0 - 0.38 * lane) + 0.012 * hollow
	y -= 0.022 * smoothstep(0.22, 0.75, -hollow) * (0.85 - 0.4 * patch)
	y += 0.016 * smoothstep(0.26, 0.72, patch + 0.24 * loam)
	# A broken crown and broad wheel paths from earlier traffic. The paths
	# wander, widen and disappear independently of the live tyre imprints.
	var path := absf(distance - (0.97 + 0.26 * loam + 0.16 * swell))
	var wear := smoothstep(-0.54, 0.36, 0.65 * swell - 0.47 * loam + 0.27 * patch)
	y += lane * (0.013 * (1.0 - smoothstep(0.0, 3.6, distance)) - 0.005)
	y -= 0.025 * wear * (1.0 - smoothstep(0.04, 0.89 + 0.18 * broad, path))
	# Round off the largest excursions without creating flat clipped plateaus.
	return 0.5 * tanh(2.0 * y / RELIEF_RANGE)
