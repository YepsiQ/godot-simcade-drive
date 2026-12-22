class_name SimcadeSuspension
extends RefCounted
## Frequency-based 4-wheel suspension solver with 5-ray patch contact and digressive dampers.
##
## Supports both the accepted 5-ray curved tread footprint ([enum ContactMode.PATCH])
## and legacy single-sphere contact ([enum ContactMode.SPHERE]), plus optional
## per-wheel external terrain providers and surface modifiers.

const Probe = preload("wheel_probe.gd")
const Telemetry = preload("vehicle_telemetry.gd")
const Config = preload("profile_compiler.gd")
const Tuning = preload("suspension_tuning.gd")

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

const KNEE_MPS := 0.22
const PATCH_OFFSETS := [
	Vector2.ZERO,
	Vector2(0.0, -0.165),
	Vector2(0.0, 0.165),
	Vector2(-0.092, 0.0),
	Vector2(0.092, 0.0),
]

var tuning: Tuning = Tuning.new()
var axle_share: float = 0.50

var _probes: Array[Probe] = []
var _body_rid: RID
var _k: float = 0.0
var _bump: float = 0.0
var _rebound: float = 0.0
var _half_mass_kg: float = 0.0
var _ray := PhysicsRayQueryParameters3D.new()
var _normals: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _flight: float = 0.0
var _landing: float = 0.0


func retune(mass_kg: float, cfg: Config = null) -> void:
	var corner_mass := mass_kg * 0.25
	_k = corner_mass * OMEGA * OMEGA
	_bump = 2.0 * corner_mass * OMEGA * BUMP_RATIO
	_rebound = 2.0 * corner_mass * OMEGA * REBOUND_RATIO
	_half_mass_kg = mass_kg * 0.5
	_ray.collision_mask = 1
	if cfg != null:
		tuning = cfg.suspension_tuning
		axle_share = cfg.front_weight


func clear_history() -> void:
	_normals.fill(Vector3.ZERO)
	_flight = 0.0
	_landing = 0.0


func wheel_rate(front: bool) -> float:
	if not tuning.digressive_damping:
		return _k
	var share := axle_share if front else (1.0 - axle_share)
	var freq := tuning.front_frequency_hz if front else tuning.rear_frequency_hz
	return _half_mass_kg * share * pow(TAU * freq, 2.0)


func droop(front: bool) -> float:
	if not tuning.digressive_damping:
		return SAG
	var freq := tuning.front_frequency_hz if front else tuning.rear_frequency_hz
	return 9.8 / pow(TAU * freq, 2.0)


func max_travel() -> float:
	return tuning.travel_m if tuning.digressive_damping else MAX_COMPRESSION


func setup(body: RigidBody3D, data: Telemetry, cfg: Config = null) -> void:
	_body_rid = body.get_rid()
	_ray.exclude = [_body_rid]
	reconfigure(body, data, cfg)


func reconfigure(body: RigidBody3D, data: Telemetry, cfg: Config = null) -> void:
	retune(body.mass, cfg)
	clear_history()
	for old_probe: Probe in _probes:
		if is_instance_valid(old_probe):
			old_probe.queue_free()
	_probes.clear()

	var wb := cfg.wheelbase if cfg != null else WHEELBASE
	var tr := cfg.track if cfg != null else Vector2(TRACK, TRACK)
	var rad := cfg.wheel_radius if cfg != null else Vector2(RADIUS, RADIUS)

	for i: int in 4:
		var front := i < 2
		var axle := 0 if front else 1
		var wheel := data.wheels[i]
		wheel.radius = rad[axle]
		wheel.hub = Vector3(
			(-0.5 if i % 2 == 0 else 0.5) * tr[axle],
			wheel.radius - rad.x,
			(-0.5 if front else 0.5) * wb,
		)
		var rest := droop(front)
		wheel.compression_m = rest
		wheel.previous_compression = rest
		var probe := Probe.new(wheel.hub, wheel.radius, SAG, LENGTH)
		body.add_child(probe)
		_probes.append(probe)


func solve(
	state: PhysicsDirectBodyState3D,
	data: Telemetry,
	contact: Callable = Callable(),
	surface_response: Callable = Callable(),
) -> void:
	if not tuning.digressive_damping:
		_solve_legacy(state, data, contact)
	else:
		# Only a genuine four-wheel flight followed by descent arms landing damping.
		_landing = maxf(0.0, _landing - state.step)
		if _flight >= 0.05 and state.linear_velocity.dot(state.transform.basis.y) < -1.25:
			_landing = 0.31
		var supported := false
		for i: int in 4:
			_solve_corner(i, data.wheels[i], state, contact)
			supported = supported or data.wheels[i].grounded
		_flight = 0.0 if supported else _flight + state.step
		_anti_roll_clamped(data.wheels[0], data.wheels[1], tuning.front_anti_roll * wheel_rate(true))
		_anti_roll_clamped(data.wheels[2], data.wheels[3], tuning.rear_anti_roll * wheel_rate(false))
		for w: Telemetry.Wheel in data.wheels:
			if w.support_n > 0.0:
				state.apply_force(w.normal * w.support_n, w.point - state.transform.origin)

	# Allow lightweight surface modifiers (wet, dirt, gravel, ice) without
	# overriding a full external terrain contact provider.
	if surface_response.is_valid() and not contact.is_valid():
		for w: Telemetry.Wheel in data.wheels:
			if w.grounded:
				surface_response.call(w)


func _solve_legacy(state: PhysicsDirectBodyState3D, data: Telemetry, contact: Callable) -> void:
	for i: int in 4:
		var wheel := data.wheels[i]
		if not contact.is_valid() or not contact.call(i, wheel, state):
			_reset_surface(wheel)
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


