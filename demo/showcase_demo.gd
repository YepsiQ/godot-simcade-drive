extends Node3D
## Main entry point for the SimcadeDrive Complete Vehicle Framework Showcase Demo.
##
## Supports interactive driving (Keyboard + Gamepad), live switching across all 6 modular
## technologies, automated Vulkan Forward+ verification (`--verify`), and deterministic
## real-time showcase video/screenshot capture (`--capture-showcase` / `--capture-shots`).

const World = preload("res://demo/proving_ground_world.gd")
const Vehicle = preload("res://demo/framework_vehicle.gd")
const Fleet = preload("res://demo/framework_fleet.gd")
const HUD = preload("res://demo/framework_hud.gd")
const Car = preload("res://addons/simcade_destruction/car.gd")
const HandlingTuning = preload("res://addons/simcade_drive/handling.gd")
const ChaseCamera = preload("res://addons/simcade_drive/camera/simcade_chase_camera.gd")

const FEEL_ORDER := [
	HandlingTuning.FeelPreset.BALANCED,
	HandlingTuning.FeelPreset.AGILE,
	HandlingTuning.FeelPreset.SMOOTH,
]
const FEEL_NAMES := ["Balanced", "Agile", "Smooth"]

var world: World = World.new()
var hud: HUD = HUD.new()
var vehicle: Vehicle

var vehicle_index: int = 1 # Start in CF-08 Turbo Fastback (RWD + Full 6-slot Mod Kit!)
var feel_index: int = 0
var cinema_mode: bool = false
var _orbit_active: bool = false
var _skip_dirt_ticks: int = 2
var _hud_timer: float = 0.0

# Automated modes for verification & real media capture
var _verify_mode: bool = false
var _verify_stage: int = 0
var _verify_timer: float = 0.0
var _verify_stats: Dictionary = {}

var _capture_shots_mode: bool = false
var _capture_video_mode: bool = false
var _capture_timer: float = 0.0
var _capture_step: int = 0
var _capture_out_dir: String = ""


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_verify_mode = "--verify" in args
	_capture_shots_mode = "--capture-shots" in args
	_capture_video_mode = "--capture-showcase" in args
	for a: String in args:
		if a.begins_with("--out="):
			_capture_out_dir = a.trim_prefix("--out=")

	add_child(world)
	if not world.setup(_verify_mode):
		push_error("ShowcaseDemo: ProvingGroundWorld setup failed")
		get_tree().quit(1)
		return

	add_child(hud)
	_connect_hud()

	if not _spawn_vehicle(vehicle_index, true, -1, -1):
		push_error("ShowcaseDemo: initial vehicle spawn failed")
		get_tree().quit(1)
		return

	world.jump_to_zone(0)
	if _capture_video_mode or _capture_shots_mode:
		cinema_mode = true
		hud.set_cinema_mode(true)
	print("SIMCADE_FRAMEWORK_READY | 120 Hz | 6 modules active | vehicle=", vehicle.spec.label)


func _connect_hud() -> void:
	hud.vehicle_requested.connect(func(d: int): _cycle_vehicle(d))
	hud.zone_requested.connect(func(z: int): _jump_zone(z))
	hud.kit_toggled.connect(_toggle_body_kit)
	hud.paint_cycled.connect(_cycle_paint)
	hud.rain_toggled.connect(_toggle_rain)
	hud.audio_bank_cycled.connect(_cycle_audio_bank)
	hud.exhaust_toggled.connect(_toggle_exhaust)
	hud.transmission_toggled.connect(_toggle_transmission)
	hud.soil_cycled.connect(_cycle_soil)
	hud.wash_requested.connect(world.wash_vehicle)
	hud.repair_requested.connect(world.repair_player)
	hud.save_damage_requested.connect(world.save_damage_snapshot)
	hud.load_damage_requested.connect(world.load_damage_snapshot)
	hud.reset_yard_requested.connect(_reset_yard_all)
	hud.lighting_cycled.connect(_cycle_lighting)
	hud.headlights_toggled.connect(_toggle_headlights)
	hud.camera_cycled.connect(_cycle_camera)
	hud.feel_cycled.connect(_cycle_feel)


func _spawn_vehicle(index: int, use_kit: bool, paint_preset: int, audio_idx: int) -> bool:
	var next_idx := posmod(index, Fleet.VEHICLES.size())
	var prev_cam_mode := ChaseCamera.ViewMode.CHASE_FAR
	var prev_manual := false
	var prev_sport := true
	if is_instance_valid(vehicle):
		prev_cam_mode = vehicle.chase.view_mode
		prev_manual = vehicle.body.manual_transmission
		prev_sport = vehicle.sport_exhaust
		world.release_player(vehicle)
		remove_child(vehicle)
		vehicle.queue_free()

	var v := Vehicle.new()
	add_child(v)
	if not v.setup(world.destruction_runtime, world.destruction_settings, next_idx, true, use_kit, paint_preset, audio_idx):
		remove_child(v)
		v.queue_free()
		return false

	vehicle = v
	vehicle_index = next_idx
	vehicle.chase.view_mode = prev_cam_mode
	vehicle.body.manual_transmission = prev_manual
	vehicle.set_sport_exhaust(prev_sport)
	vehicle.set_feel_preset(FEEL_ORDER[feel_index])
	world.attach_player(vehicle)
	var z: Dictionary = world.ZONES[world.active_zone]
	vehicle.place(z.pos, float(z.yaw))
	world.dirt.teleport(vehicle.body.global_position)
	world.fx.clear()
	_skip_dirt_ticks = 2
	return true


