extends RefCounted

const SoilPage = preload("res://addons/simcade_dirt/stream/soil_page.gd")
const Region = preload("res://addons/simcade_dirt/runtime/region.gd")
const Settings = preload("res://addons/simcade_dirt/runtime/settings.gd")
const Field = preload("res://addons/simcade_dirt/heightfield.gd")
const Shape = preload("res://addons/simcade_dirt/soil_shape.gd")
const Spring = preload("res://addons/simcade_drive/suspension.gd")
const Telemetry = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
const GRID := 1024
const PITCH := Field.WIDTH_M / GRID
const EXIT := Vector2(-18.0, -13.0)
const DRY := Vector3(0.85, 0.012, 0.055)
# Peak grip multiplier, additional rolling resistance, yielding of the tread.
const RESPONSE := [DRY, Vector3(0.675, 0.038, 0.55), Vector3(0.505, 0.064, 1.0)]

var enabled := true
# When the lab supplies the road itself, disabling soft soil must not send
# the suspension back to the flat emergency plane underneath it.
var follow_base := false
var blend := 1.0
var dry_exit := true
var depth_pct := 100
var drag_pct := 100
var sink := Vector4.ZERO
var packing := Vector4.ZERO
var visual_residual := Vector4.ZERO

var _page: SoilPage
var _lookup: Callable
var _shape: Shape
var _material: ShaderMaterial
var _pressure := Vector4.ZERO
var _dig := Vector4.ZERO
var _support_y := Vector4.ZERO
var _exit_drag := Vector4.ZERO
var _previous_sink := Vector4.ZERO
var _dt := 1.0 / 120.0
var region: Region
var settings: Settings
var active_surface := 1
var radii := Vector4.ONE * Spring.RADIUS

func configure(area: Region, config: Settings) -> void:
	region = area
	settings = config
	depth_pct = clampi(config.depth_pct, 25, 150)
	drag_pct = clampi(config.drag_pct, 0, 200)
	active_surface = config.initial_surface
	update_material()

func _init(shape: Shape, material: ShaderMaterial, lookup: Callable = Callable()) -> void:
	_shape = shape
	_material = material
	_lookup = lookup
	if _lookup.is_valid():
		depth_pct = 125
		drag_pct = 25
	else:
		_page = SoilPage.new(GRID, PITCH, -Vector2.ONE * Field.HALF)
		print("DirtLab06 | 1024x1024 CPU contact, compaction, time | 120 Hz suspension")
	update_material()

func update_material() -> void:
	if settings:
		_material.set_shader_parameter(&"dry_response", settings.dry_soil)
		_material.set_shader_parameter(&"response", settings.appearance(active_surface))
	_material.set_shader_parameter(&"exit_range", EXIT)
	_material.set_shader_parameter(&"dry_exit", dry_exit)
	_material.set_shader_parameter(&"depth_gain", depth_pct * 0.01)

func break_path() -> void:
	_pressure = Vector4.ZERO
	_dig = Vector4.ZERO
	_exit_drag = Vector4.ZERO
	_previous_sink = Vector4.ZERO
	sink = Vector4.ZERO
	packing = Vector4.ZERO
	visual_residual = Vector4.ZERO

func respawn() -> void:
	break_path()
	_support_y = Vector4.ZERO

func clear() -> void:
	if _page:
		_page.clear()
	break_path()

func tick(dt: float) -> void:
	_dt = dt
	blend = move_toward(blend, 1.0 if enabled else 0.0, dt * 3.0)
	_dig *= exp(-dt * 2.4)

func local_soil(z: float) -> int:
	if region:
		return soil_at(Vector2(0.0, z))
	return 0 if dry_exit and _shape.exit_coordinate(z) < (EXIT.x + EXIT.y) * 0.5 else _shape.preset

func soil_at(p: Vector2) -> int:
	if region:
		return 0 if dry_exit and region.weights(p).x < 0.5 else active_surface
	return local_soil(p.y)

func _sample(p: Vector2, density: bool = false) -> float:
	var page: SoilPage = _lookup.call(p) if _lookup.is_valid() else _page
	return page.sample(p, density) if page else 0.0

# A wheel can excavate more material while spinning in place. Compacted soil
# yields less on fresh passes but preserves the deepest previously drawn rut.
func imprint(i: int, a: Vector2, p: Vector2, pressure: float, spin: float,
		bank: float, load_ratio: float, now_s: float) -> float:
	var density := _sample(p, true)
	_dig[i] = minf(1.0, _dig[i] + spin * _dt * 4.7 * minf(load_ratio, 1.0))
	var raw := pressure * (0.81 - 0.10 * density) + 0.012 * _dig[i]
	_pressure[i] = raw
	if _page:
		_page.raster(a, p, raw, spin, bank, load_ratio, now_s)
	return raw

