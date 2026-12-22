extends "res://addons/simcade_destruction/debris.gd"

# A cell owns the assemblies and lends rigid bodies to their authored sections.
# No simulated fragments are created for dust, sparks or small wood splinters.
const Geo = preload("res://addons/simcade_destruction/shapes.gd")
enum Kind { FENCE, GUARD, SIGN, LIGHT, BIN, CRATE, PALLET, CONCRETE, BENCH }
enum Phase { WHOLE, YIELDED, LOOSE, BROKEN }

class Section:
	var node: Node3D
	var collider: CollisionShape3D
	var home: Transform3D
	var kg: float
	var debris: RigidBody3D

var kind: Kind
var phase := Phase.WHOLE
var sections: Array[Section] = []
var cell: Node3D
var home: Transform3D
var joints := 0.0
var accumulated := 0.0
var socket := false
var lamp: OmniLight3D
var bulb: StandardMaterial3D
var _next_contact := {}
var _pin := false
var _queued := false
var _birth := 0
var _chain_stamp := -1000
var _total := 0.0
var _pivot := Vector3.UP*0.43

func configure(type: Kind, pose: Transform3D, joint_ns: float, friction: float, mounted: bool) -> void:
	kind = type
	home = pose
	transform = pose
	joints = joint_ns
	socket = mounted
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = friction
	physics_material_override.bounce = 0.018 if type==Kind.CONCRETE else 0.055
	continuous_cd = true
	max_contacts_reported = 8
	angular_damp = 0.51
	linear_damp = 0.09
	speed_limit = 8.5 if type==Kind.CONCRETE else 24.0
	spin_limit = 3.6 if type==Kind.CONCRETE else 9.0
	lift_limit = 1.0 if type==Kind.CONCRETE else 3.9

func section(kg: float, size: Vector3, center: Vector3) -> Node3D:
	var s := Section.new()
	s.kg = kg
	_total += kg
	s.node = Node3D.new()
	add_child(s.node)
	s.home = Transform3D(Basis.IDENTITY,center)
	s.node.transform = s.home
	s.collider = Geo.hull(self,size,center)
	sections.append(s)
	return s.node

func reset() -> void:
	_birth += 1
	unlisten()
	_queued = false
	_next_contact.clear()
	_chain_stamp = -1000
	accumulated = 0
	_pin = false
	phase = Phase.WHOLE
	transform = home
	for s in sections:
		if s.debris:
			s.node.reparent(self,false)
			cell.recycle(s.debris)
			s.debris = null
		s.node.transform = s.home
		s.collider.transform = s.home
		s.collider.disabled = false
	mass = _total
	collision_layer = 8
	collision_mask = 1|2|4|8|16
	gravity_scale = 0.0 if socket else 1.0
	seed_motion(Vector3.ZERO,Vector3.ZERO)
	sleeping = true
	reset_physics_interpolation()
	lighting(cell.night)

func lighting(night: bool) -> void:
	if lamp:
		lamp.visible = night and phase<Phase.LOOSE
		bulb.emission_enabled = lamp.visible

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if _pin:
		# A yielded socket holds the foot while gravity topples the shaft.
		# Release if the next impact tears it too far from the mounting.
		var delta := home.origin-state.transform.origin
		if delta.length()>0.45:
			_pin = false
		else:
			var arm := -(state.transform.basis*state.center_of_mass_local)
			var foot_speed := state.linear_velocity+state.angular_velocity.cross(arm)
			state.apply_force(((delta*200.0-foot_speed*19.0)*mass).limit_length(mass*110.0),Vector3.ZERO)
	if not _queued and phase!=Phase.BROKEN:
		var tick := Engine.get_physics_frames()
		for i in state.get_contact_count():
			var other := state.get_contact_collider_object(i) as RigidBody3D
			# The car's own grouped contact already calls struck().
			if not other or other.has_method("reset_history"):
				continue
			var id := other.get_instance_id()
			var last: int = _next_contact.get(id,-1000)
			_next_contact[id] = tick
			if tick-last<9:
				continue
			var point := state.get_contact_local_position(i)
			var normal := state.get_contact_local_normal(i).normalized()
			var incoming := state.get_contact_collider_velocity_at_position(i)
			if other.has_method("prior_velocity"):
				incoming = other.prior_velocity(point,tick)
			var closing := (incoming-prior_velocity(point,tick)).dot(normal)
			if closing>1.2:
				_queued = true
				_receive.call_deferred(normal,closing,point,other.mass,true,_birth)
				break
	super(state)

func struck(direction: Vector3, speed: float, point: Vector3, _cone_gain := 1.0, vehicle_mass := 1090.0) -> void:
	_receive(direction,speed,point,vehicle_mass,false,_birth)

