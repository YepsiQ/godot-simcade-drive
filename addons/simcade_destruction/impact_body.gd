extends "res://addons/simcade_drive/simcade_body.gd"

# Capture pre-solve motion. Optional 01 responses are confined to contacts.
class Hit:
	var point := Vector3.ZERO       # body-local point, normal, shear and half-chord
	var normal := Vector3.ZERO
	var shear := Vector3.ZERO
	var span_axis := Vector3.ZERO
	var closing := 0.0
	var energy_kj := 0.0
	var other: Node3D
	var points: Array[Vector3] = []

var pending: Array[Hit] = []
const Systems = preload("res://addons/simcade_destruction/mechanical_damage.gd")
const LocalPowertrain = preload("res://addons/simcade_destruction/damaged_powertrain.gd")
var systems: Systems
var sounds: Node
const WheelPilot = preload("res://addons/simcade_destruction/wheel_damage.gd")
var mechanics: WheelPilot
var monitor_rubs := false
var rubs: Array[Hit] = []
var _travel := {}
var rig := {}
var _hull: ConvexPolygonShape3D
var _pristine: PackedVector3Array
var _contacts := {}
var _sample_tick := -1
var _latest := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _older := [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]

func _ready() -> void:
	super()
	for child in get_children():
		if child is CollisionShape3D and child.shape is ConvexPolygonShape3D:
			_hull = child.shape
			if not rig.is_empty():
				_hull.points = preload("res://addons/simcade_destruction/fleet_adapter.gd").shape_points(rig)
			_pristine = _hull.points
			break
	collision_mask |= 8 # breakable props, never layer 4 (loose debris)

func _reset_state(state: PhysicsDirectBodyState3D) -> void:
	var keep_manual := _engine.manual_shift_mode
	super(state)
	if systems:
		_engine = LocalPowertrain.new(systems)
		_engine.manual_shift_mode = keep_manual
		systems.shift_time = 0.0

func reset_history() -> void:
	pending.clear()
	rubs.clear()
	_travel.clear()
	_contacts.clear()
	_sample_tick = -1
	_latest = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
	_older = _latest

# Both cars use the same pre-solve tick, independent of callback ordering.
func prior_velocity(point: Vector3, tick: int) -> Vector3:
	var sample: Array = _older if _sample_tick == tick else _latest
	return sample[0] + (sample[1] as Vector3).cross(point - sample[2])

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var tick := Engine.get_physics_frames()
	if _reset_pending:
		reset_history()
	elif state.get_contact_count() > 0 and _sample_tick >= 0:
		_collect(state, tick)
	# No extra impulse. Jolt owns the contact pair, the base class owns driving.
	super(state)
	if systems:
		systems.apply_brakes(state,telemetry,controls.brake)
	if mechanics:
		mechanics.alignment(state,telemetry)
	_older = _latest
	_latest = [state.linear_velocity, state.angular_velocity, state.transform * center_of_mass]
	_sample_tick = tick

func _collect(state: PhysicsDirectBodyState3D, tick: int) -> void:
	var inverse := state.transform.affine_inverse()
	var groups := {}
	var sliding := {}
	for i in state.get_contact_count():
		var other := state.get_contact_collider_object(i) as Node3D
		if other == null:
			continue
		# Jolt reports these points and normals in world axes. Velocities here
		# may already contain restitution; recover the incoming rigid motion.
		var world := state.get_contact_local_position(i)
		var n := state.get_contact_local_normal(i).normalized()
		var incoming := prior_velocity(world, tick)
		var target := state.get_contact_collider_velocity_at_position(i)
		if other.has_method("prior_velocity"):
			target = other.prior_velocity(world, tick)
		var relative := incoming - target
		var speed := -relative.dot(n)
		var id := other.get_instance_id()
		if not groups.has(id):
			var group := Hit.new()
			group.other = other
			groups[id] = group
		var h: Hit = groups[id]
		var local := inverse * world
		# A shallow slide can have almost no closing velocity. Sample wall
		# travel separately without feeding back into the collision solver.
		if monitor_rubs and other is StaticBody3D and absf(n.y)<0.45:
			var slip := inverse.basis*relative.slide(n)
			if slip.length_squared()>4.84:
				var rub := sliding.get(id) as Hit
				if not rub or (local-rub.point).dot(slip)>0.0:
					rub = Hit.new()
					rub.point = local
					rub.shear = slip
					sliding[id] = rub
		h.points.append(local)
		h.point += local
		if speed > h.closing:
			h.closing = speed
			h.normal = inverse.basis * n
			h.shear = inverse.basis * relative.slide(n)

	for id: int in sliding:
		var rub: Hit = sliding[id]
		var distance: float = _travel.get(id,0.0) if tick-int(_contacts.get(id,-1000))<=3 else 0.26
		distance += rub.shear.length()*state.step
		if distance>=0.26:
			rubs.append(rub)
			distance = fmod(distance,0.26)
		_travel[id] = distance
	for id: int in groups:
		var h: Hit = groups[id]
		h.point /= h.points.size()
		var last: int = _contacts.get(id, -1000)
		_contacts[id] = tick
		# Require separation for 75 ms. Resting pressure and manifold jitter
		# cannot re-stamp a surface at 120 Hz.
		if tick - last <= 9 or h.closing < 2.2:
			continue
		for p in h.points:
			var half_chord := (p - h.point).slide(h.normal)
			if half_chord.length_squared() > h.span_axis.length_squared():
				h.span_axis = half_chord.limit_length(0.94)
		var share := 1.0
		if h.other is RigidBody3D:
			var rb := h.other as RigidBody3D
			# Even an anchored, breakable sign has a small effective mass.
			if not rb.freeze or rb.collision_layer == 8:
				share = rb.mass / (mass + rb.mass)
		var reduced_mass := mass * share
		h.energy_kj = 0.0005 * reduced_mass * h.closing * h.closing * share
		pending.append(h)