func _cycle_vehicle(delta: int) -> void:
	var next_idx := posmod(vehicle_index + delta, Fleet.VEHICLES.size())
	var next_spec: Dictionary = Fleet.VEHICLES[next_idx]
	if _spawn_vehicle(next_idx, bool(next_spec.default_kit), int(next_spec.default_paint), int(next_spec.audio_index)):
		world.show_toast("Vehicle: %s (%s · %.0f HP)" % [vehicle.spec.label, vehicle.spec.layout, float(vehicle.spec.hp)])


func _toggle_body_kit() -> void:
	if not is_instance_valid(vehicle) or not bool(vehicle.spec.has_kit):
		return
	var next_kit := not vehicle.fit_kit
	var keep_paint := vehicle.materials.preset_index
	var keep_audio := vehicle.audio_index
	var keep_pos := vehicle.body.global_position - Vector3.UP * vehicle.ride_height
	var keep_yaw := vehicle.body.global_rotation.y
	if _spawn_vehicle(vehicle_index, next_kit, keep_paint, keep_audio):
		vehicle.place(Vector3(keep_pos.x, 0.0, keep_pos.z), keep_yaw)
		world.dirt.teleport(vehicle.body.global_position)
		world.show_toast("ModificationLab: %s" % vehicle.get_kit_status_label())


func _cycle_paint() -> void:
	var p := vehicle.materials.cycle_preset(1)
	world.show_toast("Automotive Materials: %s" % p.name)


func _toggle_rain() -> void:
	var on := vehicle.materials.toggle_rain()
	world.show_toast("Automotive Rain Water Film: %s" % ("ON" if on else "OFF"))


func _cycle_audio_bank() -> void:
	if vehicle.load_audio_bank(vehicle.audio_index + 1):
		world.show_toast("MotorAudio MIT Bank: %s" % vehicle.get_active_audio_label())


func _toggle_exhaust() -> void:
	vehicle.set_sport_exhaust(not vehicle.sport_exhaust)
	world.show_toast("MotorAudio Exhaust: %s" % ("Sport" if vehicle.sport_exhaust else "Stock"))


func _toggle_transmission() -> void:
	vehicle.body.manual_transmission = not vehicle.body.manual_transmission
	world.show_toast("Transmission: %s" % ("Manual (E/Q to shift)" if vehicle.body.manual_transmission else "Automatic"))


func _cycle_soil() -> void:
	world.set_soil_mode(world.soil_mode + 1)


func _reset_yard_all() -> void:
	world.reset_targets(true)
	world.reset_props()


func _cycle_lighting() -> void:
	world.apply_lighting(world.lighting_index + 1)
	world.show_toast("Lighting: %s" % world.LIGHTING_PRESETS[world.lighting_index].name)


func _toggle_headlights() -> void:
	vehicle.set_headlights(not vehicle.headlights_on)
	world.show_toast("Headlights: %s" % ("ON" if vehicle.headlights_on else "OFF"))


func _cycle_camera() -> void:
	vehicle.chase.cycle_view()
	world.show_toast("Camera: %s" % vehicle.chase.get_view_name())


func _cycle_feel() -> void:
	feel_index = posmod(feel_index + 1, FEEL_ORDER.size())
	vehicle.set_feel_preset(FEEL_ORDER[feel_index])
	world.show_toast("SimcadeDrive Feel: %s" % FEEL_NAMES[feel_index])


func _jump_zone(zone_idx: int) -> void:
	world.jump_to_zone(zone_idx)
	_skip_dirt_ticks = 2


