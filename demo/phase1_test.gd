extends SceneTree

# godot --headless --fixed-fps 120 --script res://demo/phase1_test.gd
const Demo = preload("main.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
var _failed: int = 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	if not ok:
		_failed += 1
		push_error(label)

func _key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)

func _wait_ticks(count: int) -> void:
	for i: int in count:
		await physics_frame

func _run() -> void:
	var demo: Demo = preload("main.tscn").instantiate()
	root.add_child(demo)
	var car := demo.car
	var start := car.position
	_check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt")
	_check(Engine.physics_ticks_per_second == 120 and is_physics_interpolation_enabled(), "120 Hz + interpolasyon")
	await _wait_ticks(120)
	for wheel: Drive.Telemetry.Wheel in car.telemetry.wheels:
		_check(wheel.grounded and absf(wheel.compression_m - Drive.Suspension.SAG) < 0.002, "Statik denge")
	_key(KEY_W, true)
	await _wait_ticks(180)
	_check(car.telemetry.pose.pitch > 0.01 and car.telemetry.wheels[0].spin_rate < -1.0, "Gaz ve tekerlek dönüşü")
	_key(KEY_D, true)
	await _wait_ticks(90)
	_check(car.position.x > 0.4 and car.telemetry.pose.roll > 0.02, "Sağa dönüşte yatış")
	_key(KEY_D, false)
	_key(KEY_W, false)
	_key(KEY_SPACE, true)
	await _wait_ticks(45)
	_check(car.telemetry.braking and car.telemetry.pose.pitch < -0.02, "Fren ve dalış")
	await _wait_ticks(150)
	_check(car.linear_velocity.length() < 0.05, "Durma")
	_key(KEY_SPACE, false)
	_key(KEY_S, true)
	await _wait_ticks(100)
	_check(car.telemetry.gear == -1 and car.telemetry.forward_mps < -1.0, "Geri")
	_key(KEY_S, false)
	_key(KEY_R, true)
	await _wait_ticks(8)
	_key(KEY_R, false)
	_check(car.position.distance_to(start) < 0.005 and car.linear_velocity.length() < 0.01, "Sıfırlama")

	var split := 0.0
	var airborne := 0
	var slope_ok := false
	var landed := false
	_key(KEY_W, true)
	for i: int in 1560:
		await physics_frame
		var wheels := car.telemetry.wheels
		if car.position.z < -37.0 and car.position.z > -54.0:
			split = maxf(split, absf(wheels[0].compression_m - wheels[1].compression_m))
		var contacts := 0
		for wheel: Drive.Telemetry.Wheel in wheels:
			contacts += int(wheel.grounded)
		if car.position.z < -78.0 and car.position.z > -82.0 and contacts == 4:
			var normal := wheels[0].normal
			slope_ok = absf(normal.z / normal.y - 0.12) < 0.001
		if contacts == 0 and car.position.z < -85.0 and car.position.z > -110.0:
			airborne += 1
		if car.position.z < -110 and contacts == 4 and absf(car.position.y - start.y) < 0.02:
			landed = true
	_key(KEY_W, false)
	_check(split > 0.025, "Tek taraflı tümsek")
	_check(slope_ok and airborne > 20 and landed, "Rampa eğimi ve iniş")
	_check(car.position.z < -178 and car.position.z > -181 and car.linear_velocity.length() < 1.0, "Duvar")
	print("Faz 1 | Hata %d | Sağ-sol farkı %.0f mm | Havada %.2f s" % [_failed, split * 1000, airborne / 120.0])
	quit(1 if _failed else 0)
