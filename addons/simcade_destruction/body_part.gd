extends "res://addons/simcade_destruction/assembly.gd"

# Extra 02 attachments share Assembly's frozen fields, controller handoff,
# rigid body, inherited point velocity, hinge integrator and repair path.
enum Kind { REAR, LID, DOOR, SKIRT, SPOILER }
var kind: Kind
var side := 0.0
var carried := false
var limits: Vector2
var region: AABB
var dent := Vector4.ZERO # deepest local door load: z, y, depth, fold
var _reach: float
var _swing_params: Vector4

func _init(root: Node3D, controller: RefCounted, index: int, type: Kind, field_01: Field) -> void:
	super(root,controller)
	_snapshot_index = index
	_hood = false
	structural_field = field_01
	kind = type
	side = signf(_bind.origin.x)
	_pivot = _bind.origin
	match kind:
		Kind.REAR:
			_set_geometry(Vector3(0,0.41,1.975),Vector3(1.68,0.44,0.37),8.6,Vector2(27,132),0.55)
			_swing_params = Vector4(0.05,77,0.19,4.0)
		Kind.LID:
			_set_geometry(Vector3(0,0.85,1.865),Vector3(1.14,0.18,0.61),14.0,Vector2(44,185),0.77)
			_axis = Vector3.LEFT
			_swing_params = Vector4(0.16,35,1.14,3.7)
		Kind.DOOR:
			var length := 0.91 if _pivot.z < 0.0 else 0.84
			_set_geometry(_pivot+Vector3(-side*0.04,0.183,length*0.5),Vector3(0.136,1.016,length),23.0,Vector2(25,108),0.52)
			_axis = Vector3.UP*side
			_swing_params = Vector4(0.14,14,1.14,2.1)
		Kind.SKIRT:
			_set_geometry(_pivot,Vector3(0.105,0.102,1.79),3.2,Vector2(14,56),0.72)
			_swing_params = Vector4(0.046,67,0.19,4.6)
		Kind.SPOILER:
			# Unlike the others the bind pose is relative to TrunkLid.
			_set_geometry(_pivot+Vector3(0,0.069,0.025),Vector3(1.43,0.141,0.27),4.3,Vector2(18,83),1.0)
			region.position += _model.position
			region.position.y -= 0.12
			_swing_params = Vector4(0.075,53,0.34,3.1)

func _set_geometry(center: Vector3, size: Vector3, kg: float, load_limits: Vector2, reach: float) -> void:
	_center = center
	_box_size = size
	_mass = kg
	limits = load_limits
	region = AABB(center-size*0.5,size)
	_reach = reach

func load_factor(p: Vector3, normal: Vector3) -> float:
	if state == State.DETACHED or carried:
		return 0.0
	var delta := p-p.clamp(region.position,region.end)
	var lateral := kind in [Kind.DOOR, Kind.SKIRT]
	if lateral:
		if p.x*side < 0.25:
			return 0.0
		delta.y *= 0.78
		delta.z *= 1.48
	elif kind == Kind.LID or kind == Kind.SPOILER:
		delta.y *= 0.80
	var alignment := -side*normal.x if lateral else -normal.z
	return (1.0-smoothstep(0.055,_reach,delta.length()))*clampf(0.35+0.65*alignment,0.10,1.0)

func strike(p: Vector3, force: Vector3, energy: float, threshold: float, car: RigidBody3D,
		field: Field, yard: Node3D) -> void:
	var strength := energy*load_factor(p,force)/threshold
	if strength < 0.12:
		return
	if kind in [Kind.REAR,Kind.SKIRT]:
		_set_flex(clampf(sqrt(strength/75.0),0.0,1.0))
	fatigue += strength
	if state == State.ATTACHED:
		var impact_side := 1.0 if p.x >= 0 else -1.0
		if kind == Kind.REAR:
			_pivot = Vector3(-0.69*impact_side,0.59,1.84)
			_axis = Vector3(-0.14,0.13*impact_side,-impact_side).normalized()
		elif kind == Kind.SKIRT:
			var end := signf(p.z) if absf(p.z)>0.01 else 1.0
			_pivot = _bind.origin+Vector3(0,0.044,-0.78*end)
			_axis = Vector3(0.27*end,side*end,0).normalized()
		elif kind == Kind.SPOILER:
			_pivot = _bind.origin+Vector3(-0.43*impact_side,0,0)
			_axis = Vector3.BACK*impact_side
		if fit_region.has_volume():
			if kind==Kind.REAR:
				_pivot = anchors[0 if impact_side>0 else 1]
			elif kind==Kind.SKIRT:
				_pivot = _center+Vector3(0,_box_size.y*0.36,-signf(p.z-_center.z)*_box_size.z*0.42)
			elif kind==Kind.SPOILER:
				_pivot = _bind.origin+Vector3(-_box_size.x*0.32*impact_side,0,0)
	if fatigue >= limits.x:
		var lever := clampf((p.z-_bind.origin.z)/_box_size.z,0.18,1.0) if kind==Kind.DOOR else 0.55
		_omega = minf(6.2,_omega+sqrt(strength)*(0.22+0.53*lever))
		if fatigue >= limits.y:
			_detach(car,field,yard,force,energy,p)
		else:
			state = State.LOOSE

func step(dt: float, acceleration: Vector3, speed: float) -> void:
	if carried or state==State.DETACHED:
		return
	if _flex>0.0:
		_set_flex(maxf(0.0,_flex-dt*3.6))
	if state != State.LOOSE:
		return
	var arm := _center-_pivot
	var torque := arm.cross(acceleration).dot(_axis)/maxf(0.10,arm.length_squared())
	var rest := _swing_params.x
	if kind == Kind.DOOR:
		# Air drag pulls a free rear edge shut as the car gains speed.
		rest += clampf(-speed*absf(speed)*0.00028,-0.11,0.43)
	_swing(dt,torque,rest,_swing_params.y,_swing_params.z,_swing_params.w)

func _launch(car: RigidBody3D, force: Vector3, energy: float, p: Vector3, inherited: Vector3, hinge_rate: Vector3) -> void:
	var lateral := kind==Kind.DOOR or kind==Kind.SKIRT
	var outward := Vector3.RIGHT*side if lateral else Vector3.BACK
	var kick := clampf(sqrt(energy)*0.17,0.8,5.4)
	var lift := 0.27 if lateral else (0.48 if kind==Kind.REAR else 1.04)
	var axis := _model.global_basis
	var spin := (p-region.get_center()).cross(force)+_axis*0.28
	debris.linear_velocity = inherited+axis*(outward*0.52+force*0.29+Vector3.UP*lift)*kick
	debris.angular_velocity = (car.angular_velocity+hinge_rate*0.38+axis*spin.limit_length(1.0)*kick).limit_length(9.0)

func repair(field: Field) -> void:
	super(field)
	carried = false
	dent = Vector4.ZERO
