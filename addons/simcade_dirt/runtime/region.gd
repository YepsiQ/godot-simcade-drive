extends RefCounted

const Tile = preload("res://addons/simcade_dirt/stream/tile.gd")
# All keys are absolute world XZ cells. The host owns its geometry and the
# material used by untouched cells. Returning a negative firmness excludes
# asphalt, bridges and other surfaces from the solver and from stamping.
var id: String
var cells: Rect2i
var material: ShaderMaterial
var ground_at: Callable # Vector2(x,z) -> Vector2(base metres Y, firmness)
var normal_at: Callable # optional Vector2 -> world Vector3
var reference_at: Callable # optional undeformed Jolt surface height in metres
var show_cell: Callable # (Vector2i, ShaderMaterial or null) -> void
var move_window: Callable # optional (Vector2i) -> void
var legacy_folder := ""
var mask: Image
var _mask_tex: ImageTexture
var weather := Vector3.ZERO

func valid() -> bool:
	if mask and (mask.is_empty() or mask.get_format() != Image.FORMAT_RG8):
		return false
	return id.is_valid_identifier() and cells.has_area() and ground_at.is_valid() and show_cell.is_valid() and material != null and material.shader != null

func bounds() -> Vector4:
	return Vector4(cells.position.x, cells.position.y, cells.size.x, cells.size.y) * Tile.SIDE

func bind() -> void:
	material.set_shader_parameter(&"width_m", Tile.SPAN)
	material.set_shader_parameter(&"region_bounds", bounds())
	material.set_shader_parameter(&"weather", weather)
	material.set_shader_parameter(&"use_blend_map", mask != null)
	if mask:
		_mask_tex = ImageTexture.create_from_image(mask)
		material.set_shader_parameter(&"blend_map", _mask_tex)

func unbind() -> void:
	material.set_shader_parameter(&"use_blend_map", false)
	material.set_shader_parameter(&"blend_map", null)
	material.set_shader_parameter(&"region_bounds", Vector4.ZERO)
	material.set_shader_parameter(&"weather", Vector3.ZERO)
	_mask_tex = null

func sample(p: Vector2) -> Vector2:
	if not p.is_finite() or not cells.has_point(Tile.key(p)) or not ground_at.is_valid():
		return Vector2(0.0, -1.0)
	var ground: Vector2 = ground_at.call(p)
	return ground if ground.is_finite() else Vector2(0.0, -1.0)

func normal(p: Vector2) -> Vector3:
	if normal_at.is_valid():
		var n: Vector3 = normal_at.call(p)
		if n.is_finite() and n.y > 0.001:
			return n.normalized()
	return Vector3.UP

func reference_height(p: Vector2, base_y: float) -> float:
	return reference_at.call(p) if reference_at.is_valid() else base_y

# RG8: R interpolates from dry to the selected preset. G is the local
# capacity for standing water. Match bilinear, clamp-to-edge GPU sampling.
func weights(p: Vector2) -> Vector2:
	if not mask:
		return Vector2.ONE
	var size := mask.get_size()
	var uv := (p / Tile.SIDE - Vector2(cells.position)) / Vector2(cells.size)
	var q := (uv * Vector2(size) - Vector2.ONE * 0.5).clamp(Vector2.ZERO, Vector2(size - Vector2i.ONE))
	var a := Vector2i(q)
	var b := (a + Vector2i.ONE).min(size - Vector2i.ONE)
	var top := mask.get_pixelv(a).lerp(mask.get_pixel(b.x, a.y), q.x - a.x)
	var bottom := mask.get_pixel(a.x, b.y).lerp(mask.get_pixelv(b), q.x - a.x)
	var v := top.lerp(bottom, q.y - a.y)
	return Vector2(v.r, v.g)

func wetness(p: Vector2) -> float:
	var pool := weather.z * weights(p).y if weather.z > 0.0 else 0.0
	return maxf(pool, maxf(weather.y, 0.35 * weather.x))
