extends RefCounted

# Local adapter to SimcadeDrive 0.3. The normal solver and its profile stay
# unmodified. Only damaged corners take over the optional contact provider.
const Suspension = preload("res://addons/simcade_drive/suspension.gd")
const Telemetry = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
const Debris = preload("res://addons/simcade_destruction/debris.gd")
const CODES := ["FL","FR","RL","RR"]
const BURST := 0.78
const RELEASE := 1.56
const WHEEL_KG := 19.5

class WheelState:
	var wear := 0.0
	var toe := 0.0
	var rim := 0.0
	var spring := 0.0
	var flat := false
	var hub: Node3D
	var rotor: Node3D
	var tire: Node3D
	var wheel: Node3D
	var casing: Transform3D
	var alloy: Transform3D
	var loose: Node3D
	var camber := 0.0
	var grip := 1.0
	var radius_loss := 0.0

var corners: Array[WheelState] = []
var _car: Node3D
var _body: RigidBody3D
var _config
var _probes: Array
var _stock_mass: float
var _previous: Callable
var affected := false

func setup(car, settings) -> void:
	_car = car
	_body = car.body
	_config = settings
	_probes = car.body._suspension._probes
	_previous = car.body.terrain_contact
	_stock_mass = _body.mass
	car.body.mechanics = self
	car.body.collision_mask |= 16
	for i in 4:
		var c := WheelState.new()
		c.hub = car._knuckles[i]
		c.rotor = car._wheels[i]
		c.tire = c.rotor.get_node(car.code+"_Tire_"+CODES[i])
		c.wheel = c.rotor.get_node(car.code+"_Wheel_"+CODES[i])
		c.casing = c.tire.transform
		c.alloy = c.wheel.transform
		corners.append(c)

func strike(point: Vector3, normal: Vector3, chord: Vector3, energy: float) -> void:
	if _config.mechanical_gain<=0.0:
		return
	for i in 4:
		var c := corners[i]
		if c.loose:
			continue
		var center: Vector3 = _car._hubs[i]+Vector3.UP*Suspension.RADIUS
		var u := clampf((center-point).dot(chord)/maxf(0.0001,chord.length_squared()),-1,1)
		var contact := point+chord*u
		var gap := (contact-center).abs()
		var side := smoothstep(0.39,0.93,absf(normal.x))
		var height := 1.0-smoothstep(0.29,0.84,gap.y)
		var direct := (1.0-smoothstep(0.18,0.82,gap.z))*(1.0-smoothstep(0.42,0.86,gap.x))
		# Deformation transmitted through the end rails is attenuated. A
		# broad bumper strike cannot remove wheels through a healthy axle.
		var rail := (1.0-smoothstep(0.25,1.22,gap.z))*(1.0-smoothstep(0.35,1.18,gap.x))
		var load_path := lerpf(0.47*rail,direct,side)*height
		var dose: float = maxf(0,energy-5.0)*load_path*_config.mechanical_gain/152.0
		if dose<0.012:
			continue
		c.wear = minf(2.0,c.wear+minf(1.07,dose))
		c.flat = c.wear>=(0.95 if _config.collision_lab else BURST)
		affected = true
		_body.terrain_contact = _contact
		var limit := 1.90 if _config.collision_lab else RELEASE
		if c.wear>=limit and dose>0.29 and side*direct>0.46:
			_separate(c,i)
		else:
			_tune(c,i)

func _tune(c: WheelState, i: int) -> void:
	var level := minf(1.0,c.wear)
	var side := -1.0 if i%2==0 else 1.0
	c.rim = smoothstep(0.11,0.90,level)
	c.radius_loss = 0.054 if c.flat else 0.009*level
	c.spring = minf(0.061,0.048*level*level*_config.spring_loss)
	c.grip = maxf(0.11,1.0-(0.13*level+0.38*level*level+(0.31 if c.flat else 0.0))*_config.grip_loss)
	c.toe = (-side if i<2 else side)*minf(0.19,(level*0.022+0.077*c.rim)*_config.misalignment)
	c.camber = side*minf(0.24,c.rim*0.126*_config.misalignment)

func _contact(i: int, w: Telemetry.Wheel, state: PhysicsDirectBodyState3D) -> bool:
	var c := corners[i]
	if c.loose:
		# No suspension, traction, braking or ground torque on an empty hub.
		w.point = Vector3.ZERO
		w.normal = Vector3.ZERO
		w.grounded = false
		w.support_n = 0.0
		w.load_n = 0.0
		w.compression_m = 0.0
		w.grip_scale = 0.0
		w.soil_drag = 0.0
		w.spin_rate = 0.0
		return true
	var provided: bool = _previous.is_valid() and _previous.call(i,w,state)
	if c.wear==0:
		return provided
	_tune(c,i)
	if not provided:
		w.grip_scale = 1.0
		w.soil_drag = 0.0
		w.soil_softness = 0.0
		w.soil_spin_mps = 0.0
		_probes[i].sample(w,state.transform.basis.y,Suspension.MAX_COMPRESSION)
	w.grip_scale *= c.grip
	w.soil_drag += (0.078 if c.flat else 0.018*c.wear)
	if w.grounded:
		var runout := 0.0065*c.rim*sin(w.spin_rad)*smoothstep(2.0,42.0,absf(w.spin_rate))
		# Shortening available spring travel drops just this corner. The
		# normal spring and anti-roll solver still calculate the reaction.
		w.compression_m -= c.spring+c.radius_loss+runout
		if w.compression_m<=0.0:
			w.compression_m = 0
			w.grounded = false
			w.support_n = 0
	return true

