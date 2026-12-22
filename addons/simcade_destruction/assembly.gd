extends RefCounted

const SlotController = preload("res://addons/simcade_mods/front_bumper_slot_controller.gd")
const Field = preload("res://addons/simcade_destruction/dent_field.gd")
enum State { ATTACHED, LOOSE, DETACHED }
const LABEL := ["Attached", "Loose", "Detached"]

# A slot owns a single hierarchy, its rest-space shaders and one proxy.
# The hierarchy moves, it is never cloned or swapped back on separation.
var owner08: Node3D
var state := State.ATTACHED
var materials: Array[ShaderMaterial] = []
var mount: Node3D
var _bind: Transform3D
var _controller
var _mass: float
var _box_size: Vector3
var debris: RigidBody3D
var fatigue := 0.0
var _model: Node3D
var _snapshot_index: int
var structural_field: Field
var _hood: bool
var fit_region := AABB()
var anchors := []
var _center: Vector3
var _pivot: Vector3
var _axis: Vector3
var _angle := 0.0
var _omega := 0.0
var _flex := 0.0

func _init(root: Node3D, controller: RefCounted = null) -> void:
	mount = root
	_model = mount.get_parent()
	_bind = mount.transform
	_controller = controller
	_hood = controller == null
	_mass = 16.0 if _hood else 8.5
	_box_size = Vector3(1.28, 0.106, 1.13) if _hood else Vector3(1.67, 0.48, 0.35)
	_snapshot_index = Field.HOOD if _hood else Field.BUMPER
	_center = Vector3(0, 0.8, -1.47) if _hood else Vector3(0, 0.44, -1.99)


func _set_flex(value: float) -> void:
	_flex = value
	for m in materials:
		m.set_shader_parameter("flex", value)

func strike(p: Vector3, force: Vector3, energy: float, threshold: float, car: RigidBody3D,
		field: Field, yard: Node3D) -> void:
	if state == State.DETACHED:
		return
	# Load reaches the latch from the neighbouring header even on a low hit.
	var region := AABB(Vector3(-0.86, 0.15, -2.25), Vector3(1.72, 0.60, 0.62))
	if _hood:
		region = AABB(Vector3(-0.67, 0.62, -2.09), Vector3(1.34, 0.29, 1.19))
	if fit_region.has_volume():
		region = fit_region
	var distance := p.distance_to(p.clamp(region.position, region.end))
	var load := 1.0 - smoothstep(0.04, 0.74 if _hood else 0.51, distance)
	load *= clampf(0.48 + 0.52 * force.z + 0.25 * absf(force.y), 0.25, 1.0)
	if load < 0.005:
		return
	var strength := energy * load / threshold
	if not _hood:
		_set_flex(clampf(sqrt(energy / 95.0) * load, 0.0, 1.0))
	fatigue += strength
	if state == State.ATTACHED:
		var side := 1.0 if p.x >= 0 else -1.0
		_axis = Vector3.RIGHT if _hood else Vector3(0.1, -0.16 * side, -side).normalized()
		_pivot = Vector3(0, 0.9, -0.9) if _hood else Vector3(-0.72 * side, 0.63, -1.81)
		if fit_region.has_volume():
			_pivot = _bind.origin if _hood else anchors[0 if side>0 else 1]
	_omega = minf(_omega + sqrt(strength) * (0.45 if _hood else 0.29), 6.0)
	if fatigue >= (218.0 if _hood else 135.0):
		_detach(car, field, yard, force, energy, p)
	elif fatigue >= (57.0 if _hood else 28.0):
		state = State.LOOSE
	else:
		_omega = 0.0

func step(dt: float, acceleration: Vector3, speed: float) -> void:
	if state == State.DETACHED:
		return
	if _flex > 0.0:
		_set_flex(maxf(0.0, _flex - dt*3.6))
	if state != State.LOOSE:
		return
	# One remaining attachment. Integrate torsion, gravity, inertial torque
	# and (on the hood) speed-dependent airflow in the moving car frame.
	var arm := _center - _pivot
	var torque := arm.cross(acceleration).dot(_axis) / maxf(arm.length_squared(), 0.15)
	var equilibrium := 0.115 + minf(0.53, speed*speed*0.00052) if _hood else 0.055
	var spring := 43.0 if _hood else 79.0
	var limit := 1.16 if _hood else 0.21
	_swing(dt,torque,equilibrium,spring,limit,3.8)

