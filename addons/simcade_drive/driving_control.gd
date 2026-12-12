class_name DrivingControl
extends RefCounted

const Data = preload("vehicle_telemetry.gd")
const Config = preload("profile_compiler.gd")
const Controls = preload("vehicle_input_state.gd")
const Spring = preload("suspension.gd")

const THRESHOLD := 8.0 * PI / 180.0
const RELEASE := 0.275
var _ramp: float = 0.0
var _reversing: bool = false

func step(state: PhysicsDirectBodyState3D, cmd: Controls, data: Data, cfg: Config) -> void:
	var axes := state.transform.basis
	var speed := absf(data.forward_mps)
	var half_base := axes.z * Spring.WHEELBASE * 0.5
	var rear := state.get_velocity_at_local_position(half_base)
	var front := state.get_velocity_at_local_position(-half_base)
	var beta := atan2(state.linear_velocity.dot(axes.x), data.forward_mps)
	data.rear_slip = atan2(rear.dot(axes.x), maxf(speed, 2.0)) if data.gear > 0 and data.speed_kmh > 4.0 else 0.0
	var contact := (data.wheels[0].grounded or data.wheels[1].grounded) and (data.wheels[2].grounded or data.wheels[3].grounded)
	_handbrake(cmd, data, contact, state.step)

	var raw := clampf(cmd.steer, -1.0, 1.0)
	var level := raw
	if cmd.device_type == Controls.Device.KEYBOARD:
		var rate := cfg.steer_rate * cfg.steering_gain(speed) * lerpf(1.0, 0.84, smoothstep(5.0, 65.0, speed))
		if raw * _ramp < 0.0:
			_reversing = true
		if raw == 0.0:
			rate *= 1.8
		elif _reversing:
			rate *= 2.5
		_ramp = move_toward(_ramp, raw, rate * state.step)
		if raw == 0.0 or _ramp == raw:
			_reversing = false
		level = signf(_ramp) * pow(absf(_ramp), 1.5)

	# Kayma açısı tekerlek ile ön aksın hareket yönü arasındadır.
	var peak := 1.18 * cfg.peak_slip
	var course := atan2(front.dot(axes.x), maxf(speed, 2.0))
	var low := minf(0.56, peak + atan(Spring.WHEELBASE * cfg.peak_mu * 9.8 / maxf(speed * speed, 1.0)))
	var slip_lock := clampf(peak + signf(level) * course, 0.60 * peak, 0.90)
	var lock := lerpf(low, slip_lock, smoothstep(6.0, 17.0, data.forward_mps))
	if level * course > 0.0 and data.forward_mps > 3.0:
		lock = maxf(lock, slip_lock)
	data.steering = level * lock
	data.yaw_torque_nm = 0.0
	# Yalnızca serbest direksiyonda hafif hizalama. Savrulma açısı sınırlanmaz.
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
	# Durumlar yalnız telemetri içindir. Lastikler el freni oranını kullanır.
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
