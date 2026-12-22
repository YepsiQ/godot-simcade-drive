extends RefCounted

const OVERLAY = preload("res://addons/simcade_dirt/contamination/coat.gdshader")
const MUD_PBR_DIR := "res://addons/simcade_dirt/textures/dry_mud_field_001/"
const WIDTH := 2048
const HEIGHT := 1024
const INTERVAL := 0.06
enum Role { BODY, WINDOW, LAMP, RIM, TYRE, EXCLUDE }

static var _pbr_loaded := false
static var _mud_albedo: Texture2D
static var _mud_normal: Texture2D
static var _mud_orh: Texture2D

var enabled := true
var strength := 100
var layers := 7 # Separate bits for dust, mineral deposits and liquid.
var mud_tuning := Vector4(1.6, 1.8, 1.8, 1.0) # stick, large_stain, dirt_rate, mud_density
var mud_material := Vector3(0.86, 1.60, 0.38) # roughness, bump, wetness
var _layered := false
var _richer := false
var _water := Texture2DRD.new()
var _water_image: RID
var _exposure := Vector2.ZERO
var _motion := Vector2.ZERO
var ready := false
var failed := false
var _closed := false
var _root: Node3D
var _pivots: Array[Node3D]
var _bounds := AABB()
var _radius := 0.34
var _axles := Vector4.ZERO
var _texture := Texture2DRD.new()
var _atlas: Texture2D
var _sampler: RID
var _parts := {}
var _elapsed := 0.0
var _sequence := 0
var _surface := -1
var _flux := PackedVector4Array([Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO])

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _image: RID
var _tune_buffer: RID
var _set: RID
var _first_apply := true

func setup(root: Node3D, pivots: Array[Node3D], radius: float, atlas: Texture2D = null,
		layered: bool = false, richer: bool = false) -> void:
	_ensure_mud_pbr()
	_root = root
	_atlas = atlas
	_layered = layered
	_richer = richer
	_pivots = pivots
	_radius = radius
	var first := true
	var parts := root.find_children("*", "MeshInstance3D", true, false)
	for mesh: MeshInstance3D in parts:
		if _role(mesh) == Role.EXCLUDE:
			continue
		var relative := root.global_transform.affine_inverse() * mesh.global_transform
		var box := relative * mesh.get_aabb()
		_bounds = box if first else _bounds.merge(box)
		first = false
	for i in 4:
		var pos := root.to_local(pivots[i].global_position)
		_axles[i] = (pos.z - _bounds.position.z) / _bounds.size.z
	for mesh: MeshInstance3D in parts:
		register_part(mesh)
	var source := FileAccess.get_file_as_string("res://addons/simcade_dirt/contamination/regional.comp" if _layered else "res://addons/simcade_dirt/contamination/deposit.comp")
	if _richer:
		source = source.replace("#version 450", "#version 450\n#define DIRTLAB_06")
	var atlas_rid := RID()
	if _atlas:
		_sequence = randi_range(0, 65520)
		if not _layered:
			source = source.replace("#version 450", "#version 450\n#define ORGANIC_05A")
		atlas_rid = _atlas.get_rid()
	RenderingServer.call_on_render_thread(_initialize.bind(source, atlas_rid))

func _ensure_mud_pbr() -> void:
	if _pbr_loaded:
		return
	_pbr_loaded = true
	var specs := [
		["albedo.jpg", false],
		["normal.jpg", true],
		["orh.png", false],
	]
	var out: Array[Texture2D] = []
	for item in specs:
		var path := ProjectSettings.globalize_path(MUD_PBR_DIR + String(item[0]))
		if not FileAccess.file_exists(path):
			out.append(null)
			continue
		var img := Image.load_from_file(path)
		if not img or img.is_empty():
			out.append(null)
			continue
		if img.get_width() != 1024 or img.get_height() != 1024:
			img.resize(1024, 1024, Image.INTERPOLATE_LANCZOS)
		img.generate_mipmaps(bool(item[1]))
		out.append(ImageTexture.create_from_image(img))
	_mud_albedo = out[0]
	_mud_normal = out[1]
	_mud_orh = out[2]
	if _mud_albedo and _mud_normal and _mud_orh:
		print("MudFXLab00 | SimcadeDirt dry_mud_field_001 PBR 1024x1024 mipmapped loaded")

