extends "phase1_test.gd"

# Aynı klavye olaylarıyla üç profilin sahnedeki gerçek sürüşünü ölç.
var _demo: Demo
var _car: Drive
var _modes: int
var _shifts: int

func _run() -> void:
	_demo = preload("main.tscn").instantiate()
	root.add_child(_demo)
	_car = _demo.car
	_car.gear_changed.connect(func(_gear: int) -> void: _shifts += 1)
	_car.drift_state_changed.connect(func(mode: int) -> void: _modes |= 1 << mode)
	_key(KEY_TAB, true)
	await _wait_ticks(5)
	_key(KEY_TAB, false)
	_check(_demo.open_pad, "Daire alanı")
	var last_time := 15.0
	for i: int in 3:
		var key: Key = [KEY_1, KEY_2, KEY_3][i]
		_key(key, true)
		await _wait_ticks(12)
		_key(key, false)
		_check(_car.profile.drive_type == i and _car.mass == _car.profile.mass_kg, "Profil ve kütle")
		_check(_car.get_child_count() == 5 and _car.telemetry.speed_kmh < 0.1, "Tek şasi, dört prob")
		_shifts = 0
		_key(KEY_W, true)
		var ticks := 0
		while _car.telemetry.speed_kmh < 100.0 and ticks < 1800:
			await physics_frame
			ticks += 1
			if ticks == 100:
				var w := _car.telemetry.wheels
				_check((w[0].drive_n > 0) == (i != 1) and (w[2].drive_n > 0) == (i != 0), "Çekiş dağılımı")
				if i == 2:
					var front := w[0].drive_n + w[1].drive_n
					var split := front / (front + w[2].drive_n + w[3].drive_n)
					_check(split >= 0.30 and split <= 0.35, "AWD ön aks payı")
		var seconds := ticks / 120.0
		_check(seconds < last_time and _shifts > 0 and _car.telemetry.rpm > 900, "Güç ve otomatik vites")
		last_time = seconds
		_key(KEY_W, false)
		print("%d HP | 0-100 %.2f s" % [_car.profile.power_hp, seconds])
		for held: bool in [false, true]:
			var inside := await _slide(i, false, held)
			var counter := await _slide(i, true, held)
			_check(inside.x > counter.x + 6.0 and inside.y > 10.0 and counter.y < -10.0, "Driftte gerçek yön ve dönüş hızı")
			_check(inside.z > counter.z + 8.0, "Driftte kontra arka kaymayı azaltmalı")
			print("Shift ", "basılı" if held else "bırakıldı", " | İçeri / kontra (yön, °/s, kayma) ",
				inside.snapped(Vector3.ONE * 0.1), " / ", counter.snapped(Vector3.ONE * 0.1))
	for kmh: int in [100, 180, 250]:
		await _corner(kmh)
	print("Faz 2 | Hata %d" % _failed)
	quit(1 if _failed else 0)

