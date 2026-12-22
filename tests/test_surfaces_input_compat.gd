extends SceneTree
## Automated verification of multi-surface interaction, keyboard & gamepad input,
## v1.0 backwards-compatible profiles, and minimal standalone example scene.
## Run: godot --headless --fixed-fps 120 --path . --script res://tests/test_surfaces_input_compat.gd

const Demo = preload("res://demo/main.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const Profile = preload("res://addons/simcade_drive/vehicle_profile.gd")
const InputCollector = preload("res://addons/simcade_drive/input/simcade_input_collector.gd")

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

	# 1. Multi-Surface Strip check: drive across Dry -> Wet -> Gravel -> Mud -> Ice
	demo.select_profile(2) # AWD GT
	demo.select_zone(1)    # Multi-Surface Strip
	await _wait_ticks(12)
	var seen_surfaces := {}
	var saw_soil_drag := false
	car.controls.shift_request = 1
	car.controls.throttle = 0.72
	for tick: int in 1200:
		await physics_frame
		var w0 := car.telemetry.wheels[0]
		if w0.grounded:
			seen_surfaces[w0.surface_name] = w0.grip_scale
			if w0.resistance_n > 50.0:
				saw_soil_drag = true
		if car.position.z < -265.0:
			break
	car.controls.throttle = 0.0
	for required: String in ["Dry Asphalt", "Wet Asphalt", "Gravel / Dirt", "Deep Mud", "Low-Grip Ice"]:
		_check(seen_surfaces.has(required), "Multi-surface traversed: " + required)
	_check(saw_soil_drag, "Loose surface (Gravel/Mud) applies rolling resistance force")
	print("  Multi-surface traversed: ", seen_surfaces)

	# 2. Gamepad vs Keyboard InputCollector verification (using synthetic InputEvents)
	demo.select_zone(3)
	await _wait_ticks(12)
	var collector := InputCollector.new()
	collector.joypad_device = 0

	# Feed small stick noise inside deadzone -> must stay 0.0
	var dead_ev := InputEventJoypadMotion.new()
	dead_ev.device = 0
	dead_ev.axis = JOY_AXIS_LEFT_X
	dead_ev.axis_value = 0.04
	collector.handle_input_event(dead_ev, car)
	collector.poll(1.0 / 120.0, car)
	_check(is_equal_approx(car.controls.steer, 0.0), "Gamepad stick deadzone filters tiny jitter")

	# Feed active analog steering & half throttle trigger
	var steer_ev := InputEventJoypadMotion.new()
	steer_ev.device = 0
	steer_ev.axis = JOY_AXIS_LEFT_X
	steer_ev.axis_value = 0.65
	var gas_ev := InputEventJoypadMotion.new()
	gas_ev.device = 0
	gas_ev.axis = JOY_AXIS_TRIGGER_RIGHT
	gas_ev.axis_value = 0.55
	collector.handle_input_event(steer_ev, car)
	collector.handle_input_event(gas_ev, car)
	collector.poll(1.0 / 120.0, car)
	_check(car.controls.device_type == Drive.Controls.Device.GAMEPAD, "Gamepad auto-switches active device")
	_check(car.controls.steer > 0.35 and car.controls.steer < 0.70, "Gamepad analog steer shaped cleanly (%.2f)" % car.controls.steer)
	_check(car.controls.throttle > 0.45 and car.controls.throttle < 0.60, "Gamepad analog RT throttle reads accurately (%.2f)" % car.controls.throttle)

	# Verify analog gamepad steering responds faster in 1 tick than digital keyboard ramp
	await _wait_ticks(2)
	var analog_steer_rad := absf(car.telemetry.steering)
	_check(analog_steer_rad > deg_to_rad(5.0), "Gamepad bypasses digital keyboard ramp (%.1f deg)" % rad_to_deg(analog_steer_rad))

	# Verify gamepad manual shift shoulder button + handbrake A button
	car.manual_transmission = true
	var hb_ev := InputEventJoypadButton.new()
	hb_ev.device = 0
	hb_ev.button_index = JOY_BUTTON_A
	hb_ev.pressed = true
	collector.handle_input_event(hb_ev, car)
	collector.poll(1.0 / 120.0, car)
	_check(car.controls.handbrake > 0.9, "Gamepad A button engages handbrake")
	var rb_ev := InputEventJoypadButton.new()
	rb_ev.device = 0
	rb_ev.button_index = JOY_BUTTON_RIGHT_SHOULDER
	rb_ev.pressed = true
	collector.handle_input_event(rb_ev, car)
	await _wait_ticks(4)
	_check(car.telemetry.gear == 2, "Gamepad RB triggers manual upshift")
	car.manual_transmission = false

	# Verify switching back to KEYBOARD on key event
	var kb_ev := InputEventKey.new()
	kb_ev.keycode = KEY_W
	kb_ev.pressed = true
	collector.handle_input_event(kb_ev, car)
	collector.poll(1.0 / 120.0, car)
	_check(car.controls.device_type == Drive.Controls.Device.KEYBOARD, "Keyboard event switches device back to KEYBOARD")

	# 3. v1.0.0 Backwards compatibility: bare VehicleProfile.new() with no sub-resources or gear_ratios
	var bare_profile := Profile.new()
	bare_profile.drive_type = Profile.DriveType.FWD
	bare_profile.mass_kg = 1120.0
	bare_profile.power_hp = 115.0
	bare_profile.top_speed_kmh = 185.0
	car.switch_profile(bare_profile, Demo.Track.zone_spawn(3, bare_profile.front_wheel_radius_m))
	await _wait_ticks(40)
	_check(car.telemetry.wheels[0].grounded, "Bare v1.0-style VehicleProfile.new() settles cleanly")
	car.controls.shift_request = 1
	car.controls.throttle = 1.0
	await _wait_ticks(540)
	_check(car.telemetry.speed_kmh > 50.0 and car.telemetry.gear >= 2, "Bare v1.0-style VehicleProfile accelerates & shifts (%.1f km/h, gear %d)" % [car.telemetry.speed_kmh, car.telemetry.gear])
	car.controls.throttle = 0.0

	# 4. Minimal example scene smoke test
	demo.queue_free()
	await _wait_ticks(4)
	var minimal: Node3D = preload("res://examples/minimal_vehicle.tscn").instantiate()
	minimal.set("use_input_collector", false)
	root.add_child(minimal)
	await _wait_ticks(80)
	var min_car: Drive = minimal.get("car")
	_check(min_car != null and min_car.telemetry.wheels[0].grounded, "examples/minimal_vehicle.tscn spawns & settles")
	min_car.controls.throttle = 1.0
	min_car.controls.shift_request = 1
	await _wait_ticks(180)
	_check(min_car.telemetry.speed_kmh > 25.0, "examples/minimal_vehicle.tscn accelerates cleanly (%.1f km/h)" % min_car.telemetry.speed_kmh)

	print("TEST_SURFACES_INPUT_COMPAT | Failures: %d" % _failed)
	quit(1 if _failed > 0 else 0)
