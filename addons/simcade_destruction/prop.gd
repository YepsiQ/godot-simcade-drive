extends RigidBody3D

const Geo = preload("res://addons/simcade_destruction/shapes.gd")
enum Kind { CONE, CRATE, SIGN }

var kind: Kind
var released := false
var _origin: Vector3
var _soft_cone := false
var _spin_limit := 12.0
var _boards: Array[MeshInstance3D] = []
var _before := Vector3.ZERO
var _previous := Vector3.ZERO
var _tick := -1

func build(type: Kind, pos: Vector3, modern := false) -> void:
	kind = type
	collision_layer = 8
	collision_mask = 3
	continuous_cd = true
	position = pos
	_origin = pos
	var dark := Geo.finish(Color("232a30"))
	var white := Geo.finish(Color("f6f4e5"))
	match type:
		Kind.CONE:
			_soft_cone = modern
			mass = 3.4 if modern else 2.1
			if modern:
				center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
				center_of_mass = Vector3(0,0.108,0)
				physics_material_override = PhysicsMaterial.new()
				physics_material_override.friction = 0.74
				physics_material_override.bounce = 0.025
				angular_damp = 1.35
				linear_damp = 0.48
			var orange := Geo.finish(Color("ff5316"))
			Geo.box(self, Vector3(0.43, 0.065, 0.43), Vector3.UP*0.033, dark)
			Geo.cylinder(self, 0.164, 0.036, 0.60, Vector3.UP*0.36, orange)
			Geo.cylinder(self, 0.124, 0.102, 0.105, Vector3.UP*0.31, white)
			Geo.cylinder(self, 0.084, 0.063, 0.094, Vector3.UP*0.49, white)
			Geo.hull(self, Vector3(0.4, 0.09, 0.4), Vector3.UP*0.046)
			Geo.hull(self, Vector3(0.17, 0.52, 0.17), Vector3.UP*0.35)
		Kind.CRATE:
			mass = 9.0
			var wood := Geo.finish(Color("bb814e"))
			var pine := Geo.finish(Color("e1b073"))
			for side: float in [-1.0, 1.0]:
				for i in 3:
					_boards.append(Geo.box(self, Vector3(0.84, 0.24, 0.064), Vector3(0,0.15+i*0.26,side*0.39), wood))
				_boards.append(Geo.box(self, Vector3(0.064,0.79,0.71), Vector3(side*0.385,0.407,0), wood))
				_boards.append(Geo.box(self, Vector3(0.84,0.047,0.84), Vector3(0,0.41+side*0.38,0), pine))
				var brace := Geo.box(self, Vector3(1.0,0.092,0.032), Vector3(0,0.41,side*0.434), pine)
				brace.rotation.z = 0.74*side
				_boards.append(brace)
			Geo.hull(self, Vector3(0.84,0.82,0.86),Vector3.UP*0.411)
		Kind.SIGN:
			mass = 6.5
			var metal := Geo.finish(Color("a9b7bf"), 0.65, 0.32)
			Geo.cylinder(self, 0.044, 0.044, 2.38, Vector3.UP*1.19, metal)
			Geo.box(self, Vector3(1.08,0.56,0.065), Vector3.UP*2.03, white)
			Geo.box(self, Vector3(1.01,0.49,0.072), Vector3.UP*2.03, Geo.finish(Color("16508b")))
			Geo.lettering(self, Vector3(0,2.03,0.039), "TEST  →", 0.17, Color.WHITE)
			Geo.hull(self, Vector3(0.108,2.38,0.108),Vector3.UP*1.192)
			Geo.hull(self, Vector3(1.08,0.56,0.075), Vector3.UP*2.03)
			# A stationary socket until struck, without turning the pole into a wall.
			gravity_scale = 0.0
			sleeping = true

func restore() -> void:
	# Only the 04 course's existing rubber cones use this reuse path.
	transform = Transform3D(Basis.IDENTITY,_origin)
	collision_layer = 8
	collision_mask = 3
	released = false
	_spin_limit = 12.0
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_previous = Vector3.ZERO
	_before = Vector3.ZERO
	sleeping = true
	reset_physics_interpolation()

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _soft_cone and released:
		state.angular_velocity = state.angular_velocity.limit_length(_spin_limit)
	_previous = _before
	_before = state.linear_velocity
	_tick = Engine.get_physics_frames()

func prior_velocity(_point: Vector3, tick: int) -> Vector3:
	return _previous if _tick == tick else _before

func struck(direction: Vector3, speed: float, point: Vector3, cone_response := 1.0, _vehicle_mass := 1090.0) -> void:
	if released or speed < 2.2:
		return
	released = true
	collision_layer = 4
	collision_mask = 1
	if _soft_cone:
		# Keep the solver's direction, damp the lightweight rubber base. No
		# extra launch impulse. The lever at the contact tips the cone over.
		var limit := minf(13.0,(0.48+speed*0.235)*cone_response)
		var slide := linear_velocity.slide(Vector3.UP).limit_length(limit)
		var rise := minf(1.45,0.033*speed*cone_response)
		linear_velocity = slide + Vector3.UP*clampf(linear_velocity.y,-0.6,rise)
		_spin_limit = clampf((3.4+speed*0.28)*cone_response,2.5,16.0)
		var arm := point-to_global(center_of_mass)
		var tip := arm.cross(direction*limit)/maxf(0.09,arm.length_squared())
		angular_velocity = angular_velocity.lerp(tip,0.48).limit_length(_spin_limit)
		return
	var kick := clampf(speed*0.58, 1.4, 15.0)
	if kind != Kind.CRATE:
		gravity_scale = 1.0
		sleeping = false
		linear_velocity = linear_velocity.limit_length(19.0) + Vector3.UP*kick*0.22
		apply_impulse(direction*mass*kick*0.24, point - global_position)
		return
	# Each visible board becomes one convex rigid fragment.
	for i in _boards.size():
		var board := _boards[i]
		var shard := RigidBody3D.new()
		shard.collision_layer = 4
		shard.collision_mask = 1
		shard.mass = mass / _boards.size()
		shard.continuous_cd = true
		Geo.hull(shard, (board.mesh as BoxMesh).size)
		get_parent().add_child(shard)
		shard.global_transform = board.global_transform
		board.reparent(shard, true)
		var radial := (shard.global_position - point).normalized()
		shard.linear_velocity = kick*(direction*0.75 + Vector3.UP*(0.23+0.05*(i%4)) + radial*0.41)
		shard.angular_velocity = kick*(radial.cross(direction) + Vector3(0.2,0.12*i-0.5,0.37))
		shard.reset_physics_interpolation()
	queue_free()
