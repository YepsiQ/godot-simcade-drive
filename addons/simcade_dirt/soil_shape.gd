extends RefCounted

const Telemetry = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
const Field = preload("res://addons/simcade_dirt/heightfield.gd")
const GRID := 512
const HEIGHT_RANGE := 0.10 # signed relief encoded across ten centimetres
const RELIEF_RANGE := 0.16 # peak-to-peak metres at the 08A 100% setting
const RELIEF_LIMIT := 300
const MAX_RELIEF_M := RELIEF_RANGE * RELIEF_LIMIT * 0.005
# Pore saturation, surface film, cut response, rim response. The stored track
# stays in metres, so all three settings can be compared on the same drive.
const PRESETS := [
	Vector4(0.03, 0.00, 0.30, 0.19),
	Vector4(0.79, 0.48, 0.98, 0.66),
	Vector4(1.00, 0.83, 1.82, 1.08),
]

var _noise := FastNoiseLite.new()
var preset := 1
var width_m := Field.WIDTH_M
var network := false
var natural_relief := false
var relief_pct := 175
var height_range := HEIGHT_RANGE
var _baked: Image

func _init() -> void:
	_noise.seed = 41129
	_noise.frequency = 1.0
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_type = FastNoiseLite.FRACTAL_NONE

func exit_coordinate(z: float) -> float:
	return absf(z + 36.0) - 36.0 if network else z

func avenue(z: float) -> float:
	var offset := z - 21.0
	return smoothstep(15.0, 88.0, absf(offset)) * (13.0 * sin(offset * 0.031) + 6.0 * sin(offset * 0.059))

func crossing(x: float) -> float:
	return -57.0 + 13.0 * sin(x * 0.024) + 3.6 * sin(x * 0.061)

# Two through roads connected at both ends by a rounded perimeter circuit.
func road_distance(x: float, z: float) -> float:
	var through := maxf(absf(x - avenue(z)), absf(z) - 161.0)
	var crossroad := maxf(absf(z - crossing(x)), absf(x) - 171.0)
	var q := Vector2(absf(x) - 104.0, absf(z) - 94.0)
	var ring := q.max(Vector2.ZERO).length() + minf(maxf(q.x, q.y), 0.0) - 67.0
	return minf(minf(through, crossroad), absf(ring + 3.3 * sin(0.045 * x + 0.024 * z)))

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

func _sample(x: float, z: float) -> Color:
	# A compacted, meandering passage with broken margins. No pre-painted tracks.
	var broad := _noise.get_noise_2d(x * 0.115 + 2.1, z * 0.115 - 4.7)
	var patch := _noise.get_noise_2d(x * 0.48 + 7.2, z * 0.34 + broad * 0.25)
	var clump := _noise.get_noise_2d(x * 1.29 - 3.6, z * 1.46 + 4.2)
	var loam := _noise.get_noise_2d(x * 0.225 - 9.3, z * 0.29 + 6.2)
	var middle := 2.35 * sin(z * 0.161) + 1.2 * sin(0.064 * z + 1.1)
	var lane := 1.0 - smoothstep(1.3, 3.9, absf(x - middle) + 0.83 * patch + 0.62 * loam)
	var distance := 0.0
	if network:
		distance = road_distance(x, z)
		lane = 1.0 - smoothstep(4.65, 7.15, distance + 1.07 * patch + 0.77 * loam)
	var firm := clampf(0.34 + 0.45 * lane + 0.31 * loam + 0.20 * patch, 0.0, 1.0)
	var height := 0.031 * broad + 0.022 * patch + 0.013 * clump * (1.0 - 0.68 * firm)
	height = clampf(height - 0.009 * lane, -0.046, 0.046)
	var moisture := clampf(0.48 - 7.8 * height + 0.21 * loam - 0.13 * clump, 0.0, 1.0)
	var elevation := _relief(x, z, distance, lane, broad, loam, patch) if natural_relief else height / HEIGHT_RANGE
	return Color(0.5 + elevation, firm, moisture, lane if network else 0.5 + 0.5 * loam)

func surface(p: Vector2) -> Color:
	if _baked:
		# Match the shader's bilinear base height at any world position.
		var size := _baked.get_width()
		var uv := ((p / width_m + Vector2.ONE * 0.5) * size - Vector2.ONE * 0.5).clampf(0.0, size - 1.001)
		var x := int(uv.x)
		var z := int(uv.y)
		var a := _baked.get_pixel(x, z).lerp(_baked.get_pixel(x + 1, z), uv.x - x)
		var b := _baked.get_pixel(x, z + 1).lerp(_baked.get_pixel(x + 1, z + 1), uv.x - x)
		return a.lerp(b, uv.y - z)
	# The same metre-space function that generated the GPU landform.
	return _sample(p.x, p.y)

func base_normal(p: Vector2) -> Vector3:
	# Same central differences and texel spacing as shaped_soil's land_slope.
	var pitch := width_m / _baked.get_width()
	var dx := Vector2(pitch, 0.0)
	var dz := Vector2(0.0, pitch)
	var sx := surface(p + dx).r - surface(p - dx).r
	var sz := surface(p + dz).r - surface(p - dz).r
	return Vector3(-sx * height_range, 2.0 * pitch, -sz * height_range).normalized()

func advance_relief(dt: float, material: ShaderMaterial) -> void:
	var target := RELIEF_RANGE * relief_pct * 0.01
	if height_range == target:
		return
	# Ease a live adjustment under the suspension. Never rescale saved depths.
	height_range = move_toward(height_range, target, RELIEF_RANGE * 1.5 * dt)
	material.set_shader_parameter(&"height_range", height_range)

func bind(material: ShaderMaterial) -> void:
	var size := 1280 if network else GRID
	var map := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var pitch := width_m / size
	for row in size:
		var z := (row + 0.5) * pitch - width_m * 0.5
		for column in size:
			map.set_pixel(column, row, _sample((column + 0.5) * pitch - width_m * 0.5, z))
	if network:
		_baked = map
		material.set_shader_parameter(&"network", true)
		material.set_shader_parameter(&"land_width", width_m)
	material.set_shader_parameter(&"landform", ImageTexture.create_from_image(map))
	if natural_relief:
		height_range = RELIEF_RANGE * relief_pct * 0.01
	material.set_shader_parameter(&"height_range", height_range)

# Follow local soil visually without modifying the Jolt body or reading the
# compute texture. The probes provide the same pressure inputs as the GPU.
func visual_offsets(data: Telemetry, depths: Vector4) -> Vector4:
	var result := Vector4.ZERO
	var scale: float = PRESETS[preset].z
	for i in 4:
		var wheel := data.wheels[i]
		if not wheel.grounded:
			continue
		var soil := _sample(wheel.point.x, wheel.point.z)
		var depth := depths[i] * scale * (1.14 - 0.26 * soil.g)
		result[i] = (soil.r - 0.5) * HEIGHT_RANGE - minf(0.158, depth)
	return result
