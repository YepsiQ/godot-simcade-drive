extends RefCounted

const Telemetry = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
const TreadField = preload("res://addons/simcade_dirt/tread_field.gd")
const WIDTH_M := 72.0
const SIZE := 3072
const PITCH := WIDTH_M / SIZE
const HALF := WIDTH_M * 0.5
const MARGIN := 0.28
const NONE := Vector2.INF

var texture := Texture2DRD.new()
var ready := false
var failed := false
var _closed := false
var _last := PackedVector2Array([NONE, NONE, NONE, NONE])
var _seed_contacts := true
var _timed := false
var contact_depths := Vector4.ZERO
var treads: TreadField
# Optional CPU companion receives precisely the same accepted swept segments.
var terrain_stamp: Callable

# Only the render thread creates, uses or frees these resources.
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _image: RID
var _set: RID
var _first_dispatch := true

func start(timed: bool = false, imprint: bool = false) -> void:
	_timed = timed or imprint
	var source := FileAccess.get_file_as_string("res://addons/simcade_dirt/stamp.comp")
	if _timed:
		source = source.replace("#version 450", "#version 450\n#define SOIL_02")
	var detail_source := ""
	if imprint:
		treads = TreadField.new(WIDTH_M)
		source = source.replace("#version 450", "#version 450\n#define SOIL_03")
		detail_source = FileAccess.get_file_as_string("res://addons/simcade_dirt/tread.comp")
	RenderingServer.call_on_render_thread(_initialize.bind(source, detail_source))

