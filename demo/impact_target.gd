extends RigidBody3D
## Dynamic weighted test block used in the CollisionGuard Movable Targets lane.

const Geometry = preload("geometry.gd")
const SIZE := Vector3(2.25, 1.08, 1.60)

var _home: Vector3


func _init(at: Vector3, kg: float) -> void:
	_home = at
	position = at
	mass = kg
	continuous_cd = true
	collision_layer = 2
	collision_mask = 3
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.48

	var hull := CollisionShape3D.new()
	var block := BoxShape3D.new()
	block.size = SIZE
	hull.shape = block
	add_child(hull)

	var dark := Geometry.material(Color("1e2933"), 0.55)
	var trim := Geometry.material(Color("ffb830"), 0.40)
	Geometry.box(self, Vector3.ZERO, SIZE, Geometry.material(Color("2b677c"), 0.45))
	for sign_y: float in [-1.0, 1.0]:
		Geometry.box(self, Vector3(0.0, sign_y * 0.40, 0.0), Vector3(2.28, 0.18, 1.64), dark)
		for x: float in [-0.92, 0.92]:
			Geometry.box(self, Vector3(x, sign_y * 0.40, 0.0), Vector3(0.18, 0.185, 1.65), trim)

	var label := Label3D.new()
	label.text = "%d kg" % roundi(kg)
	label.position = Vector3(0.0, 0.0, 0.81)
	label.font_size = 76
	label.pixel_size = 0.0052
	label.outline_size = 10
	label.modulate = Color("f6f8fa")
	label.outline_modulate = Color("131b23")
	add_child(label)


func reset() -> void:
	transform = Transform3D(Basis.IDENTITY, _home)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = false
	reset_physics_interpolation()
