extends RigidBody3D

# A passive Jolt listener. A detached part retains the original integrator.
# Contact patches are reduced to one onset or a periodic sliding update.
var _sink: Node
var _family := ""
var _incoming := Vector3.ZERO
var _angular := Vector3.ZERO
var _floor_frame := -200
var _stamp := -200
var _serial := 0

func observe(sink: Node, family: String) -> void:
	_sink = sink
	_family = family
	_serial += 1
	_floor_frame = -200
	_stamp = -200
	_incoming = linear_velocity
	_angular = angular_velocity
	max_contacts_reported = maxi(4,max_contacts_reported)

func unlisten() -> void:
	_serial += 1
	_sink = null

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not _sink:
		return
	var tick := Engine.get_physics_frames()
	var pos := Vector3.ZERO
	var closing := 0.0
	var slip := 0.0
	var found := false
	for i in state.get_contact_count():
		if not state.get_contact_collider_object(i) is StaticBody3D:
			continue
		var point := state.get_contact_local_position(i)
		var normal := state.get_contact_local_normal(i).normalized()
		var arm := point-state.transform.origin-state.transform.basis*state.center_of_mass_local
		var velocity := _incoming+_angular.cross(arm)
		var speed := -velocity.dot(normal)
		var slide := velocity.slide(normal).length()
		if not found or speed>closing or (closing<1.24 and slide>slip):
			pos = point
		closing = maxf(closing,speed)
		slip = maxf(slip,slide)
		found = true
	if found:
		var hit := closing if tick-_floor_frame>5 else 0.0
		if hit>1.24 or (slip>1.6 and tick-_stamp>=6):
			_stamp = tick
			_notify.call_deferred(_serial,pos,hit,slip)
		_floor_frame = tick
	_incoming = state.linear_velocity
	_angular = state.angular_velocity

func _notify(serial: int, pos: Vector3, hit: float, slip: float) -> void:
	if serial==_serial and is_instance_valid(_sink) and is_inside_tree() and not is_queued_for_deletion():
		_sink.landing(self,_family,pos,hit,slip)
