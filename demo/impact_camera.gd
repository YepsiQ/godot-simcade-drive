extends Camera3D

const Guard = preload("res://addons/simcade_drive/collision_guard.gd")
var _trauma: float = 0.0
var _age: float = 0.0
var _direction: Vector3
@onready var _base_fov: float = fov

func on_impact(hit: Guard.Impact) -> void:
	var strength := smoothstep(1.5, 42.0, hit.delta_v.length())
	if strength < _trauma * 0.5:
		return
	_direction = -hit.delta_v.normalized()
	_trauma = minf(1.0, strength + 0.25 * _trauma)
	_age = 0.0

func reset() -> void:
	_trauma = 0.0
	_age = 0.0
	fov = _base_fov

func follow(frame: Transform3D, offset: Vector3, look_ahead: float, delta: float) -> void:
	# Ufku yatay tut. Tüm sapmalar her karede takip pozuna yeniden eklenir.
	var heading := Basis(Vector3.UP, frame.basis.get_euler().y)
	global_position = frame.origin + heading * offset
	look_at(frame.origin + heading * Vector3(0.0, 0.54, -look_ahead))
	if _trauma <= 0.0:
		fov = _base_fov
		return
	var side := _direction.dot(heading.x)
	var kick := _trauma * exp(-9.0 * _age)
	var shake := _trauma * _trauma
	var wave := Vector3(sin(_age * 87.0), cos(_age * 111.0), sin(_age * 69.0))
	global_position += _direction * (0.38 * kick) + heading * wave * (0.085 * shake)
	rotate_object_local(Vector3.RIGHT, -0.024 * kick + wave.y * 0.017 * shake)
	rotate_object_local(Vector3.BACK, side * 0.056 * kick + wave.z * 0.024 * shake)
	fov = _base_fov + 4.5 * kick
	_age += delta
	_trauma = move_toward(_trauma, 0.0, 2.25 * delta)