func _solve_corner(i: int, w: Telemetry.Wheel, state: PhysicsDirectBodyState3D, contact: Callable) -> void:
	var front := i < 2
	var up := state.transform.basis.y
	var rest := droop(front)
	var prev := w.compression_m
	if contact.is_valid() and contact.call(i, w, state):
		# External providers encode travel relative to legacy static sag.
		w.compression_m += rest - SAG
	else:
		_reset_surface(w)
		if tuning.contact_mode == Tuning.ContactMode.PATCH:
			_patch(w, state, rest)
		else:
			var probe := _probes[i]
			var pos := probe.position
			probe.position = pos + Vector3.UP * (SAG - rest)
			probe.sample(w, up, tuning.travel_m)
			probe.position = pos

	w.previous_compression = prev
	w.support_n = 0.0
	if not w.grounded or w.compression_m <= 0.0 or w.normal.dot(up) < Probe.MIN_UP_DOT:
		_normals[i] = Vector3.ZERO
		w.grounded = false
		w.point = Vector3.ZERO
		w.normal = Vector3.ZERO
		w.compression_m = 0.0
		return

	w.compression_m = minf(w.compression_m, tuning.travel_m)
	var prior := _normals[i]
	if prior != Vector3.ZERO and prior.dot(w.normal) > 0.85:
		var hz := lerpf(115.0, 62.0, smoothstep(5.0, 35.0, state.linear_velocity.length()))
		w.normal = prior.lerp(w.normal, 1.0 - exp(-hz * state.step)).normalized()
	_normals[i] = w.normal

	# Strut velocity on the contact plane; clamp only the road-slope projection.
	var v := state.get_velocity_at_local_position(state.transform.basis * w.hub)
	var slope_speed := -v.slide(up).dot(w.normal) / maxf(Probe.MIN_UP_DOT, up.dot(w.normal))
	var speed := -v.dot(up) + clampf(slope_speed, -1.55, 1.55)
	var k := wheel_rate(front)
	var slow := tuning.bump_low_ratio if speed >= 0.0 else tuning.rebound_low_ratio
	var fast := tuning.bump_high_ratio if speed >= 0.0 else tuning.rebound_high_ratio
	if _landing > 0.0:
		fast = lerpf(fast, maxf(fast, slow * 1.22), smoothstep(0.0, 0.18, _landing))
	var share := axle_share if front else (1.0 - axle_share)
	var damping := slow * minf(absf(speed), KNEE_MPS) + fast * maxf(0.0, absf(speed) - KNEE_MPS)
	damping *= signf(speed) * 2.0 * sqrt(k * _half_mass_kg * share)
	var zone := maxf(0.01, tuning.travel_m * (1.0 - tuning.bumpstop_start))
	var depth := maxf(0.0, w.compression_m - tuning.travel_m * tuning.bumpstop_start)
	var stop := k * tuning.bumpstop_gain * depth * depth / zone
	if speed > 0.0:
		damping *= 1.0 + 0.85 * depth / zone
	w.support_n = maxf(0.0, k * w.compression_m + stop + damping)


func _anti_roll(left: Telemetry.Wheel, right: Telemetry.Wheel, ratio: float) -> void:
	if left.grounded and right.grounded:
		var delta_force := _k * ratio * (left.compression_m - right.compression_m)
		left.support_n += delta_force
		right.support_n -= delta_force


func _anti_roll_clamped(left: Telemetry.Wheel, right: Telemetry.Wheel, stiffness: float) -> void:
	if left.grounded and right.grounded:
		# Equal and opposite load transfer, never pulling an unloaded wheel negative.
		var transfer := clampf(
			stiffness * (left.compression_m - right.compression_m),
			-left.support_n,
			right.support_n,
		)
		left.support_n += transfer
		right.support_n -= transfer


func _patch(w: Telemetry.Wheel, state: PhysicsDirectBodyState3D, rest: float) -> void:
	var axes := state.transform.basis
	var up := axes.y
	var tread := axes.rotated(up, w.steer_rad)
	var bottom := state.transform * w.hub - up * w.radius
	var space := state.get_space_state()
	var normals := Vector3.ZERO
	var scale := minf(1.0, w.radius / RADIUS)
	w.grounded = false
	w.compression_m = 0.0
	for raw_offset: Vector2 in PATCH_OFFSETS:
		var offset := raw_offset * scale
		# Curved tread profile along the rolling direction, gently crowned across width.
		var rise := w.radius - sqrt(maxf(0.0, w.radius * w.radius - offset.y * offset.y)) + 0.45 * offset.x * offset.x
		var sole := bottom + tread.x * offset.x + tread.z * offset.y + up * rise
		_ray.from = sole + up * LENGTH
		_ray.to = sole - up * rest
		var hit := space.intersect_ray(_ray)
		if hit.is_empty():
			continue
		var normal: Vector3 = hit.normal
		if normal.dot(up) < Probe.MIN_UP_DOT:
			continue
		var point: Vector3 = hit.position
		var stroke := rest + (point - sole).dot(up)
		if stroke <= 0.0:
			continue
		var weight := 2.0 if raw_offset == Vector2.ZERO else 1.0
		normals += normal * weight
		if stroke > w.compression_m:
			w.grounded = true
			w.compression_m = stroke
			w.point = point
	if w.grounded:
		w.normal = normals.normalized()


func _reset_surface(wheel: Telemetry.Wheel) -> void:
	wheel.grip_scale = 1.0
	wheel.soil_drag = 0.0
	wheel.soil_softness = 0.0
	wheel.soil_spin_mps = 0.0
	wheel.surface_name = "Asphalt"
