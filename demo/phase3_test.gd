extends "phase1_test.gd"

# godot --headless --fixed-fps 120 --script res://demo/phase3_test.gd
var _car: Drive
var _demo: Demo
var _hits: Array[Drive.Guard.Impact] = []

func _run() -> void:
	_demo = preload("main.tscn").instantiate()
	root.add_child(_demo)
	_car = _demo.car
	_car.impact_occurred.connect(func(hit: Drive.Guard.Impact) -> void: _hits.append(hit))
	_check(Engine.physics_ticks_per_second == 120, "120 Hz")
	_check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "Jolt")
	await _select(KEY_3)
	_key(KEY_W, true)
	await _wait_ticks(180)
	_key(KEY_D, true)
	await _wait_ticks(42)
	_check(_car.telemetry.speed_kmh > 60.0 and _car.angular_velocity.y < -0.1, "Hızlanma ve dönüş")
	_key(KEY_SHIFT, true)
	await _wait_ticks(120)
	_check(absf(_car.telemetry.rear_slip) > deg_to_rad(55.0), "Uzun el freninde serbest savrulma")
	_check(_hits.is_empty() and _car.telemetry.yaw_torque_nm == 0.0, "Normal sürüşe müdahale")
	_key(KEY_D, false)
	_key(KEY_W, false)
	_key(KEY_SHIFT, false)
	for lane: int in 3:
		await _approach(lane)
	await _special_lanes()
	print("Faz 3.5 | Hata %d" % _failed)
	quit(1 if _failed else 0)

func _select(key: Key) -> void:
	_key(key, true)
	await _wait_ticks(8)
	_key(key, false)

func _approach(lane: int) -> void:
	var key: Key = [KEY_4, KEY_5, KEY_6][lane]
	await _select(key)
	_hits.clear()
	_check(_car.telemetry.recovery_left == 0.0, "Sıfırlamada tork desteği")
	_key(KEY_W, true)
	var gear := 1
	for tick: int in 850:
		gear = _car.telemetry.gear
		await physics_frame
		if not _hits.is_empty():
			break
	_key(KEY_W, false)
	_check(not _hits.is_empty(), "Bariyer teması")
	if _hits.is_empty():
		return
	var hit := _hits[0]
	var ratio := hit.speed_after / hit.speed_before
	var after := _car.telemetry.gear
	var target: int = Demo.Track.ANGLES[lane]
	_check(hit.speed_before > 25.0 and absf(hit.angle_deg - target) < 1.0 and hit.zone == lane, "Giriş hızı ve bölge")
	# Darbe kaydı yatay hızı bildirir. Tekerlek kalkışındaki düşey bileşeni ayır.
	var planar := _car.linear_velocity.slide(Vector3.UP).length()
	_check(absf(planar - hit.speed_after) < 0.14, "Yatay çıkış hızı")
	if lane == 0:
		var e := _car.linear_velocity.dot(hit.normal) / (hit.speed_before * sin(deg_to_rad(hit.angle_deg)))
		_check(ratio > 0.72 and ratio < 0.90 and e > 0.04 and e < 0.11, "Sıyırma ve sürtünme")
		_check(not hit.hard and _car.telemetry.recovery_left == 0.0, "Sıyırmada destek yok")
	else:
		_check(hit.hard and after < gear and _car.telemetry.recovery_left > 1.95, "Ani vites düşüşü ve tork kurtarması")
		if lane == 1:
			_check(ratio >= 0.50 and ratio <= 0.70, "Eğik darbe hız kaybı")
		else:
			_check(hit.speed_after < 0.5 and hit.delta_v.y <= 1.501, "Düşük sekme ve dikey tavan")
	var lift_ticks := 0
	var peak_fov := 0.0
	var shake := 0.0
	var yaw := 0.0
	for i: int in 54:
		var w := _car.telemetry.wheels
		if lane == 1 and not w[1].grounded and not w[3].grounded and w[0].grounded:
			lift_ticks += 1
		if lane == 2 and not w[2].grounded and not w[3].grounded and w[0].grounded and w[1].grounded:
			lift_ticks += 1
		peak_fov = maxf(peak_fov, _demo.camera.fov)
		shake = maxf(shake, absf(_car.telemetry.pose.impact_shake))
		yaw = maxf(yaw, absf(_car.angular_velocity.y))
		await physics_frame
	if lane == 0:
		_check(absf(_car.basis.z.dot(hit.normal)) < 0.10, "Duvar teğetine hizalanma")
	else:
		_check(lift_ticks > 4 and peak_fov > 55.0, "Tekerleklerin yük boşaltması ve kamera şoku")
		_check(absf(_car.telemetry.recovery_left - 1.55) < 0.03, "Toparlanma süresi")
	_check(_hits.size() == 1 and shake > 0.01, "Tek olay ve görsel darbe")
	_check(yaw <= 3.05 and _car.basis.y.y > 0.95, "Dönüş hızı ve devrilme")
	print("%d° | %.1f → %.1f km/sa | %d → %d vites | %.2f rad/s | şok %.0f mm | temas kaybı %.2f sn" %
		[target, hit.speed_before * 3.6, hit.speed_after * 3.6, gear, after, yaw, shake * 1000.0, lift_ticks / 120.0])

func _special_lanes() -> void:
	await _select(KEY_7)
	var target := _demo.track.targets[1]
	var start := target.position
	_hits.clear()
	_key(KEY_W, true)
	for i: int in 850:
		await physics_frame
		if target.position.distance_to(start) > 1.0:
			break
	_key(KEY_W, false)
	_check(not _hits.is_empty() and _hits[0].zone == Drive.Guard.Zone.VEHICLE, "Dinamik darbe")
	_check(target.linear_velocity.length() > 2.0, "Ağırlıklı hedef hareketi")
	await _select(KEY_8)
	_check(target.position.distance_to(start) < 0.1, "Hedef sıfırlama")
	_key(KEY_W, true)
	var height := 0.0
	for i: int in 900:
		await physics_frame
		height = maxf(height, _car.position.y)
		if _car.basis.y.y < -0.75:
			break
	_key(KEY_W, false)
	_check(_car.basis.y.y < -0.75 and height < 3.0, "Asimetrik rampada takla ve yükseklik")
	await _select(KEY_R)
	_check(_car.position.distance_to(Demo.Track.barrier_spawn(4)) < 0.05 and _car.basis.y.y > 0.99, "Tersken R")
	_check(_car.angular_velocity.length() < 0.1 and _car.linear_velocity.length() < 0.1, "Duruş")
	_check(is_equal_approx(_demo.camera.fov, 54.0) and _demo.hud.hit == null, "Kamera ve darbe sıfırlama")
