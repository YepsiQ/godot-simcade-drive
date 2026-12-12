extends RigidBody3D

const Geometry = preload("geometry.gd")
const SIZE := Vector3(2.25, 1.08, 1.6)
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
	var dark := Geometry.material(Color("202e38"))
	var trim := Geometry.material(Color("ffbc36"))
	Geometry.box(self, Vector3.ZERO, SIZE, Geometry.material(Color("30677a")))
	for sign_y: float in [-1.0, 1.0]:
		Geometry.box(self, Vector3(0, sign_y * 0.40, 0), Vector3(2.28, 0.18, 1.64), dark)
		for x: float in [-0.92, 0.92]:
			Geometry.box(self, Vector3(x, sign_y * 0.40, 0), Vector3(0.18, 0.185, 1.65), trim)
	var label := Label3D.new()
	label.text = "%d kg" % roundi(kg)
	label.position.z = 0.81
	label.font_size = 80
	label.pixel_size = 0.005
	add_child(label)

func reset() -> void:
	transform = Transform3D(Basis.IDENTITY, _home)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	sleeping = false
	reset_physics_interpolation()