func _swing(dt: float, torque: float, equilibrium: float, spring: float, limit: float, damping: float) -> void:
	_omega += dt * (clampf(torque, -86.0, 86.0) + spring*(equilibrium - _angle) - damping*_omega)
	_angle += _omega*dt
	if _angle < 0.0 or _angle > limit:
		_omega *= -0.32
		_angle = clampf(_angle, 0.0, limit)
	var turn := Basis(_axis, _angle)
	mount.transform = Transform3D(turn, _pivot - turn*_pivot) * _bind

func _detach(car: RigidBody3D, field: Field, yard: Node3D, force: Vector3, energy: float, p: Vector3) -> void:
	state = State.DETACHED
	if owner08 and owner08.lod==2:
		park_missing()
		return
	var frozen := field.freeze_part(_snapshot_index)
	if structural_field:
		var plastic := structural_field.freeze_part(_snapshot_index)
		for m in materials:
			m.set_shader_parameter("plastic_field",plastic)
	for m in materials:
		m.set_shader_parameter("dents", frozen)
	var world_center := mount.to_global(_bind.affine_inverse() * _center)
	var basis := mount.global_basis.orthonormalized()
	var hinge_rate := _model.global_basis * (_axis * _omega)
	var inherited := car.linear_velocity + car.angular_velocity.cross(world_center - car.to_global(car.center_of_mass))
	inherited += hinge_rate.cross(world_center - _model.to_global(_pivot)).limit_length(4.0)
	if owner08:
		debris = owner08.pool.lend(owner08,self)
	else:
		debris = preload("res://addons/simcade_destruction/contact_actor.gd").new() if car.get("sounds") else RigidBody3D.new()
	debris.name = "Free_" + String(mount.name)
	debris.mass = _mass
	debris.collision_layer = 4
	debris.collision_mask = 1
	debris.continuous_cd = true
	debris.angular_damp = 0.37
	debris.physics_material_override = PhysicsMaterial.new()
	debris.physics_material_override.bounce = 0.28
	debris.physics_material_override.friction = 0.56
	var shape := (debris.get_child(0) as CollisionShape3D) if owner08 else CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = _box_size
	shape.shape = box
	if not owner08:
		debris.add_child(shape)
	yard.add_child(debris)
	debris.global_transform = Transform3D(basis, world_center)
	if _controller:
		# Let the canonical slot owner move its active node. Replace the viewer's
		# display-only offset with the exact hinge pose before the next draw.
		var pose := mount.global_transform
		_controller.detached_world_holder = debris
		_controller.set_detached(true)
		mount.global_transform = pose
	else:
		mount.reparent(debris, true)
	_launch(car,force,energy,p,inherited,hinge_rate)
	debris.reset_physics_interpolation()

func _launch(car: RigidBody3D,force: Vector3,energy: float,p: Vector3,inherited: Vector3,hinge_rate: Vector3) -> void:
	var kick := clampf(sqrt(energy)*0.21, 0.7, 6.6)
	var outward := (_model.global_basis * force).normalized()
	var up := _model.global_basis.y
	var side := -1.0 if p.x < 0.0 else 1.0
	debris.linear_velocity = inherited + kick*(outward*0.68 + up*(1.15 if _hood else 0.55)
		+ _model.global_basis.x*side*(0.26 + absf(p.x)*0.23))
	var spin := (p - _center).cross(force) + Vector3(0.37 if _hood else -0.48, 0.14*side, 0.28*side)
	debris.angular_velocity = car.angular_velocity + hinge_rate*0.48 + _model.global_basis * spin.limit_length(1.0)*kick*1.65

func park_missing() -> void:
	state = State.DETACHED
	if _controller:
		_controller.detached_world_holder = owner08.parking
		_controller.set_detached(true)
	else:
		mount.reparent(owner08.parking,false)

func repair(field: Field) -> void:
	if state==State.DETACHED:
		if _controller:
			_controller.set_detached(false)
			_controller.detached_world_holder = owner08.get_parent() if owner08 else debris.get_parent()
		else:
			mount.reparent(_model, false)
		if debris:
			if owner08:
				owner08.pool.recycle(debris)
			else:
				debris.queue_free()
		debris = null
	state = State.ATTACHED
	fatigue = 0.0
	_angle = 0.0
	_omega = 0.0
	mount.transform = _bind
	mount.reset_physics_interpolation()
	_set_flex(0.0)
	for m in materials:
		m.set_shader_parameter("dents", field.textures[Field.LIVE])
		if structural_field:
			m.set_shader_parameter("plastic_field",structural_field.textures[Field.LIVE])
