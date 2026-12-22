class_name DrivingControl
extends RefCounted
## Steering rack controller for digital keyboards and analog gamepads/wheels,
## plus progressive handbrake and drift state telemetry.

const Data = preload("vehicle_telemetry.gd")
const Config = preload("profile_compiler.gd")
const Controls = preload("vehicle_input_state.gd")

const THRESHOLD := 8.0 * PI / 180.0
const RELEASE := 0.275

var _ramp: float = 0.0
var _rack_extra: float = 0.0


func step(state: PhysicsDirectBodyState3D, cmd: Controls, data: Data, cfg: Config) -> void:
	var axes := state.transform.basis
	var speed := absf(data.forward_mps)
	var half_base := axes.z * cfg.wheelbase * 0.5
	var rear := state.get_velocity_at_local_position(half_base)
	var front := state.get_velocity_at_local_position(-half_base)
	var beta := atan2(state.linear_velocity.dot(axes.x), data.forward_mps)
	data.rear_slip = atan2(rear.dot(axes.x), maxf(speed, 2.0)) if data.gear > 0 and data.speed_kmh > 4.0 else 0.0
	var contact := (data.wheels[0].grounded or data.wheels[1].grounded) and (data.wheels[2].grounded or data.wheels[3].grounded)
	_handbrake(cmd, data, contact, state.step)

	var raw := clampf(cmd.steer, -1.0, 1.0)
	var level := raw
	var h := cfg.handling
	var drift := h.drift
	var weight := drift.rack_weight(data.rear_slip, data.forward_mps) if drift.enabled and contact else 0.0

	if h.enabled and cmd.device_type == Controls.Device.KEYBOARD:
		var pace := smoothstep(10.0, 50.0, speed)
		var rate := h.rise * (1.0 - 0.24 * pace * h.speed_gain)
		# Quick initial turn-in bite, progressively softer approaching full lock.
		rate *= 1.16 - 0.50 * smoothstep(0.15, 0.90, absf(_ramp))
		if raw == 0.0:
			rate = h.unwind
		elif raw * _ramp < 0.0:
			rate = h.unwind * 1.22
		rate *= lerpf(1.0, drift.transition, weight)
		_ramp = move_toward(_ramp, raw, rate * state.step)
		level = _ramp
	elif cmd.device_type == Controls.Device.KEYBOARD:
		var pace := smoothstep(12.0, 52.0, speed)
		var rate := cfg.steer_rate * lerpf(2.45, 1.72, pace)
		if raw == 0.0:
			rate *= 1.55
		elif raw * _ramp < 0.0:
			rate *= 2.0
		_ramp = move_toward(_ramp, raw, rate * state.step)
		level = _ramp
	else:
		# Analog gamepad / wheel input bypasses digital keyboard ramp.
		_ramp = raw

	var rack_stop := deg_to_rad(h.lock_deg)
	var peak := cfg.peak_slip * lerpf(1.0, 0.91, smoothstep(13.0, 38.0, speed))
	var course := atan2(front.dot(axes.x), maxf(speed, 2.0))
	if h.enabled:
		var ground_speed := state.linear_velocity.slide(axes.y).length()
		data.steering = h.steering(level, ground_speed, course, cfg.wheelbase, data.forward_mps > 0.0)
		if drift.enabled:
			var requested := drift.manual_lock(data.steering, level, data.rear_slip, course, weight, h.lock_deg)
			if h.motor.enabled:
				var target := requested - data.steering
				# Never carry extra countersteer lock across neutral or opposite input.
				if (level if h.calibrated else target) * _rack_extra <= 0.0:
					_rack_extra = 0.0
				_rack_extra = move_toward(_rack_extra, target, deg_to_rad(108.0) * state.step)
				var room := deg_to_rad(34.0) * absf(level) * weight
				_rack_extra = clampf(_rack_extra, -room, room)
				data.steering = clampf(data.steering + _rack_extra, -rack_stop, rack_stop)
			else:
				_rack_extra = 0.0
				data.steering = requested
		data.yaw_torque_nm = 0.0
		return

	var lateral_accel := cfg.peak_mu * cfg.cornering_scale(speed, data.lock_amount) * 9.8
	var low := minf(rack_stop, peak + atan(cfg.wheelbase * lateral_accel / maxf(speed * speed, 1.0)))
	var slip_lock := clampf(peak + signf(level) * course, 0.42 * peak, rack_stop)
	var lock := lerpf(low, slip_lock, smoothstep(5.0, 13.0, data.forward_mps))
	data.steering = level * lock
	data.yaw_torque_nm = 0.0
	if raw != 0.0 or not contact or absf(beta) <= THRESHOLD or data.forward_mps < 3.0 or data.gear < 0:
		return
	var yaw := state.angular_velocity.dot(axes.y)
	var align := smoothstep(THRESHOLD, deg_to_rad(20.0), absf(beta))
	var returning := maxf(0.0, -signf(beta) * yaw)
	var caster := clampf(course, -0.85, 0.85) / (1.0 + 0.55 * returning)
	data.steering = lerpf(data.steering, caster, cfg.tuning.drift_assist * align * (1.0 - absf(level)))


func _handbrake(cmd: Controls, data: Data, contact: bool, dt: float) -> void:
	var hand := clampf(cmd.handbrake, 0.0, 1.0)
	var duration := 0.09 if hand > data.lock_amount else RELEASE
	data.lock_amount = move_toward(data.lock_amount, hand, dt / duration)
	# Drift states are telemetry-only; tire forces depend solely on physical slip & lock_amount.
	var angle := absf(data.rear_slip)
	var enter := hand > 0.3 and contact and data.forward_mps > 6.0 and absf(cmd.steer) > 0.15
	match data.drift_state:
		Data.Drift.GRIP:
			if enter:
				data.drift_state = Data.Drift.DRIFT_ENTRY
		Data.Drift.DRIFT_ENTRY:
			if angle > THRESHOLD:
				data.drift_state = Data.Drift.DRIFT_HOLD
			elif data.lock_amount == 0.0 or data.forward_mps < 4.0:
				data.drift_state = Data.Drift.RECOVER
		Data.Drift.DRIFT_HOLD:
			if data.forward_mps < 4.0 or (hand < 0.1 and (angle < THRESHOLD or cmd.steer * data.rear_slip >= 0.0 or cmd.throttle < 0.15)):
				data.drift_state = Data.Drift.RECOVER
		Data.Drift.RECOVER:
			if enter:
				data.drift_state = Data.Drift.DRIFT_ENTRY
			elif data.lock_amount == 0.0 and angle < THRESHOLD:
				data.drift_state = Data.Drift.GRIP