# Before a side hit the original hull stays a single convex solid. One
# convex hull cannot follow an inward door dent between two intact wheels.
# Split at four shared sections only on demand; reuse these shapes thereafter.
var _bands: Array[CollisionShape3D] = []
const CUTS := [-0.69,-0.26,0.19,0.62]

func _section(z: float, depth: Vector2) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for row in 4:
		var original := _pristine[16*row]
		var amount: float = [0.48,1.0,0.83,0.0][row]
		ring.append(Vector3(original.x+depth.x*amount,original.y,z))
		ring.append(Vector3(-original.x-depth.y*amount,original.y,z))
	return ring

func _split(hull: PackedVector3Array, sides: PackedVector2Array) -> void:
	var left := PackedVector3Array()
	var tail := PackedVector3Array()
	for p in hull:
		if p.z<0:
			left.append(p)
		else:
			tail.append(p)
	for i in CUTS.size():
		var cut := float(CUTS[i])
		if not rig.is_empty():
			var door: Array = rig.mounts[rig.doors[0]].box
			var end: Array = rig.mounts[rig.doors[-1]].box
			cut = lerpf(door[0][2],end[1][2],0.11+0.255*i)
			# The upper ring of a low roof may be shorter than the doors.
			cut = clampf(cut,rig.collision[3][2]+0.04,rig.collision[3][3]-0.04)
		var right := _section(cut,sides[i])
		if i==0:
			_hull.points = left+right
		else:
			_band(i-1,left+right)
		left = right
	_band(3,left+tail)

func _band(index: int, vertices: PackedVector3Array) -> void:
	if index>=_bands.size():
		var part := CollisionShape3D.new()
		part.name = "CrushBand%d"%index
		part.shape = ConvexPolygonShape3D.new()
		part.shape.points = vertices
		add_child(part)
		_bands.append(part)
	else:
		_bands[index].shape.points = vertices
		_bands[index].disabled = false

func fit_nose(rails: PackedVector4Array, missing: bool, tail := PackedVector4Array(),
		sides := PackedVector2Array(), rear_missing := false) -> void:
	if not _hull:
		return
	var adjusted := _pristine.duplicate()
	for i in adjusted.size():
		var p := adjusted[i]
		var side := 0 if p.x<0.0 else 3
		var inner := 1 if p.x<0.0 else 2
		var width := 0.84 if rig.is_empty() else float(rig.cage.x[3])
		var t := smoothstep(0.32,0.84,absf(p.x)*0.84/width)
		if p.z < -1.0:
			var compression := lerpf(rails[inner].z,rails[side].z,t)
			var retreat := clampf(compression*0.83+(0.07 if missing else 0.0),0,0.39)
			p.z += retreat*smoothstep(1.15,2.08,-p.z) if rig.is_empty() else retreat*smoothstep(-float(rig.cage.z[3]),-float(rig.cage.z[0]),-p.z)
		elif p.z>1.0 and not tail.is_empty():
			var end := tail[inner].lerp(tail[side],t)
			var weight := smoothstep(1.23,2.08,p.z) if rig.is_empty() else smoothstep(float(rig.cage.z[5]),float(rig.cage.z[7]),p.z)
			p.z -= clampf(end.z*0.84+(0.056 if rear_missing else 0.0),0,0.34)*weight
			p.x -= signf(p.x)*clampf(-signf(p.x)*end.x,0.0,0.102)*weight
		adjusted[i] = p
	for depth in sides:
		if depth.length_squared()>0.000064:
			_split(adjusted,sides)
			return
	if adjusted != _hull.points:
		_hull.points = adjusted

func restore_nose() -> void:
	for band in _bands:
		band.disabled = true
	if _hull and _hull.points != _pristine:
		_hull.points = _pristine
