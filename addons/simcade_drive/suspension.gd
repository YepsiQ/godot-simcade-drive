class_name SimcadeSuspension
extends RefCounted

const Probe = preload("wheel_probe.gd")
const Telemetry = preload("vehicle_telemetry.gd")

const WHEELBASE := 2.64
const TRACK := 1.64
const RADIUS := 0.34
const LENGTH := 0.32
const MAX_COMPRESSION := 0.185
const FREQUENCY_HZ := 2.1
const BUMP_RATIO := 0.48
const REBOUND_RATIO := 1.65 * BUMP_RATIO
const OMEGA := TAU * FREQUENCY_HZ
const SAG := 9.8 / (OMEGA * OMEGA)

var _probes: Array[Probe] = []
var _k: float
var _bump: float
var _rebound: float

func retune(mass_kg: float) -> void:
	var corner_mass := mass_kg * 0.25
	_k = corner_mass * OMEGA * OMEGA
	_bump = 2.0 * corner_mass * OMEGA * BUMP_RATIO
	_rebound = 2.0 * corner_mass * OMEGA * REBOUND_RATIO

func setup(body: RigidBody3D, data: Telemetry) -> void:
	retune(body.mass)
	for i: int in 4:
		var wheel := data.wheels[i]
		wheel.hub = Vector3((-0.5 if i % 2 == 0 else 0.5) * TRACK, 0.0,
			(-0.5 if i < 2 else 0.5) * WHEELBASE)
		wheel.compression_m = SAG
		wheel.previous_compression = SAG
		var probe := Probe.new(wheel.hub, RADIUS, SAG, LENGTH)
		body.add_child(probe)
		_probes.append(probe)

func solve(state: PhysicsDirectBodyState3D, data: Telemetry) -> void:
	for i: int in 4:
		var wheel := data.wheels[i]
		_probes[i].sample(wheel, state.transform.basis.y, MAX_COMPRESSION)
		if not wheel.grounded:
			continue
		var velocity := state.get_velocity_at_local_position(wheel.point - state.transform.origin)
		var compress_speed := -velocity.dot(wheel.normal)
		var damper := _bump if compress_speed > 0.0 else _rebound
		var stop := maxf(0.0, wheel.compression_m - 0.85 * MAX_COMPRESSION)
		wheel.support_n = _k * (wheel.compression_m + 110.0 * stop * stop) + damper * compress_speed
	_anti_roll(data.wheels[0], data.wheels[1], 0.35)
	_anti_roll(data.wheels[2], data.wheels[3], 0.28)
	for wheel: Telemetry.Wheel in data.wheels:
		if wheel.grounded:
			wheel.support_n = maxf(0.0, wheel.support_n)
			state.apply_force(wheel.normal * wheel.support_n, wheel.point - state.transform.origin)

func _anti_roll(left: Telemetry.Wheel, right: Telemetry.Wheel, ratio: float) -> void:
	if left.grounded and right.grounded:
		var delta_force := _k * ratio * (left.compression_m - right.compression_m)
		left.support_n += delta_force
		right.support_n -= delta_force
