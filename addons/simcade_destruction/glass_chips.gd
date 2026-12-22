extends MultiMeshInstance3D

# Visual fragments only. A bounded pool with ballistic motion and a dissipative
# asphalt bounce; no new collision bodies can reach a wheel or alter a car.
const MAX_CHIPS := 144
class Chip:
	var pos: Vector3
	var vel: Vector3
	var spin: Vector3
	var angle := Vector3.ZERO
	var size: Vector3
	var life: float
var _chips: Array[Chip] = []
var _rng := RandomNumberGenerator.new()
var total := 0

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	var shape := PrismMesh.new()
	shape.size = Vector3.ONE
	shape.left_to_right = 0.32
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.62,0.85,0.92,0.69)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.32
	glass.roughness = 0.16
	glass.emission_enabled = true
	glass.emission = Color(0.19,0.28,0.32)
	shape.material = glass
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = shape
	multimesh.instance_count = MAX_CHIPS
	multimesh.visible_instance_count = 0
	_rng.randomize()

func burst(start: Vector3, normal: Vector3, velocity: Vector3, count: int) -> void:
	for i in mini(count,MAX_CHIPS-_chips.size()):
		var chip := Chip.new()
		var s := _rng.randf_range(0.010,0.039)
		chip.size = Vector3(s,s*_rng.randf_range(0.4,1.4),s*0.13)
		chip.pos = start
		chip.vel = velocity*0.61 + normal*_rng.randf_range(-2.0,3.5) + Vector3(
			_rng.randf_range(-2.5,2.5),_rng.randf_range(0.2,4.0),_rng.randf_range(-2.5,2.5))
		chip.spin = Vector3(_rng.randf_range(-22,22),_rng.randf_range(-28,28),_rng.randf_range(-30,30))
		chip.life = _rng.randf_range(0.85,1.75)
		_chips.append(chip)
		total += 1

func step(dt: float) -> void:
	if _chips.is_empty():
		return
	for i in range(_chips.size()-1,-1,-1):
		var chip := _chips[i]
		chip.life -= dt
		if chip.life<=0.0:
			_chips.remove_at(i)
			continue
		chip.vel.y -= 9.81*dt
		chip.vel *= exp(-0.51*dt)
		chip.pos += chip.vel*dt
		chip.angle += chip.spin*dt
		if chip.pos.y<0.014:
			chip.pos.y = 0.014
			chip.vel *= Vector3(0.65,-0.24,0.65)
			chip.spin *= 0.46
	multimesh.visible_instance_count = _chips.size()
	for i in _chips.size():
		var chip := _chips[i]
		var rot := Basis.from_euler(chip.angle).scaled_local(chip.size*minf(1,chip.life*5.0))
		multimesh.set_instance_transform(i,Transform3D(rot,chip.pos))

func clear() -> void:
	_chips.clear()
	total = 0
	multimesh.visible_instance_count = 0
