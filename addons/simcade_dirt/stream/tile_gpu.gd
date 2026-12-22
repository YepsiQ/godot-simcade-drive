extends RefCounted

const Tile = preload("res://addons/simcade_dirt/stream/tile.gd")
const Tread = preload("res://addons/simcade_dirt/tread_field.gd")
const USAGE := (RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT |
		RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT |
		RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT)
const SPARES := 2

# Only the render thread owns these handles. Pipelines are shared across cells.
var _device: RenderingDevice
var _shaders: Array[RID] = []
var _pipes: Array[RID] = []
var _spares: Array[Tile.Slot] = []
var _allocated := 0
var _first := true
var _released := false

func initialize(sources: PackedStringArray, done: Callable) -> void:
	_device = RenderingServer.get_rendering_device()
	if not _device:
		done.call_deferred("RenderingDevice bulunamadı")
		return
	for source in sources:
		var glsl := RDShaderSource.new()
		glsl.source_compute = source
		var code := _device.shader_compile_spirv_from_source(glsl)
		if not code.compile_error_compute.is_empty():
			done.call_deferred(code.compile_error_compute)
			return
		var shader := _device.shader_create_from_spirv(code)
		if not shader.is_valid():
			done.call_deferred("Geçersiz compute shader")
			return
		_shaders.append(shader)
		var pipeline := _device.compute_pipeline_create(shader)
		_pipes.append(pipeline)
		if not pipeline.is_valid() or not _device.compute_pipeline_is_valid(pipeline):
			done.call_deferred("Bölge işlem hattı oluşturulamadı")
			return
	done.call_deferred("")

func _make_texture(size: int, detail: bool) -> RID:
	var format := RDTextureFormat.new()
	format.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	format.width = size
	format.height = size
	format.format = RenderingDevice.DATA_FORMAT_R8_UNORM if detail else RenderingDevice.DATA_FORMAT_R32G32_SFLOAT
	format.usage_bits = USAGE
	return _device.texture_create(format, RDTextureView.new())

func _bind(image: RID, shader: RID) -> RID:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.binding = 0
	uniform.add_id(image)
	return _device.uniform_set_create([uniform], shader, 0)

func acquire(slot: Tile.Slot, data: Tile.Snapshot, done: Callable) -> void:
	if _released or _pipes.size() != 2:
		done.call_deferred(false)
		return
	if not _spares.is_empty():
		var old: Tile.Slot = _spares.pop_back()
		slot.allocated = true
		slot.height = old.height
		slot.tread = old.tread
		slot.height_set = old.height_set
		slot.tread_set = old.tread_set
		_invalidate(old)
	else:
		if _allocated >= Tile.MAX_ACTIVE:
			done.call_deferred(false)
			return
		_allocated += 1
		slot.allocated = true
		slot.height = _make_texture(Tile.MACRO, false)
		slot.tread = _make_texture(Tile.DETAIL, true)
		if not slot.height.is_valid() or not slot.tread.is_valid():
			_free_slot(slot)
			done.call_deferred(false)
			return
		slot.height_set = _bind(slot.height, _shaders[0])
		slot.tread_set = _bind(slot.tread, _shaders[1])
	var ok := slot.height_set.is_valid() and slot.tread_set.is_valid() and _device.uniform_set_is_valid(slot.height_set) and _device.uniform_set_is_valid(slot.tread_set)
	if data:
		ok = ok and _device.texture_update(slot.height, 0, data.macro) == OK
		ok = ok and _device.texture_update(slot.tread, 0, data.tread) == OK
	else:
		ok = ok and _device.texture_clear(slot.height, Color(0,0,0,0), 0, 1, 0, 1) == OK
		ok = ok and _device.texture_clear(slot.tread, Color(0,0,0,0), 0, 1, 0, 1) == OK
	slot.usable = ok
	if not ok:
		_free_slot(slot)
	done.call_deferred(ok)

func dispatch(slot: Tile.Slot, params: PackedByteArray, span: Vector2i, patches: Array[Tread.Patch]) -> void:
	if _released or not slot.usable:
		return
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipes[0])
	_device.compute_list_bind_uniform_set(list, slot.height_set, 0)
	_device.compute_list_set_push_constant(list, params, params.size())
	_device.compute_list_dispatch(list, ceili(span.x / 8.0), ceili(span.y / 8.0), 1)
	if not patches.is_empty():
		_device.compute_list_bind_compute_pipeline(list, _pipes[1])
		_device.compute_list_bind_uniform_set(list, slot.tread_set, 0)
		for patch in patches:
			_device.compute_list_set_push_constant(list, patch.params, patch.params.size())
			_device.compute_list_dispatch(list, patch.groups.x, patch.groups.y, 1)
	_device.compute_list_end()
	if _first:
		_first = false
		print("DirtLab | first macro + tread dispatch | RG32F 520 / R8 2080")

# Capture a matched pair only for dirty tiles. A forced flush handles shutdown,
# a cold teleport or a driver that cannot enqueue an asynchronous copy.
func capture(slot: Tile.Slot, data: Tile.Snapshot, done: Callable) -> void:
	if _released or not slot.usable:
		done.call_deferred(data)
		return
	var macro_err := _device.texture_get_data_async(slot.height, 0, _copied.bind(data, false, done))
	var tread_err := _device.texture_get_data_async(slot.tread, 0, _copied.bind(data, true, done))
	if macro_err == OK and tread_err == OK and OS.has_environment("GM00_PROBE"):
		print("GM00 ASYNC_ENQUEUED ", data.cell)
	if macro_err != OK:
		_copied(_device.texture_get_data(slot.height, 0), data, false, done)
	if tread_err != OK:
		_copied(_device.texture_get_data(slot.tread, 0), data, true, done)

func _copied(bytes: PackedByteArray, data: Tile.Snapshot, detail: bool, done: Callable) -> void:
	if detail:
		data.tread = bytes
	else:
		data.macro = bytes
	data.copies += 1
	if data.copies == 2:
		if OS.has_environment("GM00_PROBE"):
			print("GM00 READBACK ", data.cell, " ", data.macro.size(), " ", data.tread.size())
		done.call_deferred(data)

func capture_now(slot: Tile.Slot, data: Tile.Snapshot, fence: Semaphore) -> void:
	if not _released and slot.usable:
		data.macro = _device.texture_get_data(slot.height, 0)
		data.tread = _device.texture_get_data(slot.tread, 0)
	fence.post()

func retire(slot: Tile.Slot) -> void:
	if not slot.allocated or not slot.usable:
		return
	slot.usable = false
	if not _released and _spares.size() < SPARES:
		_spares.append(slot)
	else:
		_free_slot(slot)

func _free_slot(slot: Tile.Slot) -> void:
	if not slot.allocated:
		return
	for rid: RID in [slot.height_set, slot.tread_set, slot.height, slot.tread]:
		if rid.is_valid():
			_device.free_rid(rid)
	_allocated -= 1
	_invalidate(slot)

func _invalidate(slot: Tile.Slot) -> void:
	slot.height_set = RID()
	slot.tread_set = RID()
	slot.height = RID()
	slot.tread = RID()
	slot.usable = false
	slot.allocated = false

func release() -> void:
	if _released:
		return
	_released = true
	for slot in _spares:
		_free_slot(slot)
	_spares.clear()
	for rid: RID in _pipes + _shaders:
		if rid.is_valid():
			_device.free_rid(rid)
	_pipes.clear()
	_shaders.clear()
	print("DirtLab | GPU slots after release ", _allocated)
