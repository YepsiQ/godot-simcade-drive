extends RefCounted

const Body = preload("res://addons/simcade_drive/simcade_body.gd")
const Data = preload("res://addons/simcade_drive/vehicle_telemetry.gd")

# Simcade derives wheel RPM from road speed. For the optional stationary
# demonstration, run its powertrain against a separate set of wheel states.
# These states feed the visible rims, stamp and spray, never the Jolt solver.
var _drive := Body.Powertrain.new()
var _command := Body.Controls.new()
var _config: Body.Config
var _contact := Data.new()
var held := false

func sample(body: Body, dt: float, soil: int) -> Data:
	var real := body.telemetry
	var requested := Input.is_key_pressed(KEY_B) and real.speed_kmh < 1.5
	if not requested or not (real.wheels[2].grounded or real.wheels[3].grounded):
		held = false
		return real
	if not held:
		_config = Body.Config.new(body.profile)
		_command.throttle = 1.0
		for i in 4:
			_contact.wheels[i].spin_rad = real.wheels[i].spin_rad
			_contact.wheels[i].spin_rate = real.wheels[i].spin_rate
	held = true
	for i in 4:
		var src := real.wheels[i]
		var w := _contact.wheels[i]
		w.grounded = src.grounded
		w.load_n = src.load_n
		w.normal = src.normal
		w.point = src.point
		w.steer_rad = src.steer_rad
		w.slip_angle = src.slip_angle
	_drive.step(_command, _contact, body.profile, _config, dt, false)
	var radius := Body.Suspension.RADIUS
	var limit: float = _config.vmax * _config.speeds[0] / radius
	var resistance: float = [0.65, 0.49, 0.36][soil]
	for i in [2, 3]:
		var w := _contact.wheels[i]
		var torque := maxf(0.0, w.drive_n - resistance * w.load_n) * radius
		var target := -limit * clampf(torque / 380.0, 0.0, 1.0) if w.grounded else 0.0
		w.spin_rate = move_toward(w.spin_rate, target, dt * (38.0 + torque / 2.1))
		w.spin_rad = wrapf(w.spin_rad + w.spin_rate * dt, -PI, PI)
		w.slip_ratio = smoothstep(0.0, 4.0, absf(w.spin_rate) * radius)
	return _contact
