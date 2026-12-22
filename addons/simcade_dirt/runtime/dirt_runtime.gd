extends RefCounted

const Region = preload("res://addons/simcade_dirt/runtime/region.gd")
const Settings = preload("res://addons/simcade_dirt/runtime/settings.gd")
const Frame = preload("res://addons/simcade_dirt/wheel_frame.gd")
const WorldField = preload("res://addons/simcade_dirt/stream/world_field.gd")
const Terrain = preload("res://addons/simcade_dirt/terrain_06.gd")
const Coat = preload("res://addons/simcade_dirt/contamination/vehicle_coat.gd")
const Atlas = preload("res://addons/simcade_dirt/fx/splash_atlas.gd")
const SimBody = preload("res://addons/simcade_drive/simcade_body.gd")
const ROOT := "user://simcade_dirt_cache/"

var field := WorldField.new()
var terrain: Terrain
var coat: Coat
var region: Region
var settings: Settings
var spray_mode := 1
var _latest: Frame
var _body: SimBody
var _previous_contact: Callable
var _closed := false

func start(area: Region, config: Settings) -> Error:
	if _closed or region != null:
		return ERR_ALREADY_IN_USE
	if not area or not area.valid() or not config or not config.valid():
		return ERR_INVALID_PARAMETER
	region = area
	settings = config
	region.bind()
	field.configure(region, ROOT + region.id, true)
	terrain = Terrain.new(null, region.material, field.page_at)
	terrain.configure(area, settings)
	field.terrain_stamp = terrain.imprint
	spray_mode = settings.initial_surface
	field.start(true, true)
	return OK

func is_ready() -> bool:
	return not _closed and field.ready and not field.failed and (not coat or coat.ready)

func bind_simcade(body: SimBody) -> void:
	if _closed or not terrain or _body == body:
		return
	unbind_simcade()
	if body:
		_body = body
		_previous_contact = body.terrain_contact
		body.terrain_contact = _contact

func _contact(i: int, wheel: Frame.Wheel, state: PhysicsDirectBodyState3D) -> bool:
	if terrain.contact(i, wheel, state):
		return true
	return _previous_contact.is_valid() and _previous_contact.call(i, wheel, state)

func unbind_simcade() -> void:
	if is_instance_valid(_body) and _body.terrain_contact == _contact:
		_body.terrain_contact = _previous_contact
	_previous_contact = Callable()
	_body = null

# ParticleFX owns every wheel emitter. Only the coat consumes its flux here.
func attach_coat(shell: Node3D, pivots: Array[Node3D], radii: Vector4, atlas: Texture2D) -> void:
	detach_vehicle()
	coat = Coat.new()
	coat.setup(shell, pivots, radii.x, atlas, true, true)
	terrain.radii = radii

func detach_vehicle() -> void:
	if coat:
		coat.close()
		coat = null
	_latest = null
	field.break_path()
	if terrain:
		terrain.respawn()

func set_surface(index: int) -> void:
	if terrain and index >= 0 and index < 3:
		terrain.active_surface = index
		terrain.update_material()

func set_weather(rain: float, wetness: float, puddles: float) -> void:
	var state := Vector3(rain, wetness, puddles)
	if not region or not state.is_finite():
		return
	region.weather = state.clampf(0.0, 1.0)
	region.material.set_shader_parameter(&"weather", region.weather)

func source_at(p: Vector2, preview: int = -1) -> int:
	if preview >= 3 and preview <= 5:
		return preview
	var surface := terrain.soil_at(p)
	if region.weather.z * region.weights(p).y > 0.55:
		return 4 if surface > 0 else 3
	if surface == 0 and region.wetness(p) >= 0.68:
		return 5
	return surface

# Single consumer, one reusable frame. Invalid and off-road inputs break
# that wheel's segment so no line is drawn across excluded surfaces.
func step(dt: float, frame: Frame, preview: int = -1) -> void:
	if not is_ready():
		return
	if not frame or not frame.valid_motion() or not is_finite(dt) or dt <= 0.0:
		field.break_path()
		_latest = null
		return
	var pos := frame.chassis.origin
	field.move(pos)
	terrain.tick(dt)
	terrain.radii = frame.radii
	field.treads.radii = frame.radii
	for i in 4:
		var w := frame.wheels[i]
		if not frame.usable(i) or region.sample(Vector2(w.point.x, w.point.z)).y < 0.0:
			w.grounded = false
		else:
			w.normal = w.normal.normalized()
	field.stamp(frame, frame.chassis.basis)
	var source := source_at(Vector2(pos.x, pos.z), preview)
	if source != spray_mode:
		spray_mode = source
	_latest = frame

func render(dt: float, jets: PackedVector4Array, angles: Vector4, source: int) -> void:
	if not is_ready():
		return
	if _latest and coat and source >= 0:
		var f := _latest
		coat.advance(dt, source, jets, angles, Vector2(f.forward_mps, f.velocity.dot(f.chassis.basis.x)))

# Reference query for a non-Simcade host. It returns existing ground state,
# without projecting the pressure of the next wheel into the sample.
func sample(p: Vector2) -> Dictionary:
	if not is_ready():
		return {}
	var base := region.sample(p)
	if base.y < 0.0:
		return {}
	var page := field.page_at(p)
	var profile := page.sample(p, false) if page else 0.0
	var compaction := page.sample(p, true) if page else 0.0
	var mix_soil := region.weights(p).x if terrain.dry_exit else 1.0
	var scale := settings.dry_soil.lerp(settings.appearance(terrain.active_surface), mix_soil)
	var depth := clampf(-profile * scale.z * (1.14 - 0.26 * base.y) * terrain.depth_pct * 0.01, 0.0, 0.158)
	return {"height_m": base.x + clampf(profile * scale.w, 0.0, 0.055) - depth,
			"rut_m": depth, "firmness": base.y, "compaction": compaction,
			"wetness": region.wetness(p), "normal": region.normal(p),
			"physics": settings.dry_physics.lerp(settings.physics(terrain.active_surface), mix_soil)}

func teleport(destination: Vector3) -> void:
	if not terrain or _closed:
		return
	field.break_path()
	terrain.respawn()
	_latest = null
	field.move(destination)

func close() -> void:
	if _closed:
		return
	_closed = true
	unbind_simcade()
	detach_vehicle()
	field.close()
	if region:
		region.unbind()
	region = null
	terrain = null