func _receive(direction: Vector3, speed: float, point: Vector3, other_mass: float, chain: bool, birth: int) -> void:
	if birth!=_birth or phase==Phase.BROKEN:
		return
	_queued = false
	var impulse := speed*mass*other_mass/(mass+other_mass)
	var ratio: float = impulse/(joints*cell.settings.durability)
	if cell.settings.sounds:
		cell.settings.sounds.environment(kind,point,speed,mass,ratio)
		if not _sink:
			observe(cell.settings.sounds,_surface())
	if chain:
		var tick := Engine.get_physics_frames()
		if tick-_chain_stamp>9:
			cell.chains += 1
		_chain_stamp = tick
	if phase==Phase.WHOLE:
		cell.impacts += 1
	accumulated += ratio
	var gain: float = cell.settings.debris_gain
	var pole := kind in [Kind.SIGN,Kind.LIGHT]
	var turn := Vector3.UP.cross(global_basis.inverse()*direction).normalized()
	if socket and phase<Phase.LOOSE and accumulated<0.74:
		# The socket absorbs the low-speed impulse. A permanent kink is
		# measured from its original axis instead of accumulating rotations.
		phase = Phase.YIELDED
		global_transform = home
		if pole:
			_bend(turn,0.55*accumulated)
		seed_motion(Vector3.ZERO,Vector3.ZERO)
		sleeping = true
		return
	gravity_scale = 1.0
	sleeping = false
	if pole:
		_bend(turn,minf(accumulated*0.26,0.67))
		_pin = accumulated<1.32
		phase = Phase.LOOSE
		lighting(false)
		var tilt := (global_basis*turn)*minf(3.0,speed*0.18)
		seed_motion(linear_velocity*(0.26 if _pin else 0.7)*gain,(angular_velocity*0.38+tilt)*gain)
		if accumulated>2.1:
			_split(direction,point,speed,gain)
		return
	if kind==Kind.CONCRETE:
		# Retain the inertia and friction of the jersey blocks. Even a
		# fractured pair is heavy and has no added ejection velocity.
		phase = Phase.YIELDED
		cell.flecks(point,direction,kind,speed)
		if accumulated>=1.0 and ratio>0.35:
			_split(direction,point,speed,minf(1.0,gain))
		return
	if accumulated>=1.0:
		_split(direction,point,speed,gain)
	else:
		phase = Phase.LOOSE
		seed_motion(linear_velocity*minf(gain,1.18),angular_velocity*gain)

func _surface() -> String:
	if kind in [Kind.FENCE,Kind.CRATE,Kind.PALLET,Kind.BENCH]:
		return "wood"
	if kind==Kind.CONCRETE:
		return "stone"
	return "plastic" if kind==Kind.BIN else "rail"

func _bend(axis: Vector3, angle: float) -> void:
	if axis.length_squared()<0.9:
		return
	var bend := Transform3D(Basis(axis,angle),_pivot)
	for i in range(1,sections.size()):
		var s := sections[i]
		s.node.transform = bend*Transform3D(Basis.IDENTITY,s.home.origin-_pivot)
		s.collider.transform = s.node.transform

func _split(direction: Vector3, point: Vector3, speed: float, gain: float) -> void:
	phase = Phase.BROKEN
	_pin = false
	var center := to_global(get_center_of_mass_local())
	var linear := linear_velocity
	var spin := angular_velocity
	collision_layer = 0
	collision_mask = 0
	gravity_scale = 0.0
	sleeping = true
	seed_motion(Vector3.ZERO,Vector3.ZERO)
	var weight := 0.0
	var mean := Vector3.ZERO
	var delta: Array[Vector3] = []
	for s in sections:
		var arm := s.node.global_position-center
		var hit := s.node.global_position-point
		var drift := spin.cross(arm)*0.54
		if kind!=Kind.CONCRETE:
			drift += (direction*exp(-hit.length()*2.0)+hit.normalized()*0.14)*minf(speed*0.47,9.0)
		delta.append(drift)
		mean += drift*s.kg
		weight += s.kg
	mean /= weight
	# The default release preserves the assembly's linear momentum. Offset
	# impulses from the joint failure have zero mass-weighted sum.
	for i in sections.size():
		var s := sections[i]
		var pose := s.node.global_transform
		s.collider.disabled = true
		var r = cell.borrow(s.collider.shape,pose,s.kg,physics_material_override)
		s.debris = r
		s.node.reparent(r,false)
		s.node.transform = Transform3D.IDENTITY
		var arm := pose.origin-point
		var rate := spin*0.56 + arm.cross(direction)*minf(5.0,speed*0.31)
		r.seed_motion((linear+delta[i]-mean)*gain,rate*gain)
		if cell.settings.sounds:
			r.observe(cell.settings.sounds,_surface())
	cell.broken += 1
	cell.flecks(point,direction,kind,speed)

func get_center_of_mass_local() -> Vector3:
	var sum := Vector3.ZERO
	for s in sections:
		sum += s.node.position*s.kg
	return sum/_total
