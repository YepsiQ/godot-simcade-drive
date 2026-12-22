class_name SimcadeTire
extends RefCounted
## Analytic C1 simcade tire force solver with superellipse combined slip and
## 120 Hz implicit driven-wheel rotational inertia.

const Config = preload("profile_compiler.gd")
const Controls = preload("vehicle_input_state.gd")
const Data = preload("vehicle_telemetry.gd")

const EXPONENT := 2.45
const PEAK_KAPPA := 0.115
const LAT_RESERVE := 0.35
const LOAD_GAMMA := 0.11
const ROLL_CENTER := 0.16


## Analytic C1-continuous slip curve. Zero slope at peak_slip, signed output.
static func curve(slip: float, peak_slip: float, peak_mu: float, slide_ratio: float, falloff_width: float) -> float:
	var x := absf(slip) / peak_slip
	if x <= 1.0:
		return signf(slip) * peak_mu * x * (2.0 - x)
	var tail := (absf(slip) - peak_slip) / falloff_width
	return signf(slip) * peak_mu * (slide_ratio + (1.0 - slide_ratio) / (1.0 + tail * tail))


static func _remaining(used: float) -> float:
	return pow(maxf(0.0, 1.0 - pow(absf(used), EXPONENT)), 1.0 / EXPONENT)


## Effective-inertia stopping force so four contacts never reverse sign in one tick.
static func _stop_force(state: PhysicsDirectBodyState3D, offset: Vector3, axis: Vector3, speed: float) -> float:
	var arm := offset - state.transform.basis * state.center_of_mass_local
	var moment := arm.cross(axis)
	var inv_mass := state.inverse_mass + moment.dot(state.inverse_inertia_tensor * moment)
	return -0.25 * (speed / (inv_mass * state.step) + state.total_gravity.dot(axis) / state.inverse_mass)


static func solve(
	state: PhysicsDirectBodyState3D,
	wheel: Data.Wheel,
	front: bool,
	cmd: Controls,
	data: Data,
	cfg: Config,
) -> void:
	wheel.previous_steer = wheel.steer_rad
	wheel.steer_rad = -data.steering if front else 0.0
	wheel.previous_spin = wheel.spin_rad
	wheel.force_n = Vector2.ZERO
	wheel.resistance_n = 0.0
	var lock := 0.0 if front else smoothstep(0.0, 1.0, data.lock_amount)
	if cfg.handling.drift.enabled and not front:
		lock *= cfg.handling.drift.hand_force
	else:
		wheel.rear_scrub = 0.0
	wheel.lateral_grip = lerpf(1.0, 0.46, lock)

	if wheel.grounded and wheel.load_n > 1.0:
		var axes := state.transform.basis
		var forward := (-axes.z).rotated(axes.y, wheel.steer_rad).slide(wheel.normal).normalized()
		var right := forward.cross(wheel.normal)
		var offset := wheel.point - state.transform.origin + axes.y * ROLL_CENTER
		var velocity := state.get_velocity_at_local_position(offset)
		var v := Vector2(velocity.dot(forward), velocity.dot(right))
		var stop := Vector2(_stop_force(state, offset, forward, v.x), _stop_force(state, offset, right, v.y))
		var scale := cfg.cornering_scale(absf(data.forward_mps), data.lock_amount)
		var powered := (
			cfg.handling.motor.enabled
			and (cfg.split > 0.0 if front else cfg.split < 1.0)
			and (cmd.brake == 0.0 or data.burnout)
		)
		powered = powered and (cmd.throttle > 0.0 or v.length() > 2.0)
		wheel.force_n = _patch(wheel, front, cmd, cfg, lock, v, stop, state.step, scale, powered, data.burnout)
		wheel.rim_ready = powered
		# Yielding surface / soil drag dissipates energy even when coasting,
		# capped to remaining stopping impulse so it can never push backwards.
		if wheel.soil_drag > 0.0:
			var sense := signf(v.x)
			var available := maxf(0.0, sense * (wheel.force_n.x - stop.x))
			wheel.resistance_n = minf(available, wheel.load_n * wheel.soil_drag * smoothstep(0.0, 1.15, absf(v.x)))
			wheel.force_n.x -= sense * wheel.resistance_n
		if not powered:
			wheel.spin_rate = -(v.x + absf(v.x) * wheel.slip_ratio + wheel.soil_spin_mps) / wheel.radius
			wheel.slip_ratio += wheel.soil_spin_mps / maxf(4.0, absf(v.x))
		state.apply_force(forward * wheel.force_n.x + right * wheel.force_n.y, offset)
	else:
		wheel.rim_ready = false
		wheel.slip_angle = 0.0
		wheel.slip_ratio = 0.0
		wheel.rolling_slip = 0.0
		wheel.rear_scrub = 0.0
		wheel.soil_spin_mps = 0.0
		wheel.spin_rate *= 1.0 - lock
	wheel.spin_rad = wrapf(wheel.spin_rad + wheel.spin_rate * state.step, -PI, PI)


