extends RefCounted

const Suspension = preload("res://addons/simcade_drive/suspension.gd")
const Telemetry = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
# 5.86 mm per texel on the 72 m pad. One byte per height sample.
const SIZE := 12288
const MARGIN := 0.132

class Patch:
	var params: PackedByteArray
	var local_params: PackedFloat32Array
	var groups: Vector2i
	var wheel_index: int

var texture := Texture2DRD.new()
var radii := Vector4.ONE * Suspension.RADIUS
var streamed := false
var _pitch: float
var _half: float
var _last_spin := Vector4.ZERO
var _forward := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])

# Owned by the main RenderingDevice, just like the macro field.
var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _set: RID
var image: RID

func _init(width: float) -> void:
	_pitch = width / SIZE
	_half = width * 0.5

func begin_contact(i: int, wheel: Telemetry.Wheel, forward: Vector2) -> void:
	_last_spin[i] = wheel.spin_rad
	_forward[i] = forward

func arc_delta(i: int, angle: float) -> float:
	return -angle_difference(_last_spin[i], angle) * radii[i]

func make_patch(i: int, wheel: Telemetry.Wheel, a: Vector2, p: Vector2,
		forward: Vector2, shear: Vector3, load_factor: float) -> Patch:
	var prev := _forward[i]
	if prev.dot(forward) < -0.9:
		prev = forward
	var cmd := Patch.new()
	cmd.wheel_index = i
	var args := PackedFloat32Array([
		a.x, a.y, p.x, p.y,
		prev.x, prev.y, forward.x, forward.y,
		-_last_spin[i] * radii[i], arc_delta(i, wheel.spin_rad), TAU * radii[i], load_factor,
		shear.x, shear.y, shear.z, i * 0.213,
		0.0, 0.0, _pitch, _half,
	])
	if streamed:
		cmd.local_params = args
	else:
		var low := Vector2i(((a.min(p) + Vector2.ONE * (_half - MARGIN)) / _pitch).floor()).clampi(0, SIZE)
		var high := Vector2i(((a.max(p) + Vector2.ONE * (_half + MARGIN)) / _pitch).ceil()).clampi(0, SIZE)
		cmd.groups = Vector2i(ceili((high.x - low.x) / 8.0), ceili((high.y - low.y) / 8.0))
		args[16] = low.x
		args[17] = low.y
		cmd.params = args.to_byte_array()
	begin_contact(i, wheel, forward)
	return cmd

func initialize(rd: RenderingDevice, source: String) -> String:
	_rd = rd
	var glsl := RDShaderSource.new()
	glsl.source_compute = source
	var spirv := rd.shader_compile_spirv_from_source(glsl)
	if not spirv.compile_error_compute.is_empty():
		return spirv.compile_error_compute
	_shader = rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		return "Lastik izi compute shader oluşturulamadı."
	_pipeline = rd.compute_pipeline_create(_shader)
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R8_UNORM
	fmt.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	fmt.width = SIZE
	fmt.height = SIZE
	fmt.usage_bits = (RenderingDevice.TEXTURE_USAGE_STORAGE_BIT |
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT)
	image = rd.texture_create(fmt, RDTextureView.new())
	if not image.is_valid() or not rd.compute_pipeline_is_valid(_pipeline):
		return "Lastik dişi yükseklik dokusu oluşturulamadı."
	var binding := RDUniform.new()
	binding.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	binding.binding = 0
	binding.add_id(image)
	_set = rd.uniform_set_create([binding], _shader, 0)
	if not rd.uniform_set_is_valid(_set):
		return "Lastik dişi dokusu başlatılamadı."
	return ""

func clear() -> Error:
	return _rd.texture_clear(image, Color(0, 0, 0, 0), 0, 1, 0, 1)

func dispatch(list: int, patches: Array[Patch]) -> void:
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _set, 0)
	for cmd in patches:
		if cmd.groups.x > 0 and cmd.groups.y > 0:
			_rd.compute_list_set_push_constant(list, cmd.params, cmd.params.size())
			_rd.compute_list_dispatch(list, cmd.groups.x, cmd.groups.y, 1)

func release() -> void:
	for rid: RID in [_set, _pipeline, _shader, image]:
		if rid.is_valid():
			_rd.free_rid(rid)
