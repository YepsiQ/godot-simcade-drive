class_name SimcadePowertrain
extends RefCounted
## Engine, transmission (automatic & manual), differential, and aerodynamic drag solver.

const Profile = preload("vehicle_profile.gd")
const Config = preload("profile_compiler.gd")
const Controls = preload("vehicle_input_state.gd")
const Data = preload("vehicle_telemetry.gd")
const Spring = preload("suspension.gd")

const SHIFT_TIME := 0.16
const DOWNSHIFT_COOLDOWN := 0.24
const SLIP_HOLD_RELEASE_TIME := 0.45
const SLIP_ANGLE_HOLD_RAD := deg_to_rad(12.0)
const WHEEL_SLIP_ANGLE_HOLD_RAD := deg_to_rad(13.5)

var manual_shift_mode: bool = false
var manual_gear_delta: int = 0

var _pedal: float = 0.0
var _clutch_loaded: bool = false
var _shift_span: float = SHIFT_TIME
var _manual_wait: float = 0.0
var _shift_left: float = 0.0
var _downshift_cooldown: float = 0.0
var _slip_hold_left: float = 0.0
var _drift_rev_state: float = 0.0


func step(cmd: Controls, data: Data, p: Profile, cfg: Config, dt: float, hard_hit: bool) -> void:
	var m := cfg.handling.motor
	var speed := absf(data.forward_mps)
	var total_speed := data.speed_kmh / 3.6
	var lateral_speed := sqrt(maxf(0.0, total_speed * total_speed - speed * speed))
	if m.enabled:
		total_speed = data.ground_mps
		lateral_speed = absf(data.side_mps)
	var body_slip_rad := atan2(lateral_speed, maxf(speed, 0.5)) if total_speed > 2.5 else 0.0
	var body_slip_deg := rad_to_deg(body_slip_rad)
	var spinning_backward := data.gear > 0 and data.forward_mps < -1.0 and total_speed > 3.0

	var max_drive_slip_ratio := 0.0
	var max_rear_slip_angle := 0.0
	var grounded_drive := 0
	for i: int in 4:
		if (i < 2 and cfg.split == 0.0) or (i >= 2 and cfg.split == 1.0):
			continue
		var rw := data.wheels[i]
		max_drive_slip_ratio = maxf(max_drive_slip_ratio, absf(rw.slip_ratio))
		if i >= 2:
			max_rear_slip_angle = maxf(max_rear_slip_angle, absf(rw.slip_angle))
		if rw.grounded:
			grounded_drive += 1

	var rear_slip_deg := rad_to_deg(absf(data.rear_slip))
	var wheel_slip_deg := rad_to_deg(max_rear_slip_angle)
	var max_slip_deg := maxf(body_slip_deg, maxf(rear_slip_deg, wheel_slip_deg))

	var is_sliding := (
		data.drift_state != Data.Drift.GRIP
		or data.lock_amount > 0.06
		or spinning_backward
		or (total_speed > 5.5 and (
			body_slip_rad > SLIP_ANGLE_HOLD_RAD
			or absf(data.rear_slip) > SLIP_ANGLE_HOLD_RAD
			or lateral_speed > 3.0
			or max_rear_slip_angle > WHEEL_SLIP_ANGLE_HOLD_RAD
			or max_drive_slip_ratio > 0.22
			or grounded_drive == 0
		))
	)
	var raw_gas := clampf(cmd.throttle, 0.0, 1.0)
	if is_sliding:
		_slip_hold_left = SLIP_HOLD_RELEASE_TIME
	else:
		var decay_mult := 1.8 if (max_slip_deg < 6.0 and raw_gas > 0.45 and data.lock_amount < 0.02) else 1.0
		_slip_hold_left = maxf(0.0, _slip_hold_left - dt * decay_mult)
	var slip_gear_hold := is_sliding or _slip_hold_left > 0.0
	if m.enabled:
		slip_gear_hold = m.gear_hold > 0.0 and (is_sliding or _slip_hold_left > SLIP_HOLD_RELEASE_TIME * (1.0 - m.gear_hold))
	data.hold_active = slip_gear_hold and not manual_shift_mode
	_manual_wait = maxf(0.0, _manual_wait - dt)

	var slip_angle_norm := clampf((max_slip_deg - 7.5) / 28.0, 0.0, 1.0) if total_speed > 2.5 else 0.0
	var lat_speed_norm := clampf((lateral_speed - 1.8) / 12.0, 0.0, 1.0)
	var state_bonus := 0.0
	if data.drift_state == Data.Drift.DRIFT_HOLD:
		state_bonus = 0.65
	elif data.drift_state == Data.Drift.DRIFT_ENTRY:
		state_bonus = 0.45
	elif data.drift_state == Data.Drift.RECOVER:
		state_bonus = 0.22
	var drift_factor := clampf(maxf(slip_angle_norm, maxf(lat_speed_norm, state_bonus)), 0.0, 1.0)
	if spinning_backward:
		drift_factor = maxf(drift_factor, 0.85)
	data.drift_factor = drift_factor
	data.body_slip_deg = body_slip_deg

	# Use true planar speed so sideways slides never cause false downshifts.
	var gear_ref_speed := maxf(speed, total_speed)
	var old := data.gear
	_shift_left = maxf(0.0, _shift_left - dt)
	_downshift_cooldown = maxf(0.0, _downshift_cooldown - dt)
	data.recovery_left = maxf(data.recovery_left - dt, 0.0)

	if hard_hit and old > 0:
		# Immediately select a recovery gear matching post-impact speed with no torque cut.
		data.gear = 1
		while data.gear < old and gear_ref_speed > 0.91 * cfg.vmax * cfg.speeds[data.gear - 1]:
			data.gear += 1
		_shift_left = 0.0
		_downshift_cooldown = DOWNSHIFT_COOLDOWN
		data.recovery_left = cfg.tuning.recovery_seconds
	elif cmd.shift_request != 0 and cmd.shift_request * data.forward_mps >= -0.25 and old * cmd.shift_request < 0 and (cmd.shift_request > 0 or total_speed < 2.5):
		data.gear = signi(cmd.shift_request)
		_shift_left = 0.0
		_downshift_cooldown = 0.0
		manual_gear_delta = 0
	elif old > 0 and manual_shift_mode:
		if m.enabled and _manual_wait > 0.0:
			manual_gear_delta = 0
		if manual_gear_delta != 0:
			var tgt_g := clampi(old + manual_gear_delta, 1, cfg.speeds.size())
			if tgt_g < old and tgt_g >= 1:
				var lower_lim: float = cfg.vmax * float(cfg.speeds[tgt_g - 1])
				if gear_ref_speed <= lower_lim * (1.015 if m.enabled else 1.18):
					data.gear = tgt_g
			elif tgt_g > old:
				data.gear = tgt_g
			manual_gear_delta = 0
			if old != data.gear:
				_shift_span = m.shift_time * 0.85 if m.enabled else SHIFT_TIME * 0.65
				_shift_left = _shift_span
				_manual_wait = 0.065
				_downshift_cooldown = 0.0
		elif total_speed < 1.8 and raw_gas < 0.1 and old > 1:
			data.gear = 1
	elif old > 0 and _shift_left == 0.0:
		var allow_upshift := (not spinning_backward) and (body_slip_rad < deg_to_rad(25.0)) and (data.lock_amount < 0.15)
		if m.enabled:
			allow_upshift = allow_upshift and grounded_drive > 0 and (not slip_gear_hold or speed > cfg.vmax * cfg.speeds[old - 1])
		if allow_upshift and old < cfg.speeds.size() and speed > cfg.vmax * cfg.speeds[old - 1] * 0.96:
			data.gear += 1
		elif old > 1 and _downshift_cooldown <= 0.0:
			var lower_cutoff: float = cfg.vmax * float(cfg.speeds[old - 2])
			var coasting := cfg.handling.calibrated and raw_gas < 0.02 and cmd.brake == 0.0 and data.lock_amount == 0.0
			var target_gear_safe := gear_ref_speed < lower_cutoff * (0.56 if coasting else 0.76)
			if slip_gear_hold:
				var floor_ratio := lerpf(0.76, 0.50, m.gear_hold) if m.enabled else 0.42
				if total_speed < lower_cutoff * floor_ratio:
					data.gear -= 1
			elif target_gear_safe:
				data.gear -= 1
		if old != data.gear:
			_shift_span = m.shift_time if m.enabled else SHIFT_TIME
			_shift_left = _shift_span
			_downshift_cooldown = maxf(0.35, _shift_span) if m.enabled else DOWNSHIFT_COOLDOWN

	var cutoff: float = 11.0 if data.gear < 0 else cfg.vmax * cfg.speeds[data.gear - 1]
	if m.enabled:
		_drive_axle(cmd, data, p, cfg, dt, cutoff)
		return

	_clutch_loaded = false
	data.burnout = false
	_pedal = raw_gas
	data.sync_rpm = clampf(cfg.redline * speed / cutoff, 900.0, cfg.redline)
	data.engine_load = maxf(0.03, raw_gas)
	var gas := raw_gas if cmd.brake == 0.0 else 0.0
	var idle_rev := 900.0 / cfg.redline
	var rev := clampf(maxf(speed / cutoff, gas * 0.32), idle_rev, 1.0)

	var burnout_factor := 0.0
	if raw_gas > 0.08 and (cmd.brake > 0.12 or cmd.handbrake > 0.12) and total_speed < 12.0 and data.gear > 0:
		burnout_factor = clampf((1.0 - total_speed / 12.0) * raw_gas, 0.0, 1.0)
	var clutch_kick_factor := clampf(data.lock_amount * raw_gas, 0.0, 1.0) if (data.gear > 0 and total_speed >= 4.0) else 0.0
	var slip_drive := maxf(drift_factor, maxf(burnout_factor, clutch_kick_factor))

	var engine_rev_target := rev
	if data.gear > 0 and (slip_drive > 0.01 or _drift_rev_state > 0.01):
		var effective_speed := lerpf(speed, total_speed, drift_factor * 0.85)
		var base_slip_rev := clampf(effective_speed / cutoff, idle_rev, 1.0)
		var target_spin_rev := base_slip_rev
		if raw_gas > 0.03 and slip_drive > 0.02:
			var drift_flare := clampf(maxf(base_slip_rev, 0.44) + lerpf(0.18, 0.38, drift_factor) * pow(raw_gas, 0.72), idle_rev, 0.992)
			var free_flare := clampf(0.42 + 0.56 * pow(raw_gas, 0.70), idle_rev, 0.992)
			var kick_w := maxf(burnout_factor, clutch_kick_factor)
			var on_gas_rev := maxf(drift_flare, lerpf(drift_flare, free_flare, kick_w))
			target_spin_rev = lerpf(base_slip_rev, on_gas_rev, clampf(slip_drive * 1.25, 0.0, 1.0))
		else:
			target_spin_rev = lerpf(rev, base_slip_rev, drift_factor)
		var blend_target := clampf(slip_drive, 0.0, 1.0)
		var state_rate := 12.0 if blend_target > _drift_rev_state else 5.5
		_drift_rev_state = lerpf(_drift_rev_state, blend_target, 1.0 - exp(-state_rate * dt))
		engine_rev_target = lerpf(rev, target_spin_rev, _drift_rev_state)
		data.wheelspin_active = (raw_gas > 0.05 and slip_drive > 0.12)
	else:
		_drift_rev_state = 0.0
		data.wheelspin_active = false

	var rpm_rate := 18.0
	if _drift_rev_state > 0.05:
		rpm_rate = 12.5 if (cfg.redline * engine_rev_target > data.rpm) else 7.5
	data.rpm = lerpf(data.rpm, cfg.redline * engine_rev_target, 1.0 - exp(-rpm_rate * dt))

	var torque_curve := 1.0 - 0.85 * pow(rev - 0.69, 2.0)
	var omega_max := cfg.redline * TAU / 60.0
	var torque := cfg.wheel_power * torque_curve / (omega_max * 0.885)
	var ratio := omega_max * Spring.RADIUS / cutoff
	var force := torque * ratio / Spring.RADIUS * gas * (1.0 - 0.72 * _shift_left / SHIFT_TIME)
	if data.recovery_left > 0.0 and data.gear > 0:
		var low_rpm := 1.0 - smoothstep(0.32, 0.8, rev)
		var fade := smoothstep(0.0, cfg.tuning.recovery_seconds, data.recovery_left)
		force *= 1.0 + cfg.tuning.recovery_gain * low_rpm * fade
	if data.gear < 0:
		force = -minf(force, p.mass_kg * 4.5) * (1.0 - smoothstep(9.0, 11.0, speed))
	elif cfg.limit_top_gear and data.gear == cfg.speeds.size():
		force *= 1.0 - smoothstep(cfg.vmax, cfg.vmax * 1.04, speed)
	if gas == 0.0 and cmd.brake == 0.0:
		force = -clampf(data.forward_mps, -1.0, 1.0) * p.mass_kg * (0.48 + rev * 0.74)

	var w := data.wheels
	var front_share := 1.0 if p.drive_type == Profile.DriveType.FWD else 0.0
	if p.drive_type == Profile.DriveType.AWD:
		front_share = p.front_split
	_axle(w[0], w[1], force * front_share, cfg)
	_axle(w[2], w[3], force * (1.0 - front_share), cfg)