func _initialize(source: String, detail_source: String) -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		_fail.call_deferred("Forward+ RenderingDevice bulunamadı.")
		return
	var glsl := RDShaderSource.new()
	glsl.source_compute = source
	var spirv := _rd.shader_compile_spirv_from_source(glsl)
	if not spirv.compile_error_compute.is_empty():
		_fail.call_deferred(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		_fail.call_deferred("SPIR-V oluşturulamadı.")
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R32G32_SFLOAT if _timed else RenderingDevice.DATA_FORMAT_R32_SFLOAT
	fmt.width = SIZE
	fmt.height = SIZE
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.usage_bits = (RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT |
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)
	_image = _rd.texture_create(fmt, RDTextureView.new())
	if not _image.is_valid() or not _rd.compute_pipeline_is_valid(_pipeline):
		_fail.call_deferred("Yükseklik dokusu veya compute pipeline oluşturulamadı.")
		return
	var image_uniform := RDUniform.new()
	image_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	image_uniform.binding = 0
	image_uniform.add_id(_image)
	_set = _rd.uniform_set_create([image_uniform], _shader, 0)
	if treads:
		var error := treads.initialize(_rd, detail_source)
		if not error.is_empty():
			_fail.call_deferred(error)
			return
	if not _rd.uniform_set_is_valid(_set) or _clear_image() != OK:
		_fail.call_deferred("GPU yükseklik alanı hazırlanamadı.")
		return
	_publish.call_deferred(_image)

func _publish(rid: RID) -> void:
	if _closed:
		return
	texture.texture_rd_rid = rid
	ready = texture.texture_rd_rid == rid
	if treads:
		treads.texture.texture_rd_rid = treads.image
		ready = ready and treads.texture.texture_rd_rid == treads.image
	if not ready:
		_fail("Texture2DRD bağlanamadı.")
		return
	var channels := "RG32F height + time" if _timed else "R32F"
	print("DirtLab | main RD | %s %dx%d | Texture2DRD bound" % [channels, SIZE, SIZE])

func _fail(message: String) -> void:
	ready = false
	failed = true
	push_error(message)

func break_path() -> void:
	_last.fill(NONE)
	contact_depths = Vector4.ZERO

func clear() -> void:
	break_path()
	_seed_contacts = false
	if ready:
		RenderingServer.call_on_render_thread(_clear_image)

func _clear_image() -> Error:
	if treads:
		var result := treads.clear()
		if result != OK:
			return result
	return _rd.texture_clear(_image, Color(0, 0, 0, 0), 0, 1, 0, 1)

func stamp(data: Telemetry, basis: Basis) -> void:
	if not ready:
		return
	var points := PackedFloat32Array()
	points.resize(32 if treads else (28 if _timed else 24))
	var patches: Array[TreadField.Patch] = []
	var low := Vector2.INF
	var high := -Vector2.INF
	var count := 0
	var now_s := Time.get_ticks_msec() * 0.001
	for i in 4:
		var wheel := data.wheels[i]
		if not wheel.grounded or wheel.load_n <= 1.0:
			_last[i] = NONE
			contact_depths[i] = 0.0
			continue
		var p := Vector2(wheel.point.x, wheel.point.z)
		var a := _last[i]
		var forward := Vector2.ZERO
		if treads:
			var axis := (-basis.z).rotated(basis.y, wheel.steer_rad).slide(wheel.normal)
			forward = Vector2(axis.x, axis.z).normalized()
		if a == NONE or a.distance_squared_to(p) > 4.0:
			a = p
			_last[i] = p
			if treads:
				treads.begin_contact(i, wheel, forward)
		# Seed actual contact patches once on boot. After X, wait for movement.
		if not _seed_contacts and a.distance_squared_to(p) < 0.000025:
			if not treads or absf(treads.arc_delta(i, wheel.spin_rad)) < 0.005:
				continue
		_last[i] = p
		var slip := clampf(absf(wheel.slip_angle) * 1.4 + absf(wheel.slip_ratio), 0.0, 1.0)
		var load_factor := clampf(wheel.load_n / 2700.0, 0.0, 1.6)
		points[4 * i] = a.x
		points[4 * i + 1] = a.y
		points[4 * i + 2] = p.x
		points[4 * i + 3] = p.y
		points[16 + i] = 0.043 + 0.024 * load_factor + 0.014 * slip
		if treads:
			# Match Simcade's 0.115 peak rolling slip. A locked wheel drags
			# the stamp, but only a powered wheel excavates extra soil.
			var spin := smoothstep(0.035, 0.111, absf(wheel.slip_ratio))
			var side := smoothstep(0.065, 0.46, absf(wheel.slip_angle)) * signf(wheel.slip_angle)
			var digging := spin if wheel.drive_n * wheel.slip_ratio > 0.0 else 0.0
			var shear := Vector3(signf(wheel.slip_ratio) * spin, side, digging)
			points[16 + i] += 0.013 * digging * minf(1.0, load_factor)
			points[28 + i] = -side * signf((p - a).dot(forward))
			if terrain_stamp.is_valid():
				points[16 + i] = terrain_stamp.call(i, a, p, points[16 + i], digging,
						points[28 + i], load_factor, now_s)
			patches.append(treads.make_patch(i, wheel, a, p, forward, shear, load_factor))
		contact_depths[i] = points[16 + i]
		low = low.min(a).min(p)
		high = high.max(a).max(p)
		count += 1
	if count == 0:
		return
	_seed_contacts = false
	if _timed:
		points[24] = now_s
	_commit(points, low, high, count, patches)

func _commit(points: PackedFloat32Array, low: Vector2, high: Vector2, count: int,
		patches: Array[TreadField.Patch]) -> void:
	var bottom := Vector2i(((low + Vector2.ONE * (HALF - MARGIN)) / PITCH).floor()).clampi(0, SIZE)
	var top := Vector2i(((high + Vector2.ONE * (HALF + MARGIN)) / PITCH).ceil()).clampi(0, SIZE)
	var span := top - bottom
	if span.x < 1 or span.y < 1:
		return
	points[20] = bottom.x
	points[21] = bottom.y
	points[22] = PITCH
	points[23] = HALF
	RenderingServer.call_on_render_thread(_dispatch.bind(points.to_byte_array(), span, count, patches))

func _dispatch(params: PackedByteArray, span: Vector2i, count: int, patches: Array[TreadField.Patch]) -> void:
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	_rd.compute_list_set_push_constant(list, params, params.size())
	_rd.compute_list_dispatch(list, ceili(span.x / 8.0), ceili(span.y / 8.0), 1)
	if treads:
		treads.dispatch(list, patches)
	_rd.compute_list_end()
	if _first_dispatch:
		_first_dispatch = false
		print("DirtLab | first compute dispatch | %d loaded contacts | %s texels | signed height in metres" % [count, span])
		if treads:
			print("DirtLab03 | R8 %dx%d | %d swept tread patches" % [TreadField.SIZE, TreadField.SIZE, patches.size()])

func close() -> void:
	if _closed:
		return
	_closed = true
	ready = false
	texture.texture_rd_rid = RID()
	if treads:
		treads.texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_release)

func _release() -> void:
	if _rd:
		if treads:
			treads.release()
		for rid: RID in [_set, _pipeline, _shader, _image]:
			if rid.is_valid():
				_rd.free_rid(rid)
