class_name VisualChassisSolver
extends RefCounted
## Lightweight second-order spring-damper solver for sprung visual body motion.
##
## Produces local pitch (rad), roll (rad), heave (m), and impact shake (m)
## without feeding forces back into the rigid body. For extended tuning with
## wheel-arch clearance clamping, see [SimcadeBodyMotion].


class VisualChassisPose:
	var pitch: float = 0.0
	var roll: float = 0.0
	var heave: float = 0.0
	var impact_shake: float = 0.0
	var previous: Vector4 = Vector4.ZERO

	func values() -> Vector4:
		return Vector4(pitch, roll, heave, impact_shake)


const OMEGA := Vector4(10.5, 9.0, 15.0, 32.0)
const DAMPING := Vector4(0.74, 0.76, 0.66, 0.42)
var _rates: Vector4 = Vector4.ZERO


## Injects a directional impact impulse into the visual oscillators only.
func jolt(local_delta_v: Vector3, gain: float) -> void:
	var kick := local_delta_v * (gain / sqrt(1.0 + local_delta_v.length_squared() / 900.0))
	_rates.x -= kick.z * 0.088
	_rates.y += kick.x * 0.10
	_rates.w -= kick.length() * 0.125


func step(pose: VisualChassisPose, accel: Vector3, shift: int, shock: float, dt: float) -> void:
	pose.previous = pose.values()
	var target := Vector4(
		clampf(-accel.z * 0.0064, -0.069, 0.053),
		clampf(accel.x * 0.0060, -0.078, 0.078),
		clampf(-accel.y * 0.0042, -0.075, 0.048),
		0.0,
	)
	_rates.x += shift * 0.09
	_rates.w -= minf(shock * 0.18, 1.6)
	var spring := OMEGA * OMEGA * (target - pose.previous)
	_rates += (spring - 2.0 * DAMPING * OMEGA * _rates) * dt
	var next := pose.previous + _rates * dt
	pose.pitch = next.x
	pose.roll = next.y
	pose.heave = next.z
	pose.impact_shake = next.w
