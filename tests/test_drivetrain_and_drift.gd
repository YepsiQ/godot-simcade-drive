extends SceneTree
## Automated FWD / RWD / AWD drivetrain, manual shifting, burnout, drift, and feel preset tests.
## Run: godot --headless --fixed-fps 120 --path . --script res://tests/test_drivetrain_and_drift.gd

const Demo = preload("res://demo/main.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const Handling = preload("res://addons/simcade_drive/handling.gd")

var _failed: int = 0
var _shifts: int = 0
var _modes: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed += 1
		push_error("[FAIL] " + label)


func _wait_ticks(count: int) -> void:
	for i: int in count:
		await physics_frame


func _run() -> void:
	var demo: Demo = preload("res://demo/main.tscn").instantiate()
	root.add_child(demo)
	demo.autopilot_active = true
	var car := demo.car
	car.gear_changed.connect(func(_g: int) -> void: _shifts += 1)
	car.drift_state_changed.connect(func(mode: int) -> void: _modes |= 1 << mode)

	# Move to the open Drift Arena for unobstructed acceleration & drift tests
	demo.select_zone(3)
	await _wait_ticks(12)

	var prev_0_100 := 15.0
	for idx: int in 3:
		demo.select_profile(idx)
		await _wait_ticks(12)
		_check(car.profile.drive_type == idx and is_equal_approx(car.mass, car.profile.mass_kg), "Profile switch %d" % idx)
		_shifts = 0
		car.controls.device_type = Drive.Controls.Device.KEYBOARD
		car.controls.shift_request = 1
		car.controls.throttle = 1.0
		var ticks := 0
		while car.telemetry.speed_kmh < 100.0 and ticks < 1600:
			await physics_frame
			ticks += 1
			if ticks == 90:
				var w := car.telemetry.wheels
				_check((w[0].drive_n > 10.0) == (idx != 1) and (w[2].drive_n > 10.0) == (idx != 0), "Drive axle split layout %d" % idx)
				if idx == 2:
					var front := w[0].drive_n + w[1].drive_n
					var split := front / maxf(1.0, front + w[2].drive_n + w[3].drive_n)
					_check(split >= 0.30 and split <= 0.38, "AWD front torque split (%.2f)" % split)
		var sec := ticks / 120.0
		_check(sec < prev_0_100 and _shifts > 0 and car.telemetry.rpm > 1200.0, "0-100 acceleration & auto shift profile %d (%.2fs)" % [idx, sec])
		prev_0_100 = sec
		car.controls.throttle = 0.0
		print("  Profile %s (%d HP): 0-100 km/h in %.2f s (%d shifts)" % [car.profile.display_name, roundi(car.profile.power_hp), sec, _shifts])

	# Test Manual Transmission & Standing Burnout on RWD (index 1)
	demo.select_profile(1)
	await _wait_ticks(12)
	car.manual_transmission = true
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	await _wait_ticks(100)
	var gear_before := car.telemetry.gear
	car.request_shift(1)
	await _wait_ticks(20)
	_check(car.telemetry.gear == gear_before + 1, "Manual upshift (%d -> %d)" % [gear_before, car.telemetry.gear])
	car.controls.throttle = 0.0
	await _wait_ticks(40)
	car.request_shift(-1)
	await _wait_ticks(20)
	_check(car.telemetry.gear == gear_before, "Manual downshift back to %d" % gear_before)
	car.manual_transmission = false

	# Standing burnout test (RWD W+S at rest)
	demo.reset_now()
	await _wait_ticks(12)
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	car.controls.brake = 1.0
	await _wait_ticks(100)
	var rear_rim_kmh := -car.telemetry.wheels[2].spin_rate * car.telemetry.wheels[2].radius * 3.6
	_check(car.telemetry.burnout and rear_rim_kmh > 15.0 and car.telemetry.speed_kmh < 4.0, "RWD standing burnout (rim %.1f km/h, car %.1f km/h)" % [rear_rim_kmh, car.telemetry.speed_kmh])
	car.controls.throttle = 0.0
	car.controls.brake = 0.0

	# Drift countersteer vs hold-in steer divergence test on RWD
	var hold_in := await _run_slide(demo, car, false)
	var counter := await _run_slide(demo, car, true)
	_check(hold_in.y > 10.0 and counter.y < hold_in.y - 12.0, "Drift countersteer alters yaw rate (in=%.1f, counter=%.1f deg/s)" % [hold_in.y, counter.y])
	_check(hold_in.z > counter.z + 5.0, "Drift countersteer reduces rear slip (in=%.1f, counter=%.1f deg)" % [hold_in.z, counter.z])
	print("  Drift slide check | Hold-in vs Counter yaw=%.1f / %.1f deg/s | slip=%.1f / %.1f deg" % [hold_in.y, counter.y, hold_in.z, counter.z])

	# Live feel presets check (Balanced / Agile / Smooth) without resetting velocity
	demo.reset_now()
	await _wait_ticks(12)
	car.controls.throttle = 1.0
	await _wait_ticks(100)
	var spd_before := car.telemetry.speed_kmh
	demo.select_feel(int(Handling.FeelPreset.AGILE))
	_check(is_equal_approx(car.get_compiled_config().handling.rise, 11.5), "Agile feel preset applied live")
	demo.select_feel(int(Handling.FeelPreset.SMOOTH))
	_check(is_equal_approx(car.get_compiled_config().handling.rise, 8.0), "Smooth feel preset applied live")
	demo.select_feel(int(Handling.FeelPreset.BALANCED))
	_check(is_equal_approx(car.get_compiled_config().handling.rise, 9.5), "Balanced feel preset applied live")
	_check(absf(car.telemetry.speed_kmh - spd_before) < 1.5, "Live feel preset preserves vehicle speed")
	car.controls.throttle = 0.0

	print("TEST_DRIVETRAIN_AND_DRIFT | Failures: %d" % _failed)
	quit(1 if _failed > 0 else 0)


func _run_slide(demo: Demo, car: Drive, countersteer: bool) -> Vector3:
	demo.reset_now()
	await _wait_ticks(12)
	_modes = 0
	car.controls.device_type = Drive.Controls.Device.KEYBOARD
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	for t: int in 600:
		await physics_frame
		if car.telemetry.speed_kmh >= 68.0:
			break
	car.controls.steer = 1.0
	var heading := Vector3.ZERO
	var res := Vector3.ZERO
	for tick: int in 240:
		if tick == 38:
			car.controls.handbrake = 1.0
		if tick == 72:
			car.controls.handbrake = 0.0
		if tick == 82:
			heading = car.basis.z
			car.controls.steer = -1.0 if countersteer else 1.0
		if tick == 128:
			var yaw := -car.angular_velocity.dot(car.basis.y)
			res = Vector3(
				-heading.signed_angle_to(car.basis.z, Vector3.UP),
				yaw,
				-car.telemetry.rear_slip,
			) * (180.0 / PI)
			break
		await physics_frame
	car.controls.steer = 0.0
	car.controls.throttle = 0.0
	car.controls.handbrake = 0.0
	_check((_modes & (1 << Drive.Telemetry.Drift.DRIFT_HOLD)) != 0, "Reached DRIFT_HOLD state")
	return res