static func _patch(
	w: Data.Wheel,
	front: bool,
	cmd: Controls,
	cfg: Config,
	lock: float,
	v: Vector2,
	stop: Vector2,
	dt: float,
	lateral_scale: float,
	powered: bool,
	burnout: bool,
) -> Vector2:
	var speed := absf(v.x)
	var pace := smoothstep(12.0, 55.0, speed)
	var peak := cfg.peak_slip if front else cfg.rear_peak * lerpf(0.76, 0.49, pace)
	var h := cfg.handling
	var load_ratio := w.load_n / cfg.static_load
	var mu := cfg.peak_mu * w.grip_scale * pow(load_ratio, -LOAD_GAMMA)
	if h.enabled:
		peak = deg_to_rad(h.peak_deg) * (1.0 if front else lerpf(0.70, 0.53, pace))
		# Clamp friction gain on nearly unloaded tires while preserving load sensitivity.
		mu = cfg.peak_mu * w.grip_scale * pow(maxf(0.30, load_ratio), -0.14)

	var capacity := w.load_n * mu * (1.0 + (cfg.front_bias if front else -cfg.front_bias))
	var alpha := atan2(-v.y, maxf(speed, 2.0))
	var response := 0.006
	if front:
		response = lerpf(0.011, 0.019, smoothstep(22.0, 52.0, speed)) / cfg.steering_gain(speed)
	var relaxation_m := 0.19 if front else 0.24
	if h.enabled:
		alpha = atan2(-v.y, sqrt(speed * speed + 4.0))
		response = lerpf(0.008, 0.014, pace) if front else 0.009
		relaxation_m = 0.145 if front else 0.21
	var relax := 1.0 - exp(-dt / maxf(relaxation_m / maxf(speed, 7.0), response))
	w.slip_angle = lerpf(w.slip_angle, alpha, relax)

	var width := cfg.falloff_width * (0.55 if front else 1.35)
	if h.enabled:
		width = deg_to_rad(h.falloff_deg) * (1.0 if front else 1.4)
	var lateral := curve(w.slip_angle, peak, 1.0, h.slide if h.enabled else cfg.slide_ratio, width)

	# Invert the adhesion branch for requested drive/brake demand.
	var brake := 0.0 if powered and burnout else clampf(cmd.brake, 0.0, 1.0)
	var demand := w.drive_n - clampf(v.x, -1.0, 1.0) * w.load_n * 0.013 * h.motor.rolling
	if brake > 0.0:
		var bias: float = cfg.brake_bias if front else (1.0 - cfg.brake_bias)
		var strength := minf(1.0, cfg.brake_strength * 2.0 * bias)
		demand = clampf(stop.x, -capacity * brake * strength, capacity * brake * strength)

	var reserve := LAT_RESERVE * (1.0 - lock) if brake == 0.0 else 0.0
	var ratio := clampf(demand / capacity, -1.0, 1.0)
	var traction_limit := 1.0
	var drift := h.drift
	var rear := h.enabled and drift.enabled and not front
	if rear:
		# Track per-tire rear sliding for progressive grip recovery; brake never triggers drift.
		var moving := smoothstep(4.0, 10.0, v.x)
		var side := smoothstep(maxf(peak, deg_to_rad(5.0)), deg_to_rad(15.0), absf(w.slip_angle))
		var driven := 0.0
		if brake == 0.0 and cmd.throttle > 0.0:
			var combined := pow(maxf(0.0, ratio), EXPONENT) + pow(absf(lateral), EXPONENT)
			driven = smoothstep(1.10, 1.62, combined) * smoothstep(0.45, 0.9, ratio)
		var scrub := moving * maxf(side, driven * drift.power_share)
		var tau := 0.048 if scrub > w.rear_scrub else drift.recovery
		w.rear_scrub = lerpf(w.rear_scrub, scrub, 1.0 - exp(-dt / tau))

	if brake == 0.0 and cmd.throttle > 0.0:
		var keep := maxf(reserve, absf(lateral) * (0.65 if front else 0.99))
		if h.enabled and not front:
			var priority := 0.92
			if rear:
				priority -= 0.50 * drift.power_share * w.rear_scrub
			keep = maxf(reserve, absf(lateral) * priority)
		traction_limit = _remaining(keep)
		ratio = signf(ratio) * minf(absf(ratio), traction_limit)
	elif brake > 0.0 and not front and lock == 0.0:
		# Preserve rear lateral stability during trail braking.
		var rear_limit := _remaining(0.85 * absf(lateral) * smoothstep(3.0, 10.0, speed))
		ratio = clampf(ratio, -rear_limit, rear_limit)

	var target := signf(ratio) * PEAK_KAPPA * (1.0 - sqrt(1.0 - absf(ratio)))
	w.rolling_slip = lerpf(w.rolling_slip, target, 1.0 - exp(-dt / 0.028))
	w.slip_ratio = lerpf(w.rolling_slip, -signf(v.x), lock)

	# Yielding surfaces allow excess torque to spin the tread past the grip peak.
	var kappa := w.rolling_slip
	if w.soil_softness > 0.0 and cmd.throttle > 0.0 and brake == 0.0:
		var excess := smoothstep(0.70, 1.65, absf(w.drive_n) / capacity)
		var spin := signf(w.drive_n) * excess * w.soil_softness * 8.6 * (1.0 - lock)
		w.soil_spin_mps = lerpf(w.soil_spin_mps, spin, 1.0 - exp(-dt * 12.0))
		kappa += w.soil_spin_mps / maxf(4.0, speed)
	else:
		w.soil_spin_mps = 0.0

	var rolling := curve(kappa, PEAK_KAPPA, 1.0, cfg.slide_ratio, 0.16)
	var longitudinal := lerpf(rolling, -cfg.slide_ratio * v.x / maxf(0.1, v.length()), lock)
	var static_blend := 1.0 - smoothstep(0.4, 2.0, v.length() if h.enabled else speed)
	if brake > 0.0 or lock > 0.0 or cmd.throttle == 0.0:
		var holding := maxf(brake, lock)
		var bound := holding if holding > 0.0 else 0.20
		var stationary := clampf(stop.x / capacity, -bound, bound)
		longitudinal = lerpf(longitudinal, stationary, static_blend)
	lateral = lerpf(lateral, clampf(stop.y / capacity, -1.0, 1.0), static_blend)

	var axle_grip := lateral_scale
	if h.enabled:
		var rolling_weight := smoothstep(2.0, 9.0, v.length()) * (1.0 - lock)
		var gain := h.front_grip if front else h.rear_grip * lerpf(1.14, 1.18, pace)
		axle_grip = lerpf(1.0, lateral_scale * gain, rolling_weight)
	elif not front:
		axle_grip *= lerpf(1.08, 1.18 + 0.04 * pace, smoothstep(3.0, 10.0, speed) * (1.0 - lock))

	if powered:
		longitudinal = _drive_contact(w, v.x, demand, capacity, traction_limit, lock, dt)

	if h.motor.enabled:
		var across := smoothstep(deg_to_rad(7.5), deg_to_rad(35.0), absf(w.slip_angle))
		var relief := h.motor.scrub_relief * across * smoothstep(3.0, 10.0, v.length())
		axle_grip *= 1.0 - relief * (1.0 if front else 0.84)
		if rear:
			var grip := lerpf(1.0, drift.slide_grip, w.rear_scrub * (1.0 - lock))
			axle_grip *= grip
		if lateral * v.y > 0.0 and static_blend == 0.0:
			lateral = 0.0
	elif rear and w.rear_scrub > 0.0:
		var traction := maxf(rolling, 0.0) if brake == 0.0 else 0.0
		var combined_loss := drift.power_share * (1.0 - _remaining(traction))
		var retained := drift.slide_grip * (1.0 - combined_loss)
		axle_grip *= lerpf(1.0, retained, w.rear_scrub * (1.0 - lock) * (1.0 - static_blend))

	lateral *= w.lateral_grip
	if powered:
		var room := _remaining(longitudinal)
		return Vector2(longitudinal, clampf(lateral, -room, room) * axle_grip) * capacity

	var cap := _remaining(reserve)
	longitudinal = clampf(longitudinal, -cap, cap)
	var norm := pow(pow(absf(longitudinal), EXPONENT) + pow(absf(lateral), EXPONENT), 1.0 / EXPONENT)
	return Vector2(longitudinal, lateral * axle_grip) * (capacity / maxf(1.0, norm))