func alignment(state: PhysicsDirectBodyState3D, data: Telemetry) -> void:
	if not affected:
		return
	# Limited lateral correction at the affected tire, after the stock tire
	# model. Leave the steering rack and driver assists alone.
	var up := state.transform.basis.y
	for i in 4:
		var c := corners[i]
		var w := data.wheels[i]
		if c.loose:
			w.drive_n = 0.0
			continue
		if c.wear<=0 or not w.grounded or w.load_n<=1.0:
			continue
		var pace := smoothstep(0.8,7.5,absf(data.forward_mps))
		var toe := c.toe+0.009*c.rim*sin(w.spin_rad)*pace
		var axis := state.transform.basis.x.rotated(up,w.steer_rad).slide(w.normal).normalized()
		var budget := maxf(0,w.load_n*w.grip_scale*1.1-w.force_n.length())
		var delta := -signf(data.forward_mps)*sin(toe)*w.load_n*2.86*pace
		var lateral := clampf(delta,-budget,budget)
		state.apply_force(axis*lateral,w.point-state.transform.origin+up*0.16)
		w.force_n.y += lateral

func pose(i: int, w: Telemetry.Wheel) -> void:
	var c := corners[i]
	if c.wear==0:
		return
	var wobble := c.rim*sin(w.spin_rad)
	c.hub.rotation = Vector3(0,w.steer_rad+c.toe,c.camber+0.028*wobble)
	if c.loose:
		c.hub.position.y += 0.038
		return
	c.hub.position.y += c.spring+0.004*wobble
	c.wheel.rotation.z = 0.043*c.rim
	c.wheel.position.y = c.rim*0.008
	var ratio := 1.0-c.radius_loss/(0.308 if _car.rig.is_empty() else float(_car.rig.wheels[CODES[i]].radius))
	c.tire.scale = Vector3(1.11 if c.flat else 1.0,ratio,ratio)

func _separate(c: WheelState, i: int) -> void:
	if _car.pool and _car.lod==2:
		park_missing(c)
		return
	var r := (_car.pool.lend(_car,c,true) as Debris) if _car.pool else Debris.new()
	var axis := _body.global_basis.x*(-1.0 if i%2==0 else 1.0)
	var center := c.rotor.global_position
	r.mass = WHEEL_KG
	r.collision_layer = 16
	r.collision_mask = 1|2|8
	r.continuous_cd = true
	r.speed_limit = 47.0
	r.spin_limit = 85.0
	r.lift_limit = 3.8
	r.physics_material_override = PhysicsMaterial.new()
	r.physics_material_override.friction = 0.82
	r.physics_material_override.bounce = 0.12
	var collider := (r.get_child(0) as CollisionShape3D) if _car.pool else CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.255
	cylinder.height = 0.223
	if not _car.rig.is_empty():
		var wheel: Dictionary = _car.rig.wheels[CODES[i]]
		cylinder.radius = wheel.radius*0.94
		cylinder.height = wheel.width
	collider.shape = cylinder
	collider.rotation.z = PI/2
	if not _car.pool:
		r.add_child(collider)
	_car.get_parent().add_child(r)
	r.global_transform = c.rotor.global_transform.orthonormalized()
	r.add_collision_exception_with(_body)
	c.tire.reparent(r,true)
	c.wheel.reparent(r,true)
	r.seed_motion(_body.linear_velocity+_body.angular_velocity.cross(center-_body.global_position)+axis*1.72,
		_body.angular_velocity+r.global_basis.x*_body.telemetry.wheels[i].spin_rate)
	r.reset_physics_interpolation()
	if _config.sounds:
		r.observe(_config.sounds,"rim")
		_config.sounds.release(r,"rim",135.0)
	c.loose = r
	c.grip = 0
	_body.mass -= WHEEL_KG

func park_missing(c: WheelState) -> void:
	c.tire.reparent(_car.parking,false)
	c.wheel.reparent(_car.parking,false)
	c.loose = _car.parking
	c.grip = 0
	_body.mass -= WHEEL_KG

func adjust_corner(i: int, restore: bool) -> void:
	var c := corners[i]
	if restore:
		if c.loose:
			_body.mass += WHEEL_KG
		_restore_corner(c)
		affected = false
		for other in corners:
			if other.wear>0:
				affected = true
		if not affected:
			_body.terrain_contact = _previous
	elif not c.loose:
		c.wear = minf(2.0,c.wear+0.20)
		c.flat = c.wear>=(0.95 if _config.collision_lab else BURST)
		_body.terrain_contact = _contact
		affected = true
		if c.wear>=(1.90 if _config.collision_lab else RELEASE):
			_separate(c,i)
		else:
			_tune(c,i)

func reset() -> void:
	_body.terrain_contact = _previous
	affected = false
	_body.mass = _stock_mass
	for c in corners:
		_restore_corner(c)

func _restore_corner(c: WheelState) -> void:
	if c.loose:
		c.tire.reparent(c.rotor,false)
		c.wheel.reparent(c.rotor,false)
		if _car.pool:
			if c.loose!=_car.parking:
				_car.pool.recycle(c.loose)
		else:
			c.loose.collision_layer = 0
			c.loose.collision_mask = 0
			c.loose.queue_free()
		c.loose = null
	c.tire.transform = c.casing
	c.wheel.transform = c.alloy
	c.hub.rotation.z = 0.0
	c.wear = 0
	c.flat = false
	c.rim = 0
	c.toe = 0
	c.camber = 0
	c.spring = 0
	c.radius_loss = 0
	c.grip = 1
