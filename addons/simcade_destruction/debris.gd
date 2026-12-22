extends "res://addons/simcade_destruction/contact_actor.gd"

# Shared pre-solve velocity sampling for breakables and detached sections.
# Cars read the incoming speed from the same tick as impact_body.gd.
var _v := Vector3.ZERO
var _spin := Vector3.ZERO
var _old_v := Vector3.ZERO
var _old_spin := Vector3.ZERO
var _tick := -1
var speed_limit := 27.0
var spin_limit := 14.0
var lift_limit := 5.5

func prior_velocity(point: Vector3, tick: int) -> Vector3:
	var previous := tick==_tick
	return (_old_v if previous else _v)+(_old_spin if previous else _spin).cross(point-global_position)

func seed_motion(v: Vector3, spin: Vector3) -> void:
	linear_velocity = v.limit_length(speed_limit)
	angular_velocity = spin.limit_length(spin_limit)
	_v = linear_velocity
	_old_v = _v
	_spin = angular_velocity
	_old_spin = _spin
	_tick = -1

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	super(state)
	state.linear_velocity = state.linear_velocity.limit_length(speed_limit)
	state.linear_velocity.y = minf(state.linear_velocity.y,lift_limit)
	state.angular_velocity = state.angular_velocity.limit_length(spin_limit)
	_old_v = _v
	_old_spin = _spin
	_v = state.linear_velocity
	_spin = state.angular_velocity
	_tick = Engine.get_physics_frames()
