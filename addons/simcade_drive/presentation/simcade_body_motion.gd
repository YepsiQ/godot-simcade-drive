class_name SimcadeBodyMotion
extends RefCounted
## Presentation-only secondary sprung body motion solver (roll, brake dive,
## acceleration squat, bump heave, and wheel-arch clearance clamp).
##
## Produces a local `Vector3(pitch_rad, roll_rad, heave_m)` without feeding any
## forces back into the rigid body or suspension.

## Half wheelbase in metres (used for corner excursion clamping).
var half_base: float = 1.32
## Half track width in metres (used for corner excursion clamping).
var half_track: float = 0.82
## Natural frequency scaling factor derived from vehicle mass/springs.
var response_scale: float = 1.0
## Master toggle.
var enabled: bool = true

## Cornering body roll intensity percentage (0..180).
var roll_pct: float = 65.0
## Braking nose dive intensity percentage (0..180).
var dive_pct: float = 28.0
## Acceleration rear squat intensity percentage (0..180).
var squat_pct: float = 45.0
## Bump/landing vertical heave intensity percentage (0..180).
var bump_pct: float = 105.0
## Input smoothing softness percentage (0..100).
var softness_pct: float = 50.0
## Damper settling ratio percentage (35..130).
var damping_pct: float = 75.0
## Response rate percentage (55..160).
var rate_pct: float = 55.0
## Master motion amplitude percentage (0..150).
var gain_pct: float = 100.0

## Current smoothed pose: Vector3(pitch_rad, roll_rad, heave_m).
var pose: Vector3 = Vector3.ZERO

var _velocity: Vector3 = Vector3.ZERO
var _target: Vector3 = Vector3.ZERO
var _clearance: float = 0.0


## Configures bounding geometry from a [VehicleProfile].
func configure_from_dimensions(wheelbase_m: float, track_m: float, mass_kg: float, front_hz: float = 1.80) -> void:
	half_base = wheelbase_m * 0.5
	half_track = track_m * 0.5
	response_scale = clampf(sqrt(1090.0 / maxf(400.0, mass_kg)) * front_hz / 1.80, 0.83, 1.16)


func reset() -> void:
	pose = Vector3.ZERO
	_velocity = Vector3.ZERO
	_target = Vector3.ZERO
	_clearance = 0.0


## Advances secondary sprung body motion by [param dt] seconds.
## [param accel] is chassis-local linear acceleration (m/s^2).
## [param stroke] is each wheel's compression relative to static droop (FL, FR, RL, RR in metres).
func step(dt: float, accel: Vector3, stroke: Vector4, steer: float, braking: bool, contacts: int) -> Vector3:
	if not enabled or gain_pct <= 0.0 or dt <= 0.0:
		pose = pose.lerp(Vector3.ZERO, minf(1.0, dt * 8.0))
		return pose
	var planted := contacts * 0.25
	var front := (stroke.x + stroke.y) * 0.5
	var rear := (stroke.z + stroke.w) * 0.5
	var bank := (stroke.x + stroke.z - stroke.y - stroke.w) * 0.5
	var pitch := -accel.z * (0.0054 if braking else 0.0065) + (rear - front) * 0.28
	pitch *= (dive_pct if pitch < 0.0 else squat_pct) * 0.01
	var corner := smoothstep(0.0, 0.09, absf(steer))
	var lean := (accel.x * (0.0032 + 0.0011 * corner) + bank * 0.34) * roll_pct * 0.01
	var heave := (-0.0036 * accel.y + 0.14 * (front + rear)) * bump_pct * 0.01
	var input := Vector3(
		clampf(pitch, -0.064, 0.055),
		clampf(lean, -0.082, 0.082),
		clampf(heave, -0.054, 0.048),
	)
	var amount := gain_pct * 0.01
	_target = _target.lerp(input * planted * amount, 1.0 - exp(-dt / (0.008 + softness_pct * 0.0011)))
	var omega := Vector3(14.0, 15.0, 22.0) * response_scale * rate_pct * 0.01
	_velocity += (omega * omega * (_target - pose) - 2.0 * damping_pct * 0.01 * omega * _velocity) * dt
	pose += _velocity * dt

	# Limit combined corner excursion so sills and arches never clip into tires.
	var result := pose
	var excursion := (half_base + 0.02) * absf(pose.x) + (half_track + 0.04) * absf(pose.y)
	var scale := minf(1.0, 0.076 / maxf(0.0001, excursion))
	result.x *= scale
	result.y *= scale
	result.z = clampf(result.z, -0.045, 0.045)
	var required := -0.045
	for i: int in 4:
		var tilt := (half_base if i < 2 else -half_base) * result.x + (-half_track if i % 2 == 0 else half_track) * result.y
		required = maxf(required, stroke[i] - tilt - 0.077)
	_clearance = maxf(required, move_toward(_clearance, required, 0.62 * dt))
	result.z = maxf(result.z, minf(0.070, _clearance))
	return result
