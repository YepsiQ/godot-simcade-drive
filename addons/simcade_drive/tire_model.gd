class_name SimcadeTire
extends RefCounted

const Config = preload("profile_compiler.gd")
const Controls = preload("vehicle_input_state.gd")
const Data = preload("vehicle_telemetry.gd")
const Spring = preload("suspension.gd")
const EXPONENT := 2.45
const PEAK_KAPPA := 0.115
const LAT_RESERVE := 0.35
const LOAD_GAMMA := 0.11
const ROLL_CENTER := 0.16

# Her iki dalın da tepede türevi sıfırdır. İşaret kayma yönünü taşır.
static func curve(slip: float, peak_slip: float, peak_mu: float, slide_ratio: float, falloff_width: float) -> float:
	var x := absf(slip) / peak_slip
	if x <= 1.0:
		return signf(slip) * peak_mu * x * (2.0 - x)
	var tail := (absf(slip) - peak_slip) / falloff_width
	return signf(slip) * peak_mu * (slide_ratio + (1.0 - slide_ratio) / (1.0 + tail * tail))

static func _remaining(used: float) -> float:
	return pow(maxf(0.0, 1.0 - pow(absf(used), EXPONENT)), 1.0 / EXPONENT)

# Dört temasın aynı adımda hızın işaretini çevirmemesi için etkin kütle.
static func _stop_force(state: PhysicsDirectBodyState3D, offset: Vector3, axis: Vector3, speed: float) -> float:
	var arm := offset - state.transform.basis * state.center_of_mass_local
	var moment := arm.cross(axis)
	var inv_mass := state.inverse_mass + moment.dot(state.inverse_inertia_tensor * moment)
	return -0.25 * (speed / (inv_mass * state.step) + state.total_gravity.dot(axis) / state.inverse_mass)

static func solve(state: PhysicsDirectBodyState3D, wheel: Data.Wheel, front: bool,
		cmd: Controls, data: Data, cfg: Config) -> void:
	wheel.previous_steer = wheel.steer_rad
	wheel.steer_rad = -data.steering if front else 0.0
	wheel.previous_spin = wheel.spin_rad
	wheel.force_n = Vector2.ZERO
	var lock := 0.0 if front else smoothstep(0.0, 1.0, data.lock_amount)
	wheel.lateral_grip = lerpf(1.0, 0.46, lock)
	if wheel.grounded and wheel.load_n > 1.0:
		var axes := state.transform.basis
		var forward := (-axes.z).rotated(axes.y, wheel.steer_rad).slide(wheel.normal).normalized()
		var right := forward.cross(wheel.normal)
		var offset := wheel.point - state.transform.origin + axes.y * ROLL_CENTER
		var velocity := state.get_velocity_at_local_position(offset)
		var v := Vector2(velocity.dot(forward), velocity.dot(right))
		var stop := Vector2(_stop_force(state, offset, forward, v.x), _stop_force(state, offset, right, v.y))
		wheel.force_n = _patch(wheel, front, cmd, cfg, lock, v, stop, state.step)
		wheel.spin_rate = -(v.x + absf(v.x) * wheel.slip_ratio) / Spring.RADIUS
		state.apply_force(forward * wheel.force_n.x + right * wheel.force_n.y, offset)
	else:
		wheel.slip_angle = 0.0
		wheel.slip_ratio = 0.0
		wheel.rolling_slip = 0.0
		wheel.spin_rate *= 1.0 - lock
	wheel.spin_rad = wrapf(wheel.spin_rad + wheel.spin_rate * state.step, -PI, PI)

static func _patch(w: Data.Wheel, front: bool, cmd: Controls, cfg: Config,
		lock: float, v: Vector2, stop: Vector2, dt: float) -> Vector2:
	var speed := absf(v.x)
	# Arka aks, hızla birlikte daha küçük kaymada yanal kuvvet üretir.
	var pace := smoothstep(12.0, 55.0, speed)
	var peak := cfg.peak_slip if front else cfg.rear_peak * lerpf(0.82, 0.28, pace)
	var mu := cfg.peak_mu * pow(w.load_n / cfg.static_load, -LOAD_GAMMA)
	var capacity := w.load_n * mu * (1.0 + (cfg.front_bias if front else -cfg.front_bias))
	var alpha := atan2(-v.y, maxf(speed, 2.0))
	var response := 0.006
	if front:
		response = lerpf(0.025, 0.065, smoothstep(26.0, 70.0, speed)) / cfg.steering_gain(speed)
	var relax := 1.0 - exp(-dt / maxf(0.38 / maxf(speed, 7.0), response))
	w.slip_angle = lerpf(w.slip_angle, alpha, relax)
	var lateral := curve(w.slip_angle, peak, 1.0, cfg.slide_ratio, cfg.falloff_width * (0.55 if front else 1.35))

	# İstenen kuvvetten eğrinin yükselen dalını ters çöz. ABS/TCS tepeyi korur.
	var brake := clampf(cmd.brake, 0.0, 1.0)
	var demand := w.drive_n - clampf(v.x, -1.0, 1.0) * w.load_n * 0.013
	if brake > 0.0:
		demand = clampf(stop.x, -capacity * brake, capacity * brake)
	var reserve := LAT_RESERVE * (1.0 - lock) if brake == 0.0 else 0.0
	var ratio := clampf(demand / capacity, -1.0, 1.0)
	if brake == 0.0 and cmd.throttle > 0.0:
		var keep := maxf(reserve, absf(lateral) * (0.65 if front else 0.99))
		ratio = signf(ratio) * minf(absf(ratio), _remaining(keep))
	var target := signf(ratio) * PEAK_KAPPA * (1.0 - sqrt(1.0 - absf(ratio)))
	# Kilit çözülürken kayan ve dönen temasın kuvvetlerini yumuşakça karıştır.
	w.rolling_slip = lerpf(w.rolling_slip, target, 1.0 - exp(-dt / 0.028))
	w.slip_ratio = lerpf(w.rolling_slip, -signf(v.x), lock)
	var rolling := curve(w.rolling_slip, PEAK_KAPPA, 1.0, cfg.slide_ratio, 0.16)
	var longitudinal := lerpf(rolling, -cfg.slide_ratio * v.x / maxf(0.1, v.length()), lock)
	var static_blend := 1.0 - smoothstep(0.4, 2.0, speed)
	if brake > 0.0 or lock > 0.0 or cmd.throttle == 0.0:
		var holding := maxf(brake, lock)
		var bound := holding if holding > 0.0 else 0.20
		var stationary := clampf(stop.x / capacity, -bound, bound)
		longitudinal = lerpf(longitudinal, stationary, static_blend)
	lateral = lerpf(lateral, clampf(stop.y / capacity, -1.0, 1.0), static_blend)
	var axle_grip := 1.0 if front else 1.08 + 0.045 * smoothstep(40.0, 85.0, speed)
	lateral *= w.lateral_grip
	# Ortak süper elips. Boyuna ve yanal kuvvetler aynı bütçeden pay alır.
	var cap := _remaining(reserve)
	longitudinal = clampf(longitudinal, -cap, cap)
	var norm := pow(pow(absf(longitudinal), EXPONENT) + pow(absf(lateral), EXPONENT), 1.0 / EXPONENT)
	return Vector2(longitudinal, lateral * axle_grip) * (capacity / maxf(1.0, norm))