func _slide(index: int, reverse_steer: bool, held: bool) -> Vector3:
	_key(KEY_R, true)
	await _wait_ticks(8)
	_key(KEY_R, false)
	_modes = 0
	var response := Vector3.ZERO
	_key(KEY_W, true)
	for tick: int in 800:
		await physics_frame
		if _car.telemetry.speed_kmh >= 60.0:
			break
	var steer := KEY_A if index == 0 else KEY_D
	var opposite := KEY_D if steer == KEY_A else KEY_A
	var side := -1.0 if steer == KEY_A else 1.0
	var heading := Vector3.ZERO
	_key(steer, true)
	var peak := 0.0
	for tick: int in 350:
		if tick == 42:
			_key(KEY_SHIFT, true)
		if tick == 74:
			var wheels := _car.telemetry.wheels
			_check(wheels[0].lateral_grip == 1.0 and absf(wheels[2].lateral_grip - 0.46) < 0.01, "Yalnız arka aks")
			_check(absf(wheels[2].spin_rate) < 0.01 and absf(wheels[3].spin_rate) < 0.01, "Arka tekerlek kilidi")
			if not held:
				_key(KEY_SHIFT, false)
		if tick == 86:
			_check(_car.telemetry.drift_state == Drive.Telemetry.Drift.DRIFT_HOLD, "Ortak drift başlangıcı")
			heading = _car.basis.z
			if reverse_steer:
				_key(steer, false)
				_key(opposite, true)
		if tick == 92 and not held:
			_check(absf(_car.telemetry.lock_amount - 0.5) < 0.10, "Kademeli el freni bırakma")
		if tick == 110:
			var grip := 0.46 if held else 1.0
			_check(absf(_car.telemetry.wheels[2].lateral_grip - grip) < 0.01, "Arka aks tutuşu")
			_check(side * _car.telemetry.steering * (-1.0 if reverse_steer else 1.0) > 0.0, "Aktif tuşun yönü")
		if tick == 132:
			var yaw := -side * _car.angular_velocity.dot(_car.basis.y)
			response = Vector3(-side * heading.signed_angle_to(_car.basis.z, Vector3.UP),
				yaw, -side * _car.telemetry.rear_slip) * (180.0 / PI)
			if held:
				_key(KEY_SHIFT, false)
				_key(opposite if reverse_steer else steer, false)
				_key(KEY_W, false)
				return response
			if reverse_steer:
				_key(opposite, false)
				_key(KEY_W, false)
		if tick == 156 and not reverse_steer:
			_check(_car.telemetry.drift_state == Drive.Telemetry.Drift.DRIFT_HOLD, "Gazla drift")
			_key(steer, false)
			if index == 1:
				_key(KEY_A, true)
			else:
				_key(KEY_W, false)
		if tick == 180:
			_key(KEY_A, false)
			_key(KEY_W, false)
		await physics_frame
		var data := _car.telemetry
		var angle := absf(rad_to_deg(data.rear_slip))
		if absf(_body_slip()) < 8.0:
			_check(data.yaw_torque_nm == 0.0, "Eşik altında destek")
		peak = maxf(peak, angle)
	_check(_modes == 15 and peak > 12.0 and peak < 40.0, "Dört drift durumu ve açı")
	_check(absf(_car.telemetry.rear_slip) < 0.035 and absf(_car.angular_velocity.y) < 0.08, "Toparlanma")
	return response

func _body_slip() -> float:
	var v := _car.basis.transposed() * _car.linear_velocity
	return rad_to_deg(atan2(v.x, -v.z))

func _corner(kmh: int) -> void:
	# Düz zeminin köşegeninde AWD, test hızına kendi motoruyla ulaşır.
	_car.reset_to(Transform3D(Basis(Vector3.UP, -0.36), Vector3(38, 0.34, 336)))
	await _wait_ticks(12)
	_key(KEY_W, true)
	for t: int in 2100:
		await physics_frame
		if _car.telemetry.speed_kmh >= kmh:
			break
	_check(absf(_car.telemetry.speed_kmh - kmh) < 1.0, "Viraja giriş hızı")
	var key := KEY_A if kmh == 180 else KEY_D
	var side := -1.0 if key == KEY_A else 1.0
	var initial := _car.basis.z
	var previous := _car.linear_velocity
	var onset := 0.0
	var sustained := 0.0
	var slip := 0.0
	var peak_beta := 0.0
	_key(key, true)
	for tick: int in 120:
		await physics_frame
		var v := _car.linear_velocity
		var lateral_g := side * (v - previous).dot(previous.cross(Vector3.UP).normalized()) * 120.0 / 9.8
		previous = v
		if tick < 36:
			onset += lateral_g / 36.0
		else:
			sustained += lateral_g / 84.0
		if tick >= 60:
			var w := _car.telemetry.wheels
			slip += side * (w[0].slip_angle + w[1].slip_angle) / 120.0
		peak_beta = maxf(peak_beta, absf(_body_slip()))
		_check(_car.telemetry.yaw_torque_nm == 0.0, "Normal viraja tork müdahalesi")
	_key(key, false)
	_key(KEY_W, false)
	var yaw_rate := -side * rad_to_deg(initial.signed_angle_to(_car.basis.z, Vector3.UP))
	var ratio := slip / Drive.Config.new(_car.profile).peak_slip
	print("AWD %d km/sa | ilk 0,3 s %.2f g | devam %.2f g | %.1f °/s | ön kayma %.2f × tepe" % [kmh, onset, sustained, yaw_rate, ratio])
	_check(onset > 0.50 and sustained > 1.12, "İlk tepki ve sürekli yanal ivme")
	_check(yaw_rate > rad_to_deg(9.8 / (kmh / 3.6)) and peak_beta < 8.0, "Dönüş ve gövde kayması")
	_check(ratio >= 1.15 and ratio <= 1.20, "Ön lastik kayma bandı")