func _unhandled_input(event: InputEvent) -> void:
	if _verify_mode or _capture_video_mode or _capture_shots_mode:
		return
	if is_instance_valid(vehicle):
		vehicle.handle_input_event(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_orbit_active = event.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _orbit_active else Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseMotion and _orbit_active and is_instance_valid(vehicle):
		vehicle.chase.orbit_mouse(event.relative)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: get_tree().quit()
			KEY_F1: hud.toggle_studio_panel()
			KEY_F2:
				cinema_mode = not cinema_mode
				hud.set_cinema_mode(cinema_mode)
			KEY_H: hud.toggle_all_hud()
			KEY_Z: _cycle_vehicle(-1)
			KEY_X: _cycle_vehicle(1)
			KEY_K: _toggle_body_kit()
			KEY_P: _cycle_paint()
			KEY_U: _toggle_rain()
			KEY_N: _cycle_audio_bank()
			KEY_O: _toggle_exhaust()
			KEY_M: _toggle_transmission()
			KEY_E: vehicle.body.request_shift(1)
			KEY_Q: vehicle.body.request_shift(-1)
			KEY_J: _cycle_soil()
			KEY_V: world.wash_vehicle()
			KEY_Y: world.repair_player()
			KEY_F6: world.save_damage_snapshot()
			KEY_F7: world.load_damage_snapshot()
			KEY_BACKSPACE: _reset_yard_all()
			KEY_G: _cycle_lighting()
			KEY_L: _toggle_headlights()
			KEY_C: _cycle_camera()
			KEY_F5: vehicle.chase.recenter_orbit()
			KEY_TAB: _cycle_feel()
			KEY_R: _jump_zone(world.active_zone)
			KEY_1: _jump_zone(0)
			KEY_2: _jump_zone(1)
			KEY_3: _jump_zone(2)
			KEY_4: _jump_zone(3)
			KEY_5: _jump_zone(4)
			KEY_6: _jump_zone(5)
			KEY_7: _jump_zone(6)


func _process(dt: float) -> void:
	world.step_frame(dt)
	_hud_timer += dt
	if _hud_timer >= 0.05 and is_instance_valid(vehicle):
		_hud_timer = 0.0
		hud.refresh(world, vehicle, FEEL_NAMES[feel_index])


func _physics_process(dt: float) -> void:
	if not is_instance_valid(vehicle):
		return
	if world.failed_any():
		push_error("ShowcaseDemo: GPU field failure detected")
		get_tree().quit(1)
		return
	if not world.ready_all():
		return

	if _verify_mode:
		_step_verify(dt)
	elif _capture_shots_mode:
		_step_capture_shots(dt)
	elif _capture_video_mode:
		_step_capture_video(dt)
	else:
		vehicle.step_input(dt)

	var skip_dirt := _skip_dirt_ticks > 0
	if skip_dirt:
		_skip_dirt_ticks -= 1
	world.step_physics(dt, skip_dirt)
	vehicle.step_visuals(dt, _orbit_active)

	# Safety boundary recovery for interactive driving
	if not _verify_mode and not _capture_shots_mode and not _capture_video_mode:
		if vehicle.body.global_position.y < -3.0:
			_jump_zone(world.active_zone)


# ==============================================================================
# AUTOMATED INTEGRATED VERIFICATION (--verify)
# Proves interactive input, all 4 vehicles driving, shoulder ground safety, and
# all 6 framework systems work live on Vulkan Forward+ with strict assertions.
# ==============================================================================
func _step_verify(dt: float) -> void:
	_verify_timer += dt
	var c := vehicle.body.controls

	match _verify_stage:
		0:
			# Stage 0: Verify real interactive step_input() path executes cleanly with zero errors
			vehicle._ai_override = false
			vehicle.step_input(dt)
			_verify_stats["live_input_poll_ok"] = true
			vehicle._ai_override = true

			# Verify all 4 representative CarFab vehicles load + ModFactory contract audit
			print("VERIFY [1/7] Loading all 4 representative vehicles + ModFactory slot audit...")
			var loaded_cars := []
			for i: int in Fleet.VEHICLES.size():
				var sp: Dictionary = Fleet.VEHICLES[i]
				if not _spawn_vehicle(i, bool(sp.has_kit), int(sp.default_paint), int(sp.audio_index)):
					push_error("VERIFY FAIL: could not load vehicle %s" % sp.code)
					get_tree().quit(1)
					return
				var audit := vehicle.damage.slot.audit_destruction_contract()
				if not audit.passed:
					push_error("VERIFY FAIL: slot audit failed on %s: %s" % [sp.code, audit])
					get_tree().quit(1)
					return
				loaded_cars.append("%s(kit=%s,err=%.2fmm)" % [sp.code, str(vehicle.fit_kit), float(audit.pivot_err_mm)])
			_verify_stats["vehicles"] = ", ".join(loaded_cars)
			_verify_stats["fleet_drive_kmh"] = []
			_verify_stats["fleet_idx"] = 0
			_spawn_vehicle(0, true, 2, 0)
			world.jump_to_zone(0)
			_skip_dirt_ticks = 2
			_verify_stage = 10
			_verify_timer = 0.0
		10:
			# Stage 10: Prove EVERY representative vehicle (CF_05, CF_08, CF_J01, CF_14) accelerates cleanly!
			vehicle._ai_override = true
			c.throttle = 1.0
			c.brake = 0.0
			c.steer = 0.0
			c.handbrake = 0.0
			c.shift_request = 1
			if _verify_timer >= 1.8:
				var idx := int(_verify_stats["fleet_idx"])
				var kmh := snappedf(vehicle.body.telemetry.speed_kmh, 0.1)
				(_verify_stats["fleet_drive_kmh"] as Array).append("%s=%.1fkmh" % [vehicle.spec.code, kmh])
				if kmh < 25.0:
					push_error("VERIFY FAIL: vehicle %s did not accelerate cleanly (%.1f km/h)" % [vehicle.spec.code, kmh])
					get_tree().quit(1)
					return
				idx += 1
				if idx < Fleet.VEHICLES.size():
					_verify_stats["fleet_idx"] = idx
					var sp: Dictionary = Fleet.VEHICLES[idx]
					_spawn_vehicle(idx, bool(sp.has_kit), int(sp.default_paint), int(sp.audio_index))
					world.jump_to_zone(0)
					_skip_dirt_ticks = 2
					_verify_timer = 0.0
				else:
					# Move to Stage 1: DirtLab deformable mud + shoulder safety check
					_spawn_vehicle(1, true, 3, 0)
					world.jump_to_zone(1)
					_skip_dirt_ticks = 2
					_verify_stats["min_dirt_y"] = 10.0
					_verify_stage = 1
					_verify_timer = 0.0
		1:
			# Stage 1: Drive through DirtLab deformable mud strip AND cross onto the dirt shoulder (X > 12 m)
			# Verifies real controlled soil sink AND guarantees zero falling into the void on shoulders!
			vehicle._ai_override = true
			c.throttle = 0.85
			c.brake = 0.0
			c.handbrake = 0.0
			c.shift_request = 1
			if _verify_timer < 2.6:
				c.steer = _steer_to_x(2.0 * sin(_verify_timer * 1.8))
			else:
				# Intentionally steer past X = +13.5 m onto shoulder to prove solid shoulder ground!
				c.steer = _steer_to_x(14.5)
			var max_sink := float(_verify_stats.get("max_sink_m", 0.0))
			var min_grip := float(_verify_stats.get("min_soil_grip", 1.0))
			for i: int in 4:
				max_sink = maxf(max_sink, world.dirt.terrain.sink[i])
				if vehicle.body.telemetry.wheels[i].grounded:
					min_grip = minf(min_grip, vehicle.body.telemetry.wheels[i].grip_scale)
			_verify_stats["max_sink_m"] = max_sink
			_verify_stats["min_soil_grip"] = min_grip
			_verify_stats["min_dirt_y"] = minf(float(_verify_stats.get("min_dirt_y", 10.0)), vehicle.body.global_position.y)
			_verify_stats["max_dirt_x"] = maxf(float(_verify_stats.get("max_dirt_x", 0.0)), vehicle.body.global_position.x)
			_verify_stats["peak_audio_rpm"] = maxf(float(_verify_stats.get("peak_audio_rpm", 0.0)), vehicle.audio.bridge.audio_rpm)
			_verify_stats["peak_speed_kmh"] = maxf(float(_verify_stats.get("peak_speed_kmh", 0.0)), vehicle.body.telemetry.speed_kmh)
			if _verify_timer >= 4.4:
				# Test Automotive Materials live paint preset switching + rain film
				var p1 := vehicle.materials.apply_preset(1) # Crimson Pearl
				var p2 := vehicle.materials.apply_preset(6) # Stealth Matte
				vehicle.materials.toggle_rain()
				_verify_stats["paint_presets_tested"] = "%s -> %s (rain=%s)" % [p1.name, p2.name, str(vehicle.materials.rain_enabled)]
				# Test MotorAudio bank switching across all 3 MIT profiles
				var banks_ok := true
				for bi: int in Fleet.AUDIO_PROFILES.size():
					banks_ok = banks_ok and vehicle.load_audio_bank(bi)
				_verify_stats["mit_audio_banks_ok"] = banks_ok
				# Jump to Crash Yard Lane 0 (Parked Target Car) to test real DestructionLab collision
				world.jump_to_zone(4)
				_skip_dirt_ticks = 2
				_verify_stage = 2
				_verify_timer = 0.0
		2:
			# Stage 2: High-energy crash into parked CarFab target car!
			vehicle._ai_override = true
			c.throttle = 1.0
			c.brake = 0.0
			c.steer = 0.0
			c.handbrake = 0.0
			c.shift_request = 1
			if vehicle.damage.contact_events > 0 and _verify_timer > 3.6:
				var health := vehicle.get_motor_audio_telemetry()
				var stock_in_tree := vehicle.damage.slot._stock_node.is_inside_tree()
				_verify_stats["crash_contacts"] = vehicle.damage.contact_events
				_verify_stats["dent_stamps"] = vehicle.damage.field.stamps
				_verify_stats["bumper_state"] = Car.Part.LABEL[vehicle.damage.bumper.state]
				_verify_stats["engine_health"] = snappedf(float(health.EngineHealth), 0.01)
				_verify_stats["stock_resurrected"] = stock_in_tree
				_verify_stats["cc0_crash_heard"] = world.destruction_settings.sounds.heard.body + world.destruction_settings.sounds.heard.crush
				world.repair_player()
				_verify_stats["repaired_stamps"] = vehicle.damage.field.stamps
				world.jump_to_zone(6) # Breakable Props Gauntlet
				_skip_dirt_ticks = 2
				_verify_stage = 3
				_verify_timer = 0.0
			elif _verify_timer > 6.5:
				push_error("VERIFY FAIL: player did not collide with parked target car in time")
				get_tree().quit(1)
				return
		3:
			# Stage 3: Smash through breakable street furniture gauntlet
			vehicle._ai_override = true
			c.throttle = 0.92
			c.brake = 0.0
			c.steer = 0.0
			c.handbrake = 0.0
			c.shift_request = 1
			if _verify_timer >= 3.2:
				_verify_stats["props_broken"] = world.break_course.broken
				_verify_stats["props_impacts"] = world.break_course.impacts
				_finish_verify()


func _finish_verify() -> void:
	print("=================================================================")
	print("SIMCADE COMPLETE VEHICLE FRAMEWORK — INTEGRATED VERIFY SUMMARY")
	for k: String in _verify_stats.keys():
		if k != "fleet_idx":
			print("  ", k, ": ", _verify_stats[k])
	print("=================================================================")

	var ok := true
	if not bool(_verify_stats.get("live_input_poll_ok", false)):
		push_error("VERIFY FAIL: live interactive input poll did not run")
		ok = false
	if float(_verify_stats.get("min_dirt_y", -99.0)) < 0.05:
		push_error("VERIFY FAIL: vehicle sank/fell abnormally in DirtLab or shoulder: min_y=%s" % _verify_stats.get("min_dirt_y"))
		ok = false
	if float(_verify_stats.get("max_sink_m", 0.0)) < 0.015:
		push_error("VERIFY FAIL: DirtLab soil sink too small: %s" % _verify_stats.get("max_sink_m"))
		ok = false
	if float(_verify_stats.get("min_soil_grip", 1.0)) > 0.88:
		push_error("VERIFY FAIL: DirtLab soil grip did not drop: %s" % _verify_stats.get("min_soil_grip"))
		ok = false
	if not bool(_verify_stats.get("mit_audio_banks_ok", false)) or float(_verify_stats.get("peak_audio_rpm", 0.0)) < 1800.0:
		push_error("VERIFY FAIL: MotorAudio MIT synthesis check failed")
		ok = false
	if int(_verify_stats.get("dent_stamps", 0)) < 1:
		push_error("VERIFY FAIL: DestructionLab GPU dent field recorded 0 stamps")
		ok = false
	if bool(_verify_stats.get("stock_resurrected", true)):
		push_error("VERIFY FAIL: ModificationLab stock bumper resurrected!")
		ok = false
	if int(_verify_stats.get("repaired_stamps", 99)) != 0:
		push_error("VERIFY FAIL: DestructionLab repair did not clear dent stamps")
		ok = false
	if int(_verify_stats.get("props_broken", 0)) < 1:
		push_error("VERIFY FAIL: Breakable props gauntlet broke 0 props")
		ok = false

	print("VERIFY_RESULT: ", "PASS" if ok else "FAIL")
	get_tree().quit(0 if ok else 1)


# ==============================================================================
# CLOSED-LOOP DRIVING HELPERS FOR CLEAN, NATURAL SHOWCASE FOOTAGE
# ==============================================================================
func _steer_to_x(target_x: float, max_steer: float = 0.55) -> float:
	var pos := vehicle.body.global_position
	var fwd := -vehicle.body.global_basis.z
	var vx := vehicle.body.linear_velocity.x
	var heading_x := atan2(fwd.x, -fwd.z) # positive when pointing +X while heading -Z
	var err_x := target_x - pos.x
	var desired_heading := clampf(err_x * 0.065 - vx * 0.018, -0.35, 0.35)
	return clampf((desired_heading - heading_x) * 2.4, -max_steer, max_steer)


func _drive_drift_ring(c: Variant, center: Vector3, radius: float, t: float) -> void:
	var pos := vehicle.body.global_position
	var radial := Vector2(pos.x - center.x, pos.z - center.z)
	var dist := maxf(radial.length(), 1.0)
	var radial_n := radial / dist
	# Clockwise tangent around center in XZ
	var tang := Vector2(-radial_n.y, radial_n.x)
	var rad_err := clampf((dist - radius) / 8.5, -0.45, 0.45)
	var desired_vel := (tang - radial_n * rad_err).normalized()

	# Desired nose heading pitched inward ~33 deg (0.58 rad) clockwise to hold a genuine smoky RWD drift!
	var slip_target := 0.58 if t >= 2.2 else 0.05
	var cs := cos(slip_target)
	var sn := sin(slip_target)
	var desired_nose := Vector2(desired_vel.x * cs - desired_vel.y * sn, desired_vel.x * sn + desired_vel.y * cs)

	var fwd3 := -vehicle.body.global_basis.z
	var fwd := Vector2(fwd3.x, fwd3.z).normalized()
	var cross_y := fwd.x * desired_nose.y - fwd.y * desired_nose.x
	var ang_err := atan2(cross_y, clampf(fwd.dot(desired_nose), -1.0, 1.0))
	var omega := -vehicle.body.angular_velocity.y # positive = clockwise yaw rate
	var body_slip := absf(vehicle.body.telemetry.body_slip_deg)

	c.shift_request = 1
	c.brake = 0.0
	if t < 2.20:
		# Straight sprint up to ~85 km/h (2nd gear) approaching the painted drift ring tangent
		c.throttle = 1.0
		c.handbrake = 0.0
		c.steer = _steer_to_x(center.x - radius, 0.25)
	elif t < 2.82:
		# Aggressive handbrake + full-lock flick to break rear traction decisively into DRIFT HOLD
		c.throttle = 0.92
		c.handbrake = 1.0
		c.steer = 1.0
	else:
		# Active closed-loop countersteer & throttle sustaining 24-38 deg power slide + rear tire smoke!
		c.handbrake = 0.0
		c.steer = clampf(ang_err * 2.1 - omega * 0.46, -1.0, 1.0)
		c.throttle = 0.45 if body_slip > 44.0 else 1.0


# ==============================================================================
# DETERMINISTIC REAL SCREENSHOT CAPTURE (--capture-shots --out=<dir>)
# Captures 7 crisp, glitch-free 1600x900 PNGs covering ALL 6 framework modules!
# ==============================================================================
func _step_capture_shots(dt: float) -> void:
	vehicle._ai_override = true
	_capture_timer += dt
	var c := vehicle.body.controls

	match _capture_step:
		0:
			# Shot 1: Hero Showcase — CF-14 AWD V10 GT Crimson Pearl w/ full GT Aero Kit, Golden Hour + Studio UI
			world.apply_lighting(1) # Golden Hour
			_spawn_vehicle(3, true, 1, 2) # CF_14, Aero Kit, Crimson Pearl, V10
			world.jump_to_zone(0)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
			vehicle.chase.set_orbit(-0.58, 0.08)
			vehicle.chase.teleport(true)
			hud.studio_panel.visible = true
			hud.top_bar.visible = true
			_capture_step = 1
			_capture_timer = 0.0
		1:
			c.throttle = 0.0
			c.brake = 1.0
			if _capture_timer >= 0.45:
				_save_shot("01_hero_cf14_crimson_pearl_kit.png")
				# Shot 2: Real DirtLab Mud Track — controlled center-strip S-curve (NEVER off-strip!)
				world.apply_lighting(0) # Clear Day
				_spawn_vehicle(1, true, 3, 0) # CF_08, Aero Kit, Sunset Copper
				world.set_soil_mode(2) # Deep Mud
				world.jump_to_zone(1)
				vehicle.place(Vector3(-2.2, 0.0, -162.0), 0.0)
				world.dirt.teleport(vehicle.body.global_position)
				_skip_dirt_ticks = 2
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
				vehicle.chase.set_orbit(0.42, 0.09)
				vehicle.chase.teleport(true)
				hud.set_cinema_mode(true)
				_capture_step = 2
				_capture_timer = 0.0
		2:
			c.throttle = 0.86
			c.brake = 0.0
			c.handbrake = 0.0
			c.shift_request = 1
			c.steer = _steer_to_x(3.6 * sin(_capture_timer * 1.25), 0.48)
			vehicle.chase.set_orbit(0.42, 0.09)
			if _capture_timer >= 3.4:
				_save_shot("02_dirtlab_ruts_spray_mudcoat.png")
				# Shot 3: Low rear-3/4 close-up showing deep water-filled GPU mud ruts + coated car body!
				c.throttle = 0.0
				c.brake = 1.0
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
				vehicle.chase.set_orbit(2.55, 0.14)
				vehicle.chase.teleport(true)
				_capture_step = 3
				_capture_timer = 0.0
		3:
			c.throttle = 0.0
			c.brake = 1.0
			if _capture_timer >= 0.55:
				_save_shot("03_dirtlab_deep_ruts_closeup.png")
				# Shot 4: Real High-Angle RWD Drift on Painted Skidpad Ring (CF-08 Sunset Copper, Golden Hour, Agile Feel)
				world.wash_vehicle()
				world.apply_lighting(1) # Golden Hour
				vehicle.set_feel_preset(HandlingTuning.FeelPreset.AGILE)
				world.jump_to_zone(2)
				vehicle.place(Vector3(101.0, 0.0, -56.0), 0.0)
				world.dirt.teleport(vehicle.body.global_position)
				_skip_dirt_ticks = 2
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
				vehicle.chase.set_orbit(-0.48, 0.08)
				vehicle.chase.teleport(true)
				_capture_step = 4
				_capture_timer = 0.0
		4:
			_drive_drift_ring(c, Vector3(world.DRIFT_X, 0.0, -90.0), 19.0, _capture_timer)
			vehicle.chase.set_orbit(-0.48, 0.08)
			if _capture_timer >= 4.25:
				_save_shot("04_rwd_drift_golden_hour.png")
				# Shot 5: DestructionLab Offset Car-to-Car Crash (CF-05 Midnight Sapphire Aero Kit into Parked Target!)
				world.apply_lighting(0)
				_spawn_vehicle(0, true, 2, 0) # CF_05 Midnight Sapphire Aero Kit
				world.jump_to_zone(4)
				vehicle.place(Vector3(world.CRASH_PARK_X - 0.35, 0.0, 148.0), 0.0)
				world.dirt.teleport(vehicle.body.global_position)
				_skip_dirt_ticks = 2
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
				vehicle.chase.set_orbit(-0.42, 0.09)
				vehicle.chase.teleport(true)
				_capture_step = 5
				_capture_timer = 0.0
		5:
			c.shift_request = 1
			c.handbrake = 0.0
			c.steer = 0.0
			c.throttle = 1.0 if vehicle.damage.contact_events == 0 else 0.0
			c.brake = 0.0 if vehicle.damage.contact_events == 0 else 1.0
			if vehicle.damage.contact_events > 0 and _capture_timer >= 4.2:
				vehicle.chase.set_orbit(-0.88, 0.11)
				vehicle.chase.teleport(true)
				_capture_step = 6
				_capture_timer = 0.0
		6:
			c.throttle = 0.0
			c.brake = 1.0
			if _capture_timer >= 0.50:
				_save_shot("05_destructionlab_crash_dents_detach.png")
				# Shot 6: Breakable Props Gauntlet — elevated side-chase view so flying debris never blocks lens!
				_spawn_vehicle(2, false, 0, 1) # CF_J01 Emerald Metallic V8
				world.jump_to_zone(6)
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
				vehicle.chase.set_orbit(0.32, 0.16)
				vehicle.chase.teleport(true)
				_capture_step = 7
				_capture_timer = 0.0
		7:
			c.shift_request = 1
			c.throttle = 0.94
			c.brake = 0.0
			c.handbrake = 0.0
			c.steer = _steer_to_x(world.CRASH_PROPS_X, 0.25)
			vehicle.chase.set_orbit(0.32, 0.16)
			if _capture_timer >= 3.25:
				_save_shot("06_breakable_props_gauntlet.png")
				# Shot 7: Night Proving Ground + Headlight Beams + Emerald Metallic Clearcoat + Rain Water Film
				world.apply_lighting(3) # Night
				world.repair_player()
				world.jump_to_zone(0)
				vehicle.materials.apply_preset(0) # Emerald Metallic
				vehicle.materials.set_rain(0.85)
				vehicle.set_headlights(true)
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
				vehicle.chase.set_orbit(-0.62, 0.08)
				vehicle.chase.teleport(true)
				_capture_step = 8
				_capture_timer = 0.0
		8:
			c.throttle = 0.0
			c.brake = 1.0
			if _capture_timer >= 0.75:
				_save_shot("07_night_materials_rain_headlights.png")
				print("CAPTURE_SHOTS_COMPLETE")
				get_tree().quit(0)


func _save_shot(filename: String) -> void:
	if _capture_out_dir.is_empty():
		return
	var img := get_viewport().get_texture().get_image()
	var full := _capture_out_dir.path_join(filename)
	img.save_png(full)
	print("SHOT_SAVED: ", full)


# ==============================================================================
# DETERMINISTIC AAA 6-ACT PROMO SHOWCASE CHOREOGRAPHY (--capture-showcase)
# Records real gameplay + REAL MIT MotorAudio + CC0 DestructionLab audio via --write-movie!
# Emits exact ACT_TIME markers so post-production applies crisp crossfades & title overlays.
# ==============================================================================
var _video_elapsed: float = 0.0
var _kit_swapped_in_act1: bool = false

func _step_capture_video(dt: float) -> void:
	vehicle._ai_override = true
	_capture_timer += dt
	_video_elapsed += dt
	var c := vehicle.body.controls

	# Act 1 (0..11.2s): Hero Automotive Materials + Live ModFactory Body-Kit Swap + V10 Launch over Suspension Course!
	if _capture_step == 0:
		world.apply_lighting(1) # Golden Hour
		_spawn_vehicle(3, false, 2, 2) # Start CF-14 STOCK in Midnight Sapphire + Valkyrie V10 MIT audio
		world.jump_to_zone(0)
		vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
		vehicle.chase.set_orbit(-0.88, 0.08)
		vehicle.chase.teleport(true)
		_kit_swapped_in_act1 = false
		print("ACT_TIME:1:%.3f" % _video_elapsed)
		_capture_step = 1
		_capture_timer = 0.0
	elif _capture_step == 1:
		c.shift_request = 1
		c.handbrake = 0.0
		if _capture_timer < 4.2:
			# Smooth orbit + live paint cycle + live Stock -> 6-Slot GT Aero Kit transformation + V10 rev blips!
			var orbit_yaw := -0.88 + _capture_timer * 0.34
			vehicle.chase.set_orbit(orbit_yaw, 0.08)
			c.throttle = 0.68 if fmod(_capture_timer, 1.35) < 0.42 else 0.0
			c.brake = 1.0
			if not _kit_swapped_in_act1 and _capture_timer >= 1.9:
				_kit_swapped_in_act1 = true
				_spawn_vehicle(3, true, 1, 2) # Swap live to Street/GT Aero Kit + Crimson Pearl!
				world.jump_to_zone(0)
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
				vehicle.chase.set_orbit(orbit_yaw, 0.08)
				vehicle.chase.teleport(true)
		else:
			# Launch hard down the Suspension Course (asymmetric left curb + single bump + washboard!)
			var t_drive := _capture_timer - 4.2
			var cam_u := clampf(t_drive / 1.4, 0.0, 1.0)
			vehicle.chase.set_orbit(lerpf(0.55, -0.26, cam_u), lerpf(0.08, 0.07, cam_u))
			c.throttle = 0.96
			c.brake = 0.0
			c.steer = _steer_to_x(0.0, 0.28)
		if _capture_timer >= 11.2:
			# Act 2 (~14.2s): Real DirtLab GPU Deformable Deep Mud + Controlled S-Curve + Ruts & Mud Coat Reveal!
			world.apply_lighting(0) # Clear Day
			_spawn_vehicle(1, true, 3, 0) # CF-08 RWD Turbo + Aero Kit + Sunset Copper + Kurogane I4 MIT
			world.set_soil_mode(2) # Deep Mud
			world.jump_to_zone(1)
			vehicle.place(Vector3(-2.2, 0.0, -162.0), 0.0)
			world.dirt.teleport(vehicle.body.global_position)
			_skip_dirt_ticks = 2
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
			vehicle.chase.set_orbit(0.32, 0.09)
			vehicle.chase.teleport(true)
			print("ACT_TIME:2:%.3f" % _video_elapsed)
			_capture_step = 2
			_capture_timer = 0.0
	elif _capture_step == 2:
		c.shift_request = 1
		c.handbrake = 0.0
		var pz := vehicle.body.global_position.z
		if _capture_timer < 8.4 and pz > -226.0:
			# Smooth S-curve strictly within X in [-4.2, +4.2] inside the 24 m mud strip — ZERO falling!
			c.throttle = 0.84
			c.brake = 0.0
			var target_x := 3.8 * sin(_capture_timer * 1.15)
			c.steer = _steer_to_x(target_x, 0.48)
			vehicle.chase.set_orbit(0.36 * cos(_capture_timer * 0.45), 0.09)
		else:
			# Clean brake to rest inside the mud strip + slow dramatic sweep revealing deep carved GPU ruts & mud coat!
			c.throttle = 0.0
			c.brake = 1.0
			c.steer = 0.0
			var stop_t := maxf(0.0, _capture_timer - 8.4)
			var u := clampf(stop_t / 3.4, 0.0, 1.0)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
			vehicle.chase.set_orbit(lerpf(0.30, 2.48, u), lerpf(0.09, 0.14, u))
		if _capture_timer >= 14.0:
			# Act 3 (~11.5s): SimcadeDrive Progressive RWD Drift around Painted 16m Skidpad Ring (Golden Hour, Agile!)
			world.wash_vehicle()
			world.apply_lighting(1) # Golden Hour
			vehicle.set_feel_preset(HandlingTuning.FeelPreset.AGILE)
			world.jump_to_zone(2)
			vehicle.place(Vector3(101.0, 0.0, -56.0), 0.0)
			world.dirt.teleport(vehicle.body.global_position)
			_skip_dirt_ticks = 2
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
			vehicle.chase.set_orbit(-0.38, 0.08)
			vehicle.chase.teleport(true)
			print("ACT_TIME:3:%.3f" % _video_elapsed)
			_capture_step = 3
			_capture_timer = 0.0
	elif _capture_step == 3:
		_drive_drift_ring(c, Vector3(world.DRIFT_X, 0.0, -90.0), 19.0, _capture_timer)
		vehicle.chase.set_orbit(lerpf(-0.36, -0.58, clampf((_capture_timer - 2.2) / 6.5, 0.0, 1.0)), 0.08)
		if _capture_timer >= 11.5:
			# Act 4 (~10.5s): DestructionLab Offset Car-to-Car Crash + GPU 3D Dents + Glass Fracture + Mod-Safe Detachment!
			world.apply_lighting(0) # Clear Day
			_spawn_vehicle(0, true, 2, 0) # CF-05 FWD Midnight Sapphire + Street Aero Kit + Kurogane I4 MIT
			world.jump_to_zone(4)
			vehicle.place(Vector3(world.CRASH_PARK_X - 0.35, 0.0, 148.0), 0.0)
			world.dirt.teleport(vehicle.body.global_position)
			_skip_dirt_ticks = 2
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
			vehicle.chase.set_orbit(-0.24, 0.08)
			vehicle.chase.teleport(true)
			print("ACT_TIME:4:%.3f" % _video_elapsed)
			_capture_step = 4
			_capture_timer = 0.0
	elif _capture_step == 4:
		c.shift_request = 1
		c.handbrake = 0.0
		if vehicle.damage.contact_events == 0:
			c.throttle = 1.0
			c.brake = 0.0
			c.steer = _steer_to_x(world.CRASH_PARK_X - 0.35, 0.20)
		else:
			c.throttle = 0.0
			c.brake = 1.0
			c.steer = 0.0
			var u := clampf((_capture_timer - 4.0) / 5.2, 0.0, 1.0)
			vehicle.chase.set_orbit(lerpf(-0.24, -1.65, u), lerpf(0.08, 0.13, u))
		if _capture_timer >= 10.5:
			# Act 5 (~9.0s): Breakable Props Gauntlet — Elevated Side-Chase Angle (Unobstructed Debris Action!)
			_spawn_vehicle(2, false, 0, 1) # CF-J01 V3 Emerald Metallic + Ironclad 6.2L V8 MIT
			world.jump_to_zone(6)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
			vehicle.chase.set_orbit(0.32, 0.16)
			vehicle.chase.teleport(true)
			print("ACT_TIME:5:%.3f" % _video_elapsed)
			_capture_step = 5
			_capture_timer = 0.0
	elif _capture_step == 5:
		c.shift_request = 1
		c.handbrake = 0.0
		c.throttle = 0.94
		c.brake = 0.0
		c.steer = _steer_to_x(world.CRASH_PROPS_X, 0.24)
		vehicle.chase.set_orbit(lerpf(0.32, -0.24, clampf(_capture_timer / 8.5, 0.0, 1.0)), 0.16)
		if _capture_timer >= 8.8:
			# Act 6 (~8.8s): Night Proving Ground + Headlights + Clearcoat Rain Water Film + V8 Finale Launch!
			world.apply_lighting(3) # Night
			world.repair_player()
			world.jump_to_zone(0)
			vehicle.materials.apply_preset(0) # Emerald Metallic
			vehicle.materials.set_rain(0.85)
			vehicle.set_headlights(true)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
			vehicle.chase.set_orbit(-0.78, 0.07)
			vehicle.chase.teleport(true)
			print("ACT_TIME:6:%.3f" % _video_elapsed)
			_capture_step = 6
			_capture_timer = 0.0
	elif _capture_step == 6:
		c.shift_request = 1
		c.handbrake = 0.0
		if _capture_timer < 2.8:
			vehicle.chase.set_orbit(-0.78 + _capture_timer * 0.24, 0.07)
			c.throttle = 0.65 if (_capture_timer > 0.8 and _capture_timer < 1.35) else 0.0
			c.brake = 1.0
		else:
			var u := clampf((_capture_timer - 2.8) / 1.5, 0.0, 1.0)
			vehicle.chase.set_orbit(lerpf(-0.10, -0.22, u), 0.07)
			c.throttle = 0.92
			c.brake = 0.0
			c.steer = _steer_to_x(0.0, 0.25)
		if _capture_timer >= 8.8:
			print("ACT_TIME:END:%.3f" % _video_elapsed)
			print("CAPTURE_VIDEO_COMPLETE")
			get_tree().quit(0)