## Coupled powertrain: one mechanical power budget distributed across center split and axle diffs.
func _drive_axle(cmd: Controls, data: Data, p: Profile, cfg: Config, dt: float, cutoff: float) -> void:
	var m := cfg.handling.motor
	var direction := signf(float(data.gear))
	var w := data.wheels
	var front_u := -0.5 * (w[0].spin_rate * w[0].radius + w[1].spin_rate * w[1].radius)
	var rear_u := -0.5 * (w[2].spin_rate * w[2].radius + w[3].spin_rate * w[3].radius)
	var shaft := maxf(0.0, lerpf(rear_u, front_u, cfg.split) * direction)
	var wheel_rev := shaft / cutoff
	var idle := 900.0 / cfg.redline
	var burnout := (cfg.split == 0.0 or cfg.split == 1.0) and data.gear == 1 and data.ground_mps < 2.5 and cmd.brake > 0.5 and cmd.throttle > 0.5
	data.burnout = burnout
	var gas := clampf(cmd.throttle, 0.0, 1.0) if (cmd.brake == 0.0 or burnout) else 0.0
	_pedal = lerpf(_pedal, gas, 1.0 - exp(-dt / (m.response if gas > _pedal else 0.65 * m.response)))
	var progress := clampf(1.0 - _shift_left / maxf(0.001, _shift_span), 0.0, 1.0)
	var clutch := 0.16 + 0.84 * smoothstep(0.08, 1.0, progress)
	var lever := data.lock_amount * cfg.handling.drift.hand_force * (1.0 - cfg.split)
	clutch *= 1.0 - smoothstep(0.03, 0.85, lever)
	var free_rev := idle + (0.42 + 0.39 * lever) * _pedal
	var synced := clampf(wheel_rev, idle, 1.0)
	data.sync_rpm = synced * cfg.redline
	var target := maxf(synced, free_rev)
	var rate := 1.0 / (0.045 + 0.35 * _shift_span * (1.0 - clutch))
	if not burnout:
		_clutch_loaded = false
		data.rpm = lerpf(data.rpm, target * cfg.redline, 1.0 - exp(-rate * dt))
	var rev := clampf(data.rpm / cfg.redline, idle, 1.0)
	var peak := lerpf(0.80, 0.54, m.midrange)
	var shape := 1.0 - 0.96 * pow(rev - peak, 2.0)
	var torque := cfg.wheel_power * m.power * shape / (cfg.redline * TAU / 60.0 * 0.91)
	if burnout:
		var omega_max := cfg.redline * TAU / 60.0
		var engine_nm := torque * _pedal * (1.0 - smoothstep(0.96, 1.0, rev))
		_clutch_loaded = _clutch_loaded or rev >= 0.62
		var coupling := clampf((rev - synced) * omega_max * 2.5, 0.0, torque * 1.40)
		var clutch_nm := coupling * _pedal if _clutch_loaded else 0.0
		data.rpm = clampf(data.rpm + (engine_nm - clutch_nm) * dt * 60.0 / (TAU * 0.16), 900.0, cfg.redline)
		torque = clutch_nm / maxf(0.001, _pedal)

	var ratio := cfg.redline * TAU / 60.0 * Spring.RADIUS / cutoff
	var limiter := 1.0 - smoothstep(0.982, 1.035, wheel_rev)
	var drive := torque * ratio / Spring.RADIUS * _pedal * limiter
	if data.recovery_left > 0.0 and data.gear > 0:
		var low_rpm := 1.0 - smoothstep(0.32, 0.80, rev)
		var fade := smoothstep(0.0, maxf(0.01, cfg.tuning.recovery_seconds), data.recovery_left)
		drive *= 1.0 + cfg.tuning.recovery_gain * low_rpm * fade
	var overrun := m.engine_brake * cfg.wheel_power / cutoff * 0.31 * smoothstep(idle, 1.0, rev)
	overrun *= (1.0 - smoothstep(0.0, 0.12, _pedal)) * smoothstep(0.3, 2.5, shaft)
	if data.gear < 0:
		drive = minf(drive, p.mass_kg * 4.5) * (1.0 - smoothstep(9.0, 11.0, shaft))
	elif cfg.limit_top_gear and data.gear == cfg.speeds.size():
		drive *= 1.0 - smoothstep(cfg.vmax, 1.04 * cfg.vmax, data.ground_mps)

	_distribute(w[0], w[1], cfg.split, drive, overrun, direction, clutch, cfg)
	_distribute(w[2], w[3], 1.0 - cfg.split, drive, overrun, direction, clutch, cfg)
	data.engine_load = maxf(0.03, _pedal * clutch * limiter)
	data.wheelspin_active = gas > 0.05 and (burnout or shaft - absf(data.forward_mps) > 1.4 or data.drift_factor > 0.12)


