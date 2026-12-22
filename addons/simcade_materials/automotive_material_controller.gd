class_name AutomotiveMaterialController
extends RefCounted
## Live Automotive Materials controller for SimcadeDrive vehicles.
##
## Works seamlessly on both standalone vehicles (using `standalone/paint.gdshader`)
## and DestructionLab-bound deformable vehicles (using `enamel.gdshader` + `laminate.gdshader`
## + `loom.gdshader` + rain water film). Changing paint finish, clearcoat, flakes,
## or rain film preserves all active 3D dent fields, paint scratches, and DirtLab mud coat.

const RainSystem = preload("rain.gd")
const ENAMEL = preload("enamel.gdshader")
const STANDALONE_PAINT = preload("standalone/paint.gdshader")
const DEFAULT_CFG := "res://addons/simcade_materials/default_profile.cfg"

## Curated production automotive finishes (clearcoat metallic, pearl flop, solid, matte).
const PRESETS := [
	{
		"id": "emerald_metallic",
		"name": "Emerald Metallic",
		"family": 1,
		"primary": Color("09b64c"),
		"secondary": Color("1f8c7a"),
		"base_rough": 0.25,
		"coat": 0.85,
		"coat_rough": 0.055,
		"metal": 0.74,
		"flakes": 0.45,
		"grain_mm": 1.15,
		"sparkle": 0.72,
		"flop": 0.76,
		"pearl": 0.35,
		"optical_depth": 1.05,
		"micro": 0.26,
		"peel": 0.24,
		"sharpness": 0.94,
		"fresnel": 1.0,
	},
	{
		"id": "crimson_pearl",
		"name": "Crimson Pearl",
		"family": 2,
		"primary": Color("b91832"),
		"secondary": Color("ff5c2a"),
		"base_rough": 0.22,
		"coat": 0.92,
		"coat_rough": 0.042,
		"metal": 0.68,
		"flakes": 0.52,
		"grain_mm": 1.05,
		"sparkle": 0.84,
		"flop": 0.88,
		"pearl": 0.78,
		"optical_depth": 1.35,
		"micro": 0.22,
		"peel": 0.20,
		"sharpness": 1.02,
		"fresnel": 1.04,
	},
	{
		"id": "midnight_sapphire",
		"name": "Midnight Sapphire",
		"family": 1,
		"primary": Color("1251d1"),
		"secondary": Color("32a9af"),
		"base_rough": 0.24,
		"coat": 0.88,
		"coat_rough": 0.050,
		"metal": 0.78,
		"flakes": 0.50,
		"grain_mm": 1.20,
		"sparkle": 0.80,
		"flop": 0.82,
		"pearl": 0.45,
		"optical_depth": 1.20,
		"micro": 0.25,
		"peel": 0.22,
		"sharpness": 0.98,
		"fresnel": 1.02,
	},
	{
		"id": "sunset_copper",
		"name": "Sunset Copper",
		"family": 1,
		"primary": Color("ff6425"),
		"secondary": Color("f0a830"),
		"base_rough": 0.24,
		"coat": 0.86,
		"coat_rough": 0.058,
		"metal": 0.72,
		"flakes": 0.58,
		"grain_mm": 1.25,
		"sparkle": 0.92,
		"flop": 0.78,
		"pearl": 0.55,
		"optical_depth": 1.00,
		"micro": 0.28,
		"peel": 0.25,
		"sharpness": 0.94,
		"fresnel": 1.0,
	},
	{
		"id": "liquid_silver",
		"name": "Liquid Silver",
		"family": 1,
		"primary": Color("bdc4cd"),
		"secondary": Color("909bb0"),
		"base_rough": 0.21,
		"coat": 0.84,
		"coat_rough": 0.048,
		"metal": 0.82,
		"flakes": 0.48,
		"grain_mm": 0.95,
		"sparkle": 0.75,
		"flop": 0.62,
		"pearl": 0.25,
		"optical_depth": 0.70,
		"micro": 0.20,
		"peel": 0.18,
		"sharpness": 1.04,
		"fresnel": 1.02,
	},
	{
		"id": "solar_gold",
		"name": "Solar Gold",
		"family": 1,
		"primary": Color("e7b336"),
		"secondary": Color("f6df7e"),
		"base_rough": 0.23,
		"coat": 0.88,
		"coat_rough": 0.052,
		"metal": 0.76,
		"flakes": 0.62,
		"grain_mm": 1.30,
		"sparkle": 0.96,
		"flop": 0.72,
		"pearl": 0.45,
		"optical_depth": 0.92,
		"micro": 0.24,
		"peel": 0.22,
		"sharpness": 0.96,
		"fresnel": 1.0,
	},
	{
		"id": "stealth_matte",
		"name": "Stealth Matte",
		"family": 0,
		"primary": Color("222731"),
		"secondary": Color("1a1e26"),
		"base_rough": 0.56,
		"coat": 0.12,
		"coat_rough": 0.42,
		"metal": 0.34,
		"flakes": 0.08,
		"grain_mm": 0.80,
		"sparkle": 0.12,
		"flop": 0.32,
		"pearl": 0.0,
		"optical_depth": 0.80,
		"micro": 0.48,
		"peel": 0.10,
		"sharpness": 0.72,
		"fresnel": 0.85,
	},
	{
		"id": "ultraviolet_pearl",
		"name": "Ultraviolet Pearl",
		"family": 2,
		"primary": Color("482880"),
		"secondary": Color("1280d1"),
		"base_rough": 0.23,
		"coat": 0.92,
		"coat_rough": 0.044,
		"metal": 0.75,
		"flakes": 0.55,
		"grain_mm": 1.10,
		"sparkle": 0.88,
		"flop": 0.92,
		"pearl": 0.85,
		"optical_depth": 1.45,
		"micro": 0.24,
		"peel": 0.20,
		"sharpness": 1.0,
		"fresnel": 1.05,
	},
]

