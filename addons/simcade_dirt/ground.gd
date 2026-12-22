extends Node3D

const Field = preload("res://addons/simcade_dirt/heightfield.gd")
const SOIL = preload("res://addons/simcade_dirt/soil.gdshader")
const NATURAL_SOIL = preload("res://addons/simcade_dirt/natural_soil.gdshader")
const SHAPED_SOIL = preload("res://addons/simcade_dirt/shaped_soil.gdshader")
const ShapeMap = preload("res://addons/simcade_dirt/soil_shape.gd")
const DIRT := "res://addons/simcade_dirt/textures/"
const PATCHES := 8
const PATCH_WIDTH := Field.WIDTH_M / PATCHES
const MAPS := { "color": "albedo.jpg", "normal": "normal.jpg", "orh": "orh.png" }
const NAMES := ["Dry", "Damp", "Deep Mud"]
# Pore saturation, surface film, cut depth and loose rim height.
const SOILS := [
	Vector4(0.00, 0.00, 0.26, 0.16),
	Vector4(0.61, 0.14, 0.56, 0.39),
	Vector4(1.00, 0.77, 1.02, 0.76),
]
var material := ShaderMaterial.new()
var env := Environment.new()
var shape_map: ShapeMap
var world_m := Field.WIDTH_M

func _load_scan(folder: String, prefix: String) -> bool:
	for key: String in MAPS:
		var full := ProjectSettings.globalize_path(DIRT.path_join(folder).path_join(MAPS[key]))
		var image := Image.load_from_file(full)
		if not image or image.is_empty():
			return false
		image.generate_mipmaps(key == "normal")
		material.set_shader_parameter(prefix + key, ImageTexture.create_from_image(image))
	return true

func set_soil(index: int) -> void:
	var settings: Vector4 = SOILS[index]
	if shape_map:
		settings = ShapeMap.PRESETS[index]
		shape_map.preset = index
	material.set_shader_parameter(&"response", settings)
	env.ssr_enabled = index == 2
	print("DirtLab | %s | pores / film / rut / rim %s" % [NAMES[index], settings])

func build(natural: bool, shaped: bool = false, world_width: float = Field.WIDTH_M, relief: bool = false) -> bool:
	world_m = world_width
	material.shader = NATURAL_SOIL if natural else SOIL
	if shaped:
		material.shader = SHAPED_SOIL
		shape_map = ShapeMap.new()
		shape_map.width_m = world_m
		shape_map.network = world_m != Field.WIDTH_M
		shape_map.natural_relief = relief
		shape_map.bind(material)
	material.set_shader_parameter(&"width_m", Field.WIDTH_M)
	if not _load_scan("dirt_floor", "base_"):
		return false
	if natural:
		if not _load_scan("dry_mud_field_001", "field_"):
			return false
		# Verified linear mean clay color derived from CC0 muddy_tracks scan.
		material.set_shader_parameter(&"clay_color", Vector3(0.08096, 0.02960, 0.01158))
	return true