func _distribute(
	left: Data.Wheel,
	right: Data.Wheel,
	fraction: float,
	drive: float,
	overrun: float,
	direction: float,
	clutch: float,
	cfg: Config,
) -> void:
	var m := cfg.handling.motor
	var ul := -left.spin_rate * left.radius * direction
	var ur := -right.spin_rate * right.radius * direction
	var share := 0.5
	var bound := 1.0 / (1.0 + cfg.tbr)
	if drive > overrun:
		var loaded := _share(left.load_n, right.load_n, cfg.tbr)
		var bias := clampf((ur - ul) * 0.032, -0.16, 0.16)
		share = lerpf(0.5, clampf(loaded + bias, bound, 1.0 - bound), m.differential)
	var speed := maxf(ul, 0.0) * share + maxf(ur, 0.0) * (1.0 - share)
	var capped := minf(drive, cfg.wheel_power * m.power * _pedal / maxf(1.0, speed))
	var force := fraction * (capped - overrun) * direction * clutch
	left.drive_n = force * share
	right.drive_n = force - left.drive_n


func _share(a: float, b: float, tbr: float) -> float:
	var minimum := 1.0 / (1.0 + tbr)
	return clampf(a / maxf(a + b, 1.0), minimum, 1.0 - minimum)


func _axle(left: Data.Wheel, right: Data.Wheel, force: float, cfg: Config) -> void:
	var share := _share(left.load_n, right.load_n, cfg.tbr)
	var limit := minf(left.load_n, right.load_n) * cfg.peak_mu * cfg.tbr
	left.drive_n = clampf(force * share, -limit, limit) if share > 0.5 else force * share
	right.drive_n = clampf(force * (1.0 - share), -limit, limit) if share < 0.5 else force * (1.0 - share)


func aero(state: PhysicsDirectBodyState3D, cfg: Config) -> void:
	var up := state.transform.basis.y
	var v := state.linear_velocity.slide(up)
	state.apply_central_force(-v * v.length() * cfg.drag * cfg.handling.motor.air_drag - up * v.length_squared() * cfg.downforce)