## Implicit wheel rotational balance at 120 Hz (u = omega * radius, reflected inertia I/r^2).
static func _drive_contact(
	w: Data.Wheel,
	road: float,
	demand: float,
	capacity: float,
	limit: float,
	lock: float,
	dt: float,
) -> float:
	var rim := -w.spin_rate * w.radius if w.rim_ready else road
	var inv_mass := w.radius * w.radius / 1.42
	var step := dt * inv_mass
	var free := move_toward(rim + demand * step, 0.0, lock * capacity * step * 0.93)
	var speed := maxf(absf(road), 2.5)
	var span := PEAK_KAPPA * speed
	var h := capacity * step
	var diff := absf(free - road)
	var x := 1.0
	if diff < span + h:
		var b := span + 2.0 * h
		x = 2.0 * diff / (b + sqrt(maxf(0.0, b * b - 4.0 * h * diff)))
	var slip := absf(rim - road) / speed
	var sliding := lerpf(1.0, 0.81, smoothstep(PEAK_KAPPA, 0.52, slip))
	sliding *= 1.0 - 0.20 * clampf(absf(w.soil_spin_mps) / 8.6, 0.0, 1.0)
	var reaction := signf(free - road) * minf(x * (2.0 - x), minf(limit, sliding))
	rim = free - reaction * h
	w.spin_rate = -rim / w.radius
	w.rolling_slip = (rim - road) / speed
	w.slip_ratio = w.rolling_slip
	return reaction