func set_mud_material(roughness: float, bump: float, wetness: float) -> void:
	var next := Vector3(roughness, bump, wetness)
	if next.is_equal_approx(mud_material):
		return
	mud_material = next
	for pair in _parts.values():
		var mat: ShaderMaterial = pair[0]
		mat.set_shader_parameter(&"mud_roughness", mud_material.x)
		mat.set_shader_parameter(&"mud_bump", mud_material.y)
		mat.set_shader_parameter(&"mud_wetness", mud_material.z)

func _role(part: MeshInstance3D) -> int:
	if part.has_meta(&"soil_role"):
		return int(part.get_meta(&"soil_role"))
	var part_name := String(part.name).to_lower()
	for token in ["interior", "brake", "exhaust", "cabin", "seat"]:
		if part_name.contains(token):
			return Role.EXCLUDE
	if part_name.contains("glass") or part_name.contains("windshield"):
		return Role.WINDOW
	if part_name.contains("light") or part_name.contains("lamp"):
		return Role.LAMP
	if part_name.contains("tire") or part_name.contains("tyre"):
		return Role.TYRE
	if part_name.contains("wheel") or part_name.contains("rim"):
		return Role.RIM
	return Role.BODY

# New panels use the same atlas without needing bespoke UVs or recompiling
# the paint. Wheel meshes use their own rotating pivot. Attach after fitting.
func register_part(part: MeshInstance3D) -> void:
	var role := _role(part)
	if role == Role.EXCLUDE or not part.mesh or _parts.has(part):
		return
	var frame := _root
	var wheel := -1
	for i in 4:
		if _pivots[i].is_ancestor_of(part):
			wheel = i
			frame = _pivots[i]
			break
	var mat := ShaderMaterial.new()
	mat.shader = OVERLAY
	mat.render_priority = 5
	mat.set_shader_parameter(&"to_shell", frame.global_transform.affine_inverse() * part.global_transform)
	mat.set_shader_parameter(&"bounds_min", _bounds.position)
	mat.set_shader_parameter(&"bounds_size", _bounds.size)
	mat.set_shader_parameter(&"radius_m", _radius)
	mat.set_shader_parameter(&"role", role)
	mat.set_shader_parameter(&"corner", wheel)
	mat.set_shader_parameter(&"strength", strength * 0.01)
	mat.set_shader_parameter(&"mud_roughness", mud_material.x)
	mat.set_shader_parameter(&"mud_bump", mud_material.y)
	mat.set_shader_parameter(&"mud_wetness", mud_material.z)
	if _mud_albedo and _mud_normal and _mud_orh:
		mat.set_shader_parameter(&"has_mud_pbr", true)
		mat.set_shader_parameter(&"mud_albedo", _mud_albedo)
		mat.set_shader_parameter(&"mud_normal", _mud_normal)
		mat.set_shader_parameter(&"mud_orh", _mud_orh)
	if _layered:
		mat.set_shader_parameter(&"layered", true)
		mat.set_shader_parameter(&"layers", layers)
		mat.set_shader_parameter(&"wheel_z", Vector2(_axles.x, _axles.z))
	if ready:
		mat.set_shader_parameter(&"deposits", _texture)
		if _layered:
			mat.set_shader_parameter(&"liquid", _water)
	var targets: Array[ShaderMaterial] = []
	for i in part.mesh.get_surface_count():
		var target := part.get_active_material(i) as ShaderMaterial
		if target and target.has_meta("damage_surface"):
			targets.append(target)
	_parts[part] = [mat, part.material_overlay, targets]
	if ready:
		_bind_layer(part,enabled)

func _bind_layer(part: MeshInstance3D, on: bool) -> void:
	var pair: Array = _parts[part]
	if pair[2].is_empty():
		part.material_overlay = pair[0] if on else pair[1]
		return
	for target in pair[2]:
		target.set_shader_parameter("soil_enabled",on)
		for key in ["deposits","liquid","layered","layers","wheel_z","to_shell","bounds_min","bounds_size","role","corner","radius_m","strength"]:
			target.set_shader_parameter(key,pair[0].get_shader_parameter(key) if on else null)

func unregister_part(part: MeshInstance3D) -> void:
	if _parts.has(part):
		if is_instance_valid(part):
			_bind_layer(part,false)
		_parts.erase(part)

func toggle() -> void:
	enabled = not enabled
	_reset_sample()
	for part in _parts:
		if is_instance_valid(part):
			_bind_layer(part,enabled)

