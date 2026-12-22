extends RefCounted

# One car-local volume plus a private snapshot per detachable assembly.
# The only cross-thread messages carry RIDs or immutable impact parameters.
const SIZE := Vector3i(32, 24, 64)
const LOW := Vector3(-1.25, -0.22, -2.50)
const SPAN := Vector3(2.50, 1.875, 5.0)
const LIVE := 0
const BUMPER := 1
const HOOD := 2

var textures: Array[Texture3DRD] = [Texture3DRD.new(), Texture3DRD.new(), Texture3DRD.new()]
var ready := false
var failed := false
var managed := false
var journal := preload("res://addons/simcade_destruction/runtime08/journal.gd").new()
var _format: RDTextureFormat
var allocated := {}
var postponed := false
var _waiting := []
var stamps := 0
var snapshots := 0
var _closed := false
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _set: RID
var _cage: RID
var _structured := false
var _images: Array[RID] = []
var low := LOW
var span := SPAN
var rig := {}
var _grid := PackedByteArray()

func configure(profile: Dictionary) -> void:
	rig = profile
	if not rig.is_empty():
		var a: Array = rig.gpu.low
		var b: Array = rig.gpu.span
		low = Vector3(a[0],a[1],a[2])
		span = Vector3(b[0],b[1],b[2])

func start(structured := false, parts := 2) -> void:
	while textures.size() <= parts:
		textures.append(Texture3DRD.new())
	_structured = structured
	if structured:
		var cage = preload("res://addons/simcade_destruction/crush_cage.gd")
		var x: Array = cage.XS if rig.is_empty() else rig.cage.x
		var y: Array = cage.YS if rig.is_empty() else rig.cage.y
		var z: Array = cage.ZS if rig.is_empty() else rig.cage.z
		var hubs := [-1.27,0.31,1.27,0.31]
		if not rig.is_empty():
			hubs = [rig.wheels.FL.hub[2],rig.wheels.FL.radius,rig.wheels.RL.hub[2],rig.wheels.RL.radius]
		_grid = PackedFloat32Array(x+y+[0.0]+z+hubs).to_byte_array()
	var source := FileAccess.get_file_as_string("res://addons/simcade_destruction/dent_01.comp" if structured else "res://addons/simcade_destruction/dent.comp")
	RenderingServer.call_on_render_thread(_initialize.bind(source))

