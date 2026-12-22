extends MeshInstance3D
## Lightweight procedural tire skid and loose-surface track ribbon renderer.
## Purely visual; reads wheel contact points, normals, and slip telemetry.

const Body = preload("res://addons/simcade_drive/simcade_body.gd")
const MAX_QUADS := 720
const HALF_WIDTH := 0.115
const LIFT_Y := 0.014

var _mesh := ImmediateMesh.new()
var _quads: Array[Dictionary] = []
var _last_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _last_active: Array[bool] = [false, false, false, false]
var _dirty: bool = false


func _ready() -> void:
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = false
	material_override = mat


func clear_marks() -> void:
	_quads.clear()
	_last_active.fill(false)
	_mesh.clear_surfaces()
	_dirty = false


func sample(car: Body) -> void:
	if DisplayServer.get_name() == "headless" or car == null:
		return
	var data := car.telemetry
	var speed := data.ground_mps
	var basis := car.global_basis
	for i: int in 4:
		var w := data.wheels[i]
		var slip_deg := rad_to_deg(absf(w.slip_angle))
		var slipping := (
			w.grounded
			and (
				(speed > 3.5 and slip_deg > 10.5)
				or (speed > 2.0 and absf(w.slip_ratio) > 0.24)
				or (data.burnout and i >= 2 and absf(w.spin_rate) > 10.0)
				or (speed > 4.0 and w.soil_softness > 0.35 and (slip_deg > 5.0 or absf(w.slip_ratio) > 0.10))
			)
		)
		if not slipping:
			_last_active[i] = false
			continue
		var pos := w.point + w.normal * LIFT_Y
		if _last_active[i]:
			var delta := pos - _last_pos[i]
			var dist := delta.length()
			if dist < 0.18:
				continue
			if dist > 2.2:
				_last_pos[i] = pos
				continue
			var side := delta.cross(w.normal).normalized()
			if side.length_squared() < 0.01:
				side = basis.x
			var intensity := clampf(
				maxf((slip_deg - 9.0) / 18.0, absf(w.slip_ratio) * 1.4),
				0.28,
				0.82,
			)
			var col := _surface_tint(w.surface_name, intensity)
			_quads.append({
				"a": _last_pos[i] - side * HALF_WIDTH,
				"b": _last_pos[i] + side * HALF_WIDTH,
				"c": pos + side * HALF_WIDTH,
				"d": pos - side * HALF_WIDTH,
				"color": col,
			})
			if _quads.size() > MAX_QUADS:
				_quads.pop_front()
			_dirty = true
		_last_pos[i] = pos
		_last_active[i] = true

	if _dirty:
		_rebuild()
		_dirty = false


func _surface_tint(surface_name: String, alpha: float) -> Color:
	if "Mud" in surface_name:
		return Color(0.20, 0.13, 0.08, alpha * 0.90)
	if "Gravel" in surface_name or "Dirt" in surface_name:
		return Color(0.45, 0.33, 0.21, alpha * 0.72)
	if "Ice" in surface_name:
		return Color(0.84, 0.94, 1.0, alpha * 0.50)
	if "Wet" in surface_name:
		return Color(0.06, 0.08, 0.10, alpha * 0.55)
	return Color(0.05, 0.05, 0.06, alpha * 0.78)


func _rebuild() -> void:
	_mesh.clear_surfaces()
	if _quads.is_empty():
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var total := float(_quads.size())
	for idx: int in _quads.size():
		var q: Dictionary = _quads[idx]
		var fade := clampf(float(idx + 1) / maxf(1.0, total * 0.22), 0.0, 1.0)
		var col: Color = q.color
		col.a *= fade
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(q.a)
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(q.b)
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(q.c)
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(q.a)
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(q.c)
		_mesh.surface_set_color(col)
		_mesh.surface_add_vertex(q.d)
	_mesh.surface_end()