func adjust(change: int) -> void:
	strength = clampi(strength + change, 25, 200)
	for pair in _parts.values():
		pair[0].set_shader_parameter(&"strength", strength * 0.01)
		for target in pair[2]:
			target.set_shader_parameter("strength",strength * 0.01)

func switch_layer(bit: int) -> void:
	layers = layers ^ bit
	_reset_sample()
	for pair in _parts.values():
		pair[0].set_shader_parameter(&"layers", layers)
		for target in pair[2]:
			target.set_shader_parameter("layers",layers)

func _reset_sample() -> void:
	_elapsed = 0.0
	_motion = Vector2.ZERO
	_flux.fill(Vector4.ZERO)

func clean() -> void:
	_reset_sample()
	_exposure = Vector2.ZERO
	if ready:
		RenderingServer.call_on_render_thread(_clear)

func advance(dt: float, soil: int, jets: PackedVector4Array, rotation: Vector4, motion: Vector2 = Vector2.ZERO) -> void:
	if not ready or not enabled:
		return
	if soil != _surface:
		_reset_sample()
		_surface = soil
	var step := minf(dt, INTERVAL)
	_elapsed += step
	_motion += motion * step
	for i in 4:
		var j := jets[i]
		_flux[i] += Vector4(1.0, j.y, j.z, j.w) * (j.x * step)
	if _elapsed < INTERVAL:
		return
	# Integrate the actual spray over the interval so low FPS and changes in
	# wheel direction cannot turn the same dose into a per-frame multiplier.
	var params := PackedFloat32Array()
	var axles := _axles
	var mode := soil
	var gain := strength * 0.01
	if _layered:
		# Keep the push block at 128 bytes. Each axle shares one Z coordinate.
		var speed := _motion / _elapsed
		axles = Vector4((_axles.x + _axles.y) * 0.5, (_axles.z + _axles.w) * 0.5, speed.x, speed.y)
		mode = soil | (layers << 3)
		# A clean shell picks up less dirt. Increase collection with actual
		# exposed wheel-seconds, never time parked or time in clean spray.
		var channel := 0 if soil == 0 else 1
		if (soil < 3 or (soil == 4 and (layers & 4) != 0)) and (layers & (1 << channel)) != 0:
			for f in _flux:
				_exposure[channel] += 0.25 * f.x
		if _richer:
			gain *= lerpf(0.88, 1.0, smoothstep(0.2, 4.5, _exposure[channel]))
		else:
			gain *= lerpf(0.78, 1.0, smoothstep(0.2, 5.5, _exposure[channel]))
	for i in 4:
		var f := _flux[i]
		var jet := f / maxf(0.00001, f.x)
		params.append_array(PackedFloat32Array([f.x / _elapsed, jet.y, jet.z, jet.w]))
	for v: Vector4 in [axles, rotation]:
		params.append_array(PackedFloat32Array([v.x, v.y, v.z, v.w]))
	params.append_array(PackedFloat32Array([_bounds.size.x, _bounds.size.y, _bounds.size.z, _radius,
			_elapsed, _sequence, mode, gain]))
	RenderingServer.call_on_render_thread(_apply.bind(params.to_byte_array(), mud_tuning))
	_sequence = (_sequence + 1) % 65521
	_reset_sample()