func _initialize(source: String) -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		_fail.call_deferred("Vulkan RenderingDevice not found.")
		return
	var glsl := RDShaderSource.new()
	glsl.source_compute = source
	var spirv := _rd.shader_compile_spirv_from_source(glsl)
	if not spirv.compile_error_compute.is_empty():
		_fail.call_deferred(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		_fail.call_deferred("Failed to compile dent compute SPIR-V.")
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var fmt := RDTextureFormat.new()
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_3D
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.width = SIZE.x
	fmt.height = SIZE.y
	fmt.depth = SIZE.z
	fmt.usage_bits = (RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT |
		RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)
	_format = fmt
	for i in textures.size():
		if managed and i!=LIVE:
			_images.append(RID())
			continue
		var rid := _rd.texture_create(fmt, RDTextureView.new())
		_images.append(rid)
		if not rid.is_valid() or _rd.texture_clear(rid, Color(0, 0, 0, 0), 0, 1, 0, 1) != OK:
			_fail.call_deferred("Failed to create 3D dent field texture.")
			return
	var binding := RDUniform.new()
	binding.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	binding.binding = 0
	binding.add_id(_images[LIVE])
	var bindings: Array[RDUniform] = [binding]
	if _structured:
		_cage = _rd.storage_buffer_create((96+5)*16)
		var nodes := RDUniform.new()
		nodes.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		nodes.binding = 1
		nodes.add_id(_cage)
		bindings.append(nodes)
	_set = _rd.uniform_set_create(bindings, _shader, 0)
	if not _rd.uniform_set_is_valid(_set) or not _rd.compute_pipeline_is_valid(_pipeline):
		_fail.call_deferred("Failed to bind dent compute pipeline.")
		return
	_publish()

func _publish() -> void:
	if _closed:
		return
	for i in textures.size():
		if not _images[i].is_valid():
			continue
		textures[i].texture_rd_rid = _images[i]
		if textures[i].texture_rd_rid != _images[i]:
			_fail("Failed to bind Texture3DRD.")
			return
	ready = true
	print("DentField | main RD | 32x24x64 RGBA16F | live + %d %s | Texture3DRD OK" % [textures.size()-1,"lazy slots" if managed else "frozen"])

func _fail(message: String) -> void:
	failed = true
	push_error(message)

func stamp(p: Vector3, push: Vector3, radius: float, depth: float, span_axis: Vector3, stress: float,
		motion := PackedByteArray()) -> void:
	stamps += 1
	var params := PackedFloat32Array([
		p.x, p.y, p.z, radius,
		push.x, push.y, push.z, depth,
		span_axis.x, span_axis.y, span_axis.z, stress,
		low.x, low.y, low.z, 0.0,
		span.x, span.y, span.z, 0.0
	]).to_byte_array()
	if _structured:
		motion.append_array(_grid)
	if postponed:
		_waiting.append([params,motion])
		if _waiting.size()>=64:
			flush()
	else:
		RenderingServer.call_on_render_thread(_record.bind(params,motion))

func flush() -> void:
	for op in _waiting:
		RenderingServer.call_on_render_thread(_record.bind(op[0],op[1]))
	_waiting.clear()

func _record(params: PackedByteArray, motion: PackedByteArray) -> void:
	_dispatch(params,motion)
	if managed:
		journal.records.append([params,motion])
		if journal.records.size()>=192:
			journal.fold(_rd,_images[LIVE],32*24*64*8)

func restore_log(data: Dictionary, count: int) -> void:
	stamps = count
	RenderingServer.call_on_render_thread(_rebuild.bind(data))

func _rebuild(data: Dictionary) -> void:
	journal.load_data(data)
	if journal.length:
		_rd.texture_update(_images[LIVE],0,journal.pixels())
	for op in journal.records:
		_dispatch(op[0],op[1])

func _dispatch(params: PackedByteArray, motion: PackedByteArray) -> void:
	if _structured:
		if motion.size() != (96+5)*16 or _rd.buffer_update(_cage,0,motion.size(),motion) != OK:
			_fail.call_deferred("Failed to upload XPBD cage motion buffer.")
			return
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	_rd.compute_list_set_push_constant(list, params, params.size())
	_rd.compute_list_dispatch(list, SIZE.x >> 2, SIZE.y >> 2, SIZE.z >> 2)
	_rd.compute_list_end()

# Ordered after impact dispatch, before any future strikes or repairs.
func freeze_part(slot: int) -> Texture3DRD:
	flush()
	allocated[slot] = true
	snapshots += 1
	RenderingServer.call_on_render_thread(_copy.bind(slot))
	return textures[slot]

func _copy(slot: int) -> void:
	if not _images[slot].is_valid():
		_images[slot] = _rd.texture_create(_format,RDTextureView.new())
		_link(slot,_images[slot])
	var err := _rd.texture_copy(_images[LIVE], _images[slot], Vector3.ZERO, Vector3.ZERO, Vector3(SIZE), 0, 0, 0, 0)
	if err != OK:
		_fail.call_deferred("GPU dent snapshot copy failed: %d" % err)

func _link(slot: int, rid: RID) -> void:
	if not _closed and allocated.has(slot) and _images[slot]==rid:
		textures[slot].texture_rd_rid = rid

func drop(slot: int) -> void:
	if not managed or not allocated.erase(slot):
		return
	textures[slot].texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_drop.bind(slot))

func _drop(slot: int) -> void:
	if _images[slot].is_valid():
		_rd.free_rid(_images[slot])
		_images[slot] = RID()

func clear() -> void:
	_waiting.clear()
	for slot in allocated.keys():
		drop(slot)
	stamps = 0
	snapshots = 0
	RenderingServer.call_on_render_thread(_clear)

func _clear() -> void:
	journal.reset()
	_rd.texture_clear(_images[LIVE], Color(0, 0, 0, 0), 0, 1, 0, 1)

func close() -> void:
	_closed = true
	ready = false
	for tex in textures:
		tex.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_release)

func _release() -> void:
	for rid: RID in [_set, _pipeline, _shader, _cage] + _images:
		if rid.is_valid():
			_rd.free_rid(rid)
