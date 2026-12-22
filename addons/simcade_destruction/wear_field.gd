extends RefCounted

# One atlas per car. Draw calls for different panels never write the same
# texel. A detached assembly keeps its own tile until repair.
const TILE := 512
const SIZE := TILE*4
var texture := Texture2DRD.new()
var failed := false
var ready := false
var managed := false
var journal := preload("res://addons/simcade_destruction/runtime08/journal.gd").new()
var lod := 0
var resolution := SIZE
var _size := SIZE
var _pending: Array[PackedFloat32Array] = []
var stamps := 0
var _closed := false
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _image: RID
var _set: RID

func start() -> void:
	var source := FileAccess.get_file_as_string("res://addons/simcade_destruction/wear.comp")
	RenderingServer.call_on_render_thread(_create.bind(source))

func _create(source: String) -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		_fail.call_deferred("RenderingDevice bulunamadı.")
		return
	var glsl := RDShaderSource.new()
	glsl.source_compute = source
	var spirv := _rd.shader_compile_spirv_from_source(glsl)
	if not spirv.compile_error_compute.is_empty():
		_fail.call_deferred(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)
	_allocate(512 if managed else SIZE)
	_publish.call_deferred()

func _allocate(side: int) -> void:
	_size = side
	var fmt := RDTextureFormat.new()
	fmt.width = side
	fmt.height = side
	fmt.format = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
	_image = _rd.texture_create(fmt,RDTextureView.new())
	if not _image.is_valid() or not _rd.compute_pipeline_is_valid(_pipeline):
		_fail.call_deferred("Yüzey hasarı atlası oluşturulamadı.")
		return
	_clear()
	var binding := RDUniform.new()
	binding.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	binding.add_id(_image)
	_set = _rd.uniform_set_create([binding],_shader,0)
	if not _rd.uniform_set_is_valid(_set):
		_fail.call_deferred("Yüzey compute bağlantısı kurulamadı.")
		return

func _fail(message: String) -> void:
	failed = true
	push_error(message)

func _publish(old := RID()) -> void:
	if not _closed:
		resolution = _size
		texture.texture_rd_rid = _image
	if old.is_valid():
		RenderingServer.call_on_render_thread(_dispose.bind(old))
	if _closed:
		return
	ready = texture.texture_rd_rid == _image
	if not ready:
		_fail("Yüzey dokusu bağlanamadı.")

func stamp(batch: Array[PackedFloat32Array]) -> void:
	if batch.is_empty():
		return
	stamps += batch.size()
	if managed and lod>0:
		_pending.append_array(batch)
		if _pending.size()>=48:
			flush()
	else:
		RenderingServer.call_on_render_thread(_record.bind(batch,lod))

func flush() -> void:
	if not _pending.is_empty():
		RenderingServer.call_on_render_thread(_record.bind(_pending,lod))
		_pending = []

func set_lod(level: int) -> void:
	if level==lod:
		return
	flush()
	lod = level
	if stamps:
		RenderingServer.call_on_render_thread(_resize.bind(512 if level==2 else SIZE))

func _dispose(old: RID) -> void:
	_rd.free_rid(old)

func _resize(side: int) -> void:
	if _size==side:
		return
	var old := _image
	_rd.free_rid(_set)
	_allocate(side)
	_replay()
	_publish.call_deferred(old)

func _replay() -> void:
	if journal.length:
		var pixels := journal.pixels()
		if _size!=SIZE:
			var img := Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RGBA8,pixels)
			img.resize(_size,_size,Image.INTERPOLATE_BILINEAR)
			pixels = img.get_data()
		_rd.texture_update(_image,0,pixels)
	for batch in journal.records:
		_dispatch(batch)

func _record(batch: Array[PackedFloat32Array], level: int) -> void:
	if managed:
		_resize(512 if level==2 else SIZE)
	_dispatch(batch)
	if managed:
		journal.records.append(batch)
		if journal.records.size()>=128:
			_resize(SIZE)
			journal.fold(_rd,_image,SIZE*SIZE*4)
			if level==2:
				_resize(512)

func restore_log(data: Dictionary, count: int) -> void:
	stamps = count
	RenderingServer.call_on_render_thread(_restore.bind(data,lod))

func _restore(data: Dictionary, level: int) -> void:
	journal.load_data(data)
	var side := 512 if level==2 or journal.records.is_empty() and not journal.length else SIZE
	if side==_size:
		_replay()
	else:
		_resize(side)

func _dispatch(batch: Array) -> void:
	var step := 8.0*SIZE/_size
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list,_pipeline)
	_rd.compute_list_bind_uniform_set(list,_set,0)
	for stroke in batch:
		_rd.compute_list_set_push_constant(list,stroke.to_byte_array(),64)
		_rd.compute_list_dispatch(list,ceili(stroke[14]/step)-floori(stroke[12]/step),ceili(stroke[15]/step)-floori(stroke[13]/step),1)
	_rd.compute_list_end()

func clear() -> void:
	stamps = 0
	_pending = []
	RenderingServer.call_on_render_thread(_reset_atlas)

func _reset_atlas() -> void:
	journal.reset()
	if managed and _size!=512:
		_resize(512)
	else:
		_clear()

func _clear() -> void:
	if _rd.texture_clear(_image,Color(0,0,0,0),0,1,0,1)!=OK:
		_fail.call_deferred("Yüzey dokusu temizlenemedi.")

func close() -> void:
	_closed = true
	ready = false
	texture.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_release)

func _release() -> void:
	for rid: RID in [_set,_pipeline,_shader,_image]:
		if rid.is_valid():
			_rd.free_rid(rid)