func _initialize(source: String, atlas_rid: RID) -> void:
	_rd = RenderingServer.get_rendering_device()
	if not _rd:
		_fail.call_deferred("Vulkan RenderingDevice not available.")
		return
	var glsl := RDShaderSource.new()
	glsl.source_compute = source
	var spirv := _rd.shader_compile_spirv_from_source(glsl)
	if not spirv.compile_error_compute.is_empty():
		_fail.call_deferred(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		_fail.call_deferred("Failed to initialize vehicle contamination shader.")
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.width = WIDTH
	fmt.height = HEIGHT
	fmt.usage_bits = (RenderingDevice.TEXTURE_USAGE_STORAGE_BIT |
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)
	_image = _rd.texture_create(fmt, RDTextureView.new())
	if not _image.is_valid() or not _rd.compute_pipeline_is_valid(_pipeline):
		_fail.call_deferred("Failed to create vehicle contamination texture.")
		return
	var binding := RDUniform.new()
	binding.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	binding.binding = 0
	binding.add_id(_image)
	var bindings: Array[RDUniform] = [binding]
	if atlas_rid.is_valid():
		# Borrow the same R8 image used by the airborne sheets. Only the
		# sampler belongs to this compute pass.
		var shared := RenderingServer.texture_get_rd_texture(atlas_rid)
		if not shared.is_valid():
			_fail.call_deferred("Failed to bind shared splash atlas.")
			return
		var options := RDSamplerState.new()
		options.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		options.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		_sampler = _rd.sampler_create(options)
		var patterns := RDUniform.new()
		patterns.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		patterns.binding = 1
		patterns.add_id(_sampler)
		patterns.add_id(shared)
		bindings.append(patterns)
	if _layered:
		fmt.format = RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
		_water_image = _rd.texture_create(fmt, RDTextureView.new())
		if not _water_image.is_valid():
			_fail.call_deferred("Failed to create water/sediment film texture.")
			return
		var film := RDUniform.new()
		film.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
		film.binding = 2
		film.add_id(_water_image)
		bindings.append(film)
		var init_tune := PackedFloat32Array([mud_tuning.x, mud_tuning.y, mud_tuning.z, mud_tuning.w]).to_byte_array()
		_tune_buffer = _rd.uniform_buffer_create(init_tune.size(), init_tune)
		var tune_u := RDUniform.new()
		tune_u.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
		tune_u.binding = 3
		tune_u.add_id(_tune_buffer)
		bindings.append(tune_u)
	_set = _rd.uniform_set_create(bindings, _shader, 0)
	if not _rd.uniform_set_is_valid(_set) or _clear() != OK:
		_fail.call_deferred("Failed to prepare vehicle contamination uniform set.")
		return
	_publish.call_deferred(_image)

func _clear() -> Error:
	if _layered:
		var result := _rd.texture_clear(_water_image, Color(0, 0, 0, 0), 0, 1, 0, 1)
		if result != OK:
			return result
	return _rd.texture_clear(_image, Color(0, 0, 0, 0), 0, 1, 0, 1)

func _publish(rid: RID) -> void:
	if _closed:
		return
	_texture.texture_rd_rid = rid
	if _layered:
		_water.texture_rd_rid = _water_image
	for part in _parts:
		_parts[part][0].set_shader_parameter(&"deposits", _texture)
		if _layered:
			_parts[part][0].set_shader_parameter(&"liquid", _water)
		if enabled and is_instance_valid(part):
			_bind_layer(part,true)
	ready = _texture.texture_rd_rid == rid and (not _layered or _water.texture_rd_rid == _water_image)
	if not ready:
		_fail("Failed to publish vehicle contamination texture.")
		return
	print("DirtLab05 | RGBA16F 2048x1024 | %d vehicle receivers | axles %s" % [_parts.size(), _axles])
	if _layered:
		print("DirtLab05B | shared R8 %s | 32 silhouettes | RG16F film + suspended sediment" % _atlas.get_size())
	elif _atlas:
		print("DirtLab05A | shared R8 splash atlas %s | 4 x 4 silhouettes" % _atlas.get_size())

func _fail(message: String) -> void:
	failed = true
	push_error(message)

func _apply(params: PackedByteArray, tune_vec: Vector4) -> void:
	if _tune_buffer.is_valid():
		var tbytes := PackedFloat32Array([tune_vec.x, tune_vec.y, tune_vec.z, tune_vec.w]).to_byte_array()
		_rd.buffer_update(_tune_buffer, 0, tbytes.size(), tbytes)
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	_rd.compute_list_set_push_constant(list, params, params.size())
	# Alternating vertical pairs transfer liquid in place, one writer per pixel.
	_rd.compute_list_dispatch(list, WIDTH >> 3, (HEIGHT >> 4) + 1 if _layered else HEIGHT >> 3, 1)
	_rd.compute_list_end()
	if _first_apply:
		_first_apply = false
		print("DirtLab05 | vehicle atlas | first exposure / drying dispatch")

func close() -> void:
	if _closed:
		return
	_closed = true
	ready = false
	for part in _parts.keys():
		if is_instance_valid(part):
			unregister_part(part)
	_parts.clear()
	_texture.texture_rd_rid = RID()
	_water.texture_rd_rid = RID()
	RenderingServer.call_on_render_thread(_release)

func _release() -> void:
	if _rd:
		for rid: RID in [_set, _sampler, _pipeline, _shader, _image, _water_image, _tune_buffer]:
			if rid.is_valid():
				_rd.free_rid(rid)