const ENAMEL_KEYS := [
	"primary", "base_rough", "coat", "coat_rough", "metal", "flakes",
	"grain_mm", "sparkle", "flop", "micro", "peel", "sharpness", "fresnel", "optical_depth",
]

var config: Dictionary = {}
var preset_index: int = 0
var rain_enabled: bool = false
var rain_intensity: float = 0.0
var rain: RainSystem = RainSystem.new()
var _shell: Node3D


func _init() -> void:
	config = _load_defaults()
	apply_preset(0)


static func _load_defaults() -> Dictionary:
	var result := {
		"family": 1, "primary": Color("09b64c"), "secondary": Color("32a9af"),
		"base_rough": 0.25, "coat": 0.85, "coat_rough": 0.055, "metal": 0.74,
		"flakes": 0.45, "grain_mm": 1.15, "sparkle": 0.72, "flop": 0.76, "pearl": 0.35,
		"optical_depth": 1.05, "micro": 0.26, "peel": 0.24, "sharpness": 0.94, "fresnel": 1.0,
		"transmission": 0.74, "tint": Color("24383e"), "glass_rough": 0.045,
		"rubber": 0.77, "plastic": 0.58, "wheel": 0.83, "weave": 0.85, "lens": 0.82,
		"speed": 0.0, "rain": 0.0, "wetness": 1.1, "density": 0.55, "radius": 0.79,
		"depth": 1.0, "reflection": 1.16, "small": 0.5, "pane_count": 1.0,
		"adhesion": 0.89, "gravity": 1.0, "wind": 1.0, "flow": 1.0, "trail": 0.95,
		"merge": 0.88, "drying": 1.0, "pane_motion": 1.0, "variety": 0.92,
		"threshold": 1.0, "release_air": 1.0, "mobile_share": 0.62, "vanish": 0.55,
	}
	var f := ConfigFile.new()
	if f.load(DEFAULT_CFG) == OK and f.has_section("cf_j01_v3"):
		for key: String in f.get_section_keys("cf_j01_v3"):
			result[key] = f.get_value("cf_j01_v3", key)
	result["rain"] = 0.0
	return result


## Attaches Automotive Materials + rain water-film shaders onto a vehicle model root.
func attach_vehicle(shell: Node3D, initial_preset: int = -1) -> void:
	_shell = shell
	if initial_preset >= 0:
		preset_index = posmod(initial_preset, PRESETS.size())
		_merge_preset(PRESETS[preset_index])
	rain = RainSystem.new()
	rain.attach(shell, config)
	_push_paint_uniforms()
	step(0.001, 0.0, false)


## Applies one of the curated automotive paint finishes live without rebuilding geometry.
func apply_preset(index: int) -> Dictionary:
	preset_index = posmod(index, PRESETS.size())
	var p: Dictionary = PRESETS[preset_index]
	_merge_preset(p)
	_push_paint_uniforms()
	return p


## Cycles to the next or previous automotive finish preset.
func cycle_preset(delta: int = 1) -> Dictionary:
	return apply_preset(preset_index + delta)


## Returns the currently active preset dictionary.
func get_active_preset() -> Dictionary:
	return PRESETS[preset_index]


## Sets rain / water beading intensity on car paint and glass (0.0 = dry, 1.0 = storm).
func set_rain(intensity: float) -> void:
	rain_intensity = clampf(intensity, 0.0, 1.0)
	rain_enabled = rain_intensity > 0.01
	config["rain"] = rain_intensity


## Toggles live rain beading film on or off.
func toggle_rain() -> bool:
	set_rain(0.0 if rain_enabled else 0.78)
	return rain_enabled


## Updates car-space transforms and rain beading advection once per rendered frame.
func step(dt: float, speed_kmh: float, parallel: bool = false) -> void:
	if not is_instance_valid(_shell):
		return
	config["speed"] = speed_kmh
	config["rain"] = rain_intensity if rain_enabled else 0.0
	rain.advance(dt, config, parallel)
	var inv := _shell.get_global_transform_interpolated().affine_inverse()
	for m: ShaderMaterial in rain.surfaces:
		m.set_shader_parameter("world_to_car", inv)
		if not rain_enabled and rain.film <= 0.001 and rain.beads <= 0.001:
			m.set_shader_parameter("water_state", Vector4.ZERO)


func finish_async() -> void:
	rain.finish_release()


func _merge_preset(p: Dictionary) -> void:
	for k: String in p.keys():
		if k not in ["id", "name"]:
			config[k] = p[k]


func _push_paint_uniforms() -> void:
	for m: ShaderMaterial in rain.surfaces:
		if m.shader == ENAMEL and m.get_meta("primary_paint", false):
			for key: String in ENAMEL_KEYS:
				m.set_shader_parameter(key, config[key])
			m.set_shader_parameter("tint", config["primary"])
		elif m.shader == STANDALONE_PAINT:
			for key: String in ["family", "primary", "secondary", "base_rough", "coat", "coat_rough", "metal", "flakes", "grain_mm", "sparkle", "flop", "pearl", "micro", "peel", "sharpness", "fresnel"]:
				m.set_shader_parameter(key, config[key])