# Called before Simcade computes spring reactions, normal loads and tyre forces.
# This lab only replaces the wheel query over the pad. Jolt owns the rigid body.
func contact(i: int, w: Telemetry.Wheel, state: PhysicsDirectBodyState3D) -> bool:
	var axes := state.transform.basis
	var up := axes.y
	var bottom := state.transform * w.hub - up * radii[i]
	var p := Vector2(bottom.x, bottom.z)
	var ground := region.sample(p) if region else Vector2.ZERO
	if up.y < 0.707 or ground.y < 0.0 or (not region and maxf(absf(p.x), absf(p.y)) >= _shape.width_m * 0.5):
		_pressure[i] = 0.0
		_dig[i] = 0.0
		_support_y[i] = 0.0
		_exit_drag[i] = 0.0
		_previous_sink[i] = 0.0
		sink[i] = 0.0
		packing[i] = 0.0
		visual_residual[i] = 0.0
		return false
	var base_y: float
	var firm: float
	var response: Vector3
	var scale: Vector4
	var water := 0.0
	if region:
		base_y = ground.x
		firm = clampf(ground.y, 0.0, 1.0)
		var mix_soil := region.weights(p).x if dry_exit else 1.0
		response = settings.dry_physics.lerp(settings.physics(active_surface), mix_soil)
		scale = settings.dry_soil.lerp(settings.appearance(active_surface), mix_soil)
		water = region.wetness(p)
	else:
		var land := _shape.surface(p)
		base_y = (land.r - 0.5) * Shape.HEIGHT_RANGE
		firm = land.g
		var mix_soil := smoothstep(EXIT.x, EXIT.y, _shape.exit_coordinate(p.y)) if dry_exit else 1.0
		response = DRY.lerp(RESPONSE[_shape.preset], mix_soil)
		scale = Shape.PRESETS[0].lerp(Shape.PRESETS[_shape.preset], mix_soil)
	var edge := smoothstep(0., 4., minf(-p.y - 168., 240. + p.y))
	var yield_m := edge * scale.z * (1.14 - 0.26 * firm) * depth_pct * 0.01
	var profile := _sample(p)
	# The rear of the swept segment can be a full tick away at speed. Predict
	# the same floor under the leading contact, never add it to an existing cut.
	var imprint_depth := _pressure[i] if w.grounded and w.load_n > 1.0 else 0.0
	var depth := minf(0.158, maxf(imprint_depth, -profile) * yield_m)
	var rim := edge * clampf(profile * scale.w, 0.0, 0.055)
	var surface_y := -depth + rim * (1.0 - smoothstep(0.0, 0.028, depth))
	packing[i] = _sample(p, true)
	# In an external region the ordinary suspension still rides its base mesh.
	# Filter the deforming layer only, independent of the region's elevation.
	var reference := region.reference_height(p, base_y) if region else 0.0
	surface_y += base_y - reference
	visual_residual[i] = surface_y * (1.0 - blend)
	if blend <= 0.0:
		_support_y[i] = 0.0
		sink[i] = 0.0
		_previous_sink[i] = 0.0
		_exit_drag[i] = 0.0
		if not follow_base:
			return false
	# Tyre footprint bridges abrupt single-cell steps. Bound the travel of
	# the support plane during reset, surface changes and rut crossings.
	var dt := state.step
	var height_step := clampf((surface_y * blend - _support_y[i]) * (1.0 - exp(-dt * 32.0)), -dt * 0.76, dt * 0.94)
	_support_y[i] += height_step
	var extension := (reference + _support_y[i] - bottom.y) / up.y
	w.previous_compression = w.compression_m
	w.compression_m = clampf(Spring.SAG + extension, 0.0, Spring.MAX_COMPRESSION)
	w.grounded = Spring.SAG + extension >= 0.0
	w.support_n = 0.0
	w.point = bottom + up * extension
	w.normal = Vector3.UP
	sink[i] = maxf(0.0, (base_y - reference) * blend - _support_y[i]) if w.grounded else 0.0
	if not w.grounded:
		_pressure[i] = 0.0
		_exit_drag[i] = 0.0
		return true

	# Sample opposite tyre edges perpendicular to the heading. The slope of
	# the freshly cut trailing edge must never push the vehicle forwards.
	var right := axes.x.rotated(up, w.steer_rad)
	var span := Vector2(right.x, right.z).normalized() * 0.115
	var across := _sample(p + span) - _sample(p - span)
	var slope := clampf(across * yield_m * 1.35, -0.14, 0.14)
	var normal := region.normal(p) if region else Vector3.UP
	w.normal = (normal - Vector3(right.x, 0.0, right.z) * slope * blend).normalized()
	var wet := response.z
	var density := packing[i]
	var depth_ratio := clampf(sink[i] / 0.125, 0.0, 1.25)
	var loss := wet * (0.06 * depth_ratio + 0.045 * _dig[i])
	var grip := response.x + wet * (0.11 * density + 0.047 * (firm - 0.5)) - loss
	w.grip_scale = lerpf(1.0, clampf(grip, 0.435, 0.91) * (1.0 - 0.12 * water), blend)
	w.soil_softness = wet * (1.0 - 0.36 * density) * blend
	# Short-lived lip resistance when climbing out, including a transition
	# to hard ground. Decays on a sustained flat surface.
	var rise := maxf(0.0, _previous_sink[i] - sink[i])
	_previous_sink[i] = sink[i]
	_exit_drag[i] = minf(0.078, _exit_drag[i] * exp(-dt * 4.5) + rise * 0.94)
	var rolling := response.y + wet * (0.073 * depth_ratio + 0.023 * _dig[i])
	rolling *= (1.0 - 0.41 * density) * (1.09 - 0.18 * firm) * (1.0 + 0.16 * water)
	w.soil_drag = (rolling + _exit_drag[i]) * blend * drag_pct * 0.01
	return true
