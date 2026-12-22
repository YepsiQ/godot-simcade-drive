extends SceneTree
## Automated core physics & suspension proving-strip verification.
## Run: godot --headless --fixed-fps 120 --path . --script res://tests/test_core_physics.gd

const Demo = preload("res://demo/main.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const SuspensionTuning = preload("res://addons/simcade_drive/suspension_tuning.gd")

var _failed: int = 0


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

	_check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt Physics active")
	_check(Engine.physics_ticks_per_second == 120 and is_physics_interpolation_enabled(), "120 Hz + interpolation")

	# 1. Static equilibrium in 5-Ray PATCH mode
	await _wait_ticks(100)
	for i: int in 4:
		var w := car.telemetry.wheels[i]
		var expected := car.get_suspension_droop(i < 2)
		_check(w.grounded and absf(w.compression_m - expected) < 0.004, "PATCH static equilibrium wheel %d (%.4f vs %.4f)" % [i, w.compression_m, expected])

	# 2. Static equilibrium in legacy SPHERE mode
	car.set_contact_mode(SuspensionTuning.ContactMode.SPHERE)
	await _wait_ticks(80)
	for i: int in 4:
		var w := car.telemetry.wheels[i]
		var expected := car.get_suspension_droop(i < 2)
		_check(w.grounded and absf(w.compression_m - expected) < 0.006, "SPHERE static equilibrium wheel %d" % i)
	car.set_contact_mode(SuspensionTuning.ContactMode.PATCH)
	await _wait_ticks(40)

	# 3. Acceleration, wheel spin, steering roll, braking dive, stop, reverse, reset
	car.controls.device_type = Drive.Controls.Device.KEYBOARD
	car.controls.throttle = 1.0
	car.controls.shift_request = 1
	await _wait_ticks(280)
	_check(car.telemetry.speed_kmh > 45.0 and car.telemetry.wheels[2].spin_rate < -5.0, "Acceleration & wheel spin (%.1f km/h)" % car.telemetry.speed_kmh)

	car.controls.steer = 1.0
	await _wait_ticks(80)
	_check(car.position.x > 1.2 and car.telemetry.pose.roll > 0.015, "Right turn & body roll")

	car.controls.steer = 0.0
	car.controls.throttle = 0.0
	car.controls.brake = 1.0
	await _wait_ticks(35)
	_check(car.telemetry.braking and car.telemetry.pose.pitch < -0.01, "Service brake & nose dive")
	await _wait_ticks(160)
	_check(car.linear_velocity.length() < 0.15, "Full stop under braking")

	# Reverse
	car.controls.brake = 0.0
	car.controls.shift_request = -1
	car.controls.throttle = 0.8
	await _wait_ticks(120)
	_check(car.telemetry.gear == -1 and car.telemetry.forward_mps < -1.5, "Reverse gear engagement & motion")
	car.controls.throttle = 0.0

	# 4. Suspension Proving Strip (curb, bump, washboard, staggered, 12% ramp jump & landing)
	demo.select_zone(2)
	await _wait_ticks(15)
	var start := car.position
	_check(absf(start.x - Demo.Track.SUSP_X) < 0.1 and car.linear_velocity.length() < 0.05, "Suspension strip spawn & reset")

	var curb_split := 0.0
	var staggered_split := 0.0
	var ramp_slope_ok := false
	var airborne_ticks := 0
	var landed_clean := false
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	for tick: int in 1400:
		await physics_frame
		var w := car.telemetry.wheels
		var z := car.position.z
		if z < -20.0 and z > -27.0:
			curb_split = maxf(curb_split, absf(w[0].compression_m - w[1].compression_m))
		if z < -98.0 and z > -116.0:
			staggered_split = maxf(staggered_split, absf(w[0].compression_m - w[1].compression_m))
		var grounded := 0
		for wh: Drive.Telemetry.Wheel in w:
			grounded += int(wh.grounded)
		if z < -136.0 and z > -145.0 and grounded == 4:
			var n := w[0].normal
			if absf(n.z / maxf(0.1, n.y) - 0.12) < 0.02:
				ramp_slope_ok = true
		if grounded == 0 and z < -145.0 and z > -195.0:
			airborne_ticks += 1
		if z < -170.0 and grounded == 4 and absf(car.position.y - start.y) < 0.08:
			landed_clean = true
			if tick > 700:
				break
	car.controls.throttle = 0.0

	_check(curb_split > 0.025, "Single-side 6cm curb split (%.0f mm)" % (curb_split * 1000.0))
	_check(staggered_split > 0.025, "Staggered asymmetric bump split (%.0f mm)" % (staggered_split * 1000.0))
	_check(ramp_slope_ok, "12% ramp slope contact normal")
	_check(airborne_ticks >= 12 and landed_clean, "Ramp flight (%d ticks) and clean landing" % airborne_ticks)

	print("TEST_CORE_PHYSICS | Failures: %d | Curb split: %.0f mm | Staggered: %.0f mm | Air: %.2f s" % [
		_failed, curb_split * 1000.0, staggered_split * 1000.0, airborne_ticks / 120.0
	])
	quit(1 if _failed > 0 else 0)
