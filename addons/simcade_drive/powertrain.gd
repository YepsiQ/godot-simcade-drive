class_name SimcadePowertrain
extends RefCounted

const Profile = preload("vehicle_profile.gd")
const Config = preload("profile_compiler.gd")
const Controls = preload("vehicle_input_state.gd")
const Data = preload("vehicle_telemetry.gd")
const Spring = preload("suspension.gd")
# Vites başına kesici hızının profil son hızına oranı.
const SPEEDS := [0.27, 0.42, 0.57, 0.73, 0.89, 1.065]
const SHIFT_TIME := 0.16
var _shift_left: float = 0.0

func step(cmd: Controls, data: Data, p: Profile, cfg: Config, dt: float, hard_hit: bool) -> void:
	var speed := absf(data.forward_mps)
	var old := data.gear
	_shift_left = maxf(0.0, _shift_left - dt)
	data.recovery_left = maxf(data.recovery_left - dt, 0.0)
	if hard_hit and old > 0:
		# Darbeden sonraki hıza uygun vitese tek adımda, tork kesmeden geç.
		data.gear = 1
		while data.gear < old and speed > 0.91 * cfg.vmax * SPEEDS[data.gear - 1]:
			data.gear += 1
		_shift_left = 0.0
		data.recovery_left = cfg.tuning.recovery_seconds
	elif cmd.shift_request != 0 and cmd.shift_request * data.forward_mps >= -0.25 and old * cmd.shift_request < 0:
		data.gear = signi(cmd.shift_request)
		_shift_left = 0.0
	elif old > 0 and _shift_left == 0.0:
		if old < SPEEDS.size() and speed > cfg.vmax * SPEEDS[old - 1] * 0.96:
			data.gear += 1
		elif old > 1 and speed < cfg.vmax * SPEEDS[old - 2] * 0.76:
			data.gear -= 1
		if old != data.gear:
			_shift_left = SHIFT_TIME

	var cutoff: float = 11.0 if data.gear < 0 else cfg.vmax * SPEEDS[data.gear - 1]
	var gas := clampf(cmd.throttle, 0.0, 1.0) if cmd.brake == 0.0 else 0.0
	var rev := clampf(maxf(speed / cutoff, gas * 0.32), 900.0 / cfg.redline, 1.0)
	data.rpm = lerpf(data.rpm, cfg.redline * rev, 1.0 - exp(-18.0 * dt))
	# Normalize tork eğrisinden motor torku ve toplam dişli oranı.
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
	elif data.gear == SPEEDS.size():
		force *= 1.0 - smoothstep(cfg.vmax, cfg.vmax * 1.04, speed)
	if gas == 0.0 and cmd.brake == 0.0:
		force = -clampf(data.forward_mps, -1.0, 1.0) * p.mass_kg * (0.48 + rev * 0.74)

	var w := data.wheels
	var front_share := 1.0 if p.drive_type == Profile.DriveType.FWD else 0.0
	if p.drive_type == Profile.DriveType.AWD:
		front_share = p.front_split
	_axle(w[0], w[1], force * front_share, cfg)
	_axle(w[2], w[3], force * (1.0 - front_share), cfg)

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
	state.apply_central_force(-v * v.length() * cfg.drag - up * v.length_squared() * cfg.downforce)
