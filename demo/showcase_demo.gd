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
# Proves all 6 systems work live on Vulkan Forward+ with strict pass assertions.
# ==============================================================================
func _step_verify(dt: float) -> void:
	vehicle._ai_override = true
	_verify_timer += dt
	var c := vehicle.body.controls

	match _verify_stage:
		0:
			# Stage 0: Verify all 4 representative CarFab vehicles load + ModFactory contract audit
			print("VERIFY [1/6] Loading all 4 representative vehicles + ModFactory slot audit...")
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
			# Switch to CF_08 with full ModFactory Street Kit for driving, dirt, paint, audio, and crash verification
			_spawn_vehicle(1, true, 3, 0)
			world.jump_to_zone(1) # Deformable Dirt & Mud Track
			_skip_dirt_ticks = 2
			_verify_stage = 1
			_verify_timer = 0.0
		1:
			# Stage 1: Drive through real DirtLab deformable mud strip (measure sink, ruts, soil grip, mud coat, audio RPM)
			c.throttle = 0.85
			c.brake = 0.0
			c.steer = sin(_verify_timer * 1.4) * 0.12
			c.shift_request = 1
			var max_sink := float(_verify_stats.get("max_sink_m", 0.0))
			var min_grip := float(_verify_stats.get("min_soil_grip", 1.0))
			for i: int in 4:
				max_sink = maxf(max_sink, world.dirt.terrain.sink[i])
				if vehicle.body.telemetry.wheels[i].grounded:
					min_grip = minf(min_grip, vehicle.body.telemetry.wheels[i].grip_scale)
			_verify_stats["max_sink_m"] = max_sink
			_verify_stats["min_soil_grip"] = min_grip
			_verify_stats["peak_audio_rpm"] = maxf(float(_verify_stats.get("peak_audio_rpm", 0.0)), vehicle.audio.bridge.audio_rpm)
			_verify_stats["peak_speed_kmh"] = maxf(float(_verify_stats.get("peak_speed_kmh", 0.0)), vehicle.body.telemetry.speed_kmh)
			if _verify_timer >= 3.2:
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
			c.throttle = 1.0
			c.brake = 0.0
			c.steer = 0.0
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
				# Now test breakable props gauntlet briefly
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
			c.throttle = 0.92
			c.brake = 0.0
			c.steer = 0.0
			c.shift_request = 1
			if _verify_timer >= 3.2:
				_verify_stats["props_broken"] = world.break_course.broken
				_verify_stats["props_impacts"] = world.break_course.impacts
				_finish_verify()


func _finish_verify() -> void:
	print("=================================================================")
	print("SIMCADE COMPLETE VEHICLE FRAMEWORK — INTEGRATED VERIFY SUMMARY")
	for k: String in _verify_stats.keys():
		print("  ", k, ": ", _verify_stats[k])
	print("=================================================================")

	var ok := true
	if float(_verify_stats.get("max_sink_m", 0.0)) < 0.008:
		push_error("VERIFY FAIL: DirtLab soil sink too small: %s" % _verify_stats.get("max_sink_m"))
		ok = false
	if float(_verify_stats.get("min_soil_grip", 1.0)) > 0.90:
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
# DETERMINISTIC REAL SCREENSHOT CAPTURE (--capture-shots --out=<dir>)
# Captures crisp 1600x900 PNG screenshots covering ALL 6 framework modules!
# ==============================================================================
func _step_capture_shots(dt: float) -> void:
	vehicle._ai_override = true
	_capture_timer += dt
	var c := vehicle.body.controls

	match _capture_step:
		0:
			# Shot 1: Hero Showcase — CF-14 AWD V10 GT Crimson Pearl w/ full GT Aero Kit, Golden Hour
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
				# Shot 2: Automotive Materials + ModKit + Real DirtLab Mud Track
				world.apply_lighting(0) # Clear Day
				_spawn_vehicle(1, true, 3, 0) # CF_08, Aero Kit, Sunset Copper
				world.jump_to_zone(1) # Deformable Dirt & Mud Track
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
				vehicle.chase.set_orbit(0.36, 0.06)
				hud.set_cinema_mode(true)
				_capture_step = 2
				_capture_timer = 0.0
		2:
			# Drive hard through deep deformable mud so ruts, wheel spray, and dynamic mud coat are super visible!
			c.throttle = 0.92
			c.brake = 0.0
			c.steer = sin(_capture_timer * 2.2) * 0.28
			c.shift_request = 1
			vehicle.chase.set_orbit(0.36, 0.06)
			if _capture_timer >= 3.2:
				_save_shot("02_dirtlab_ruts_spray_mudcoat.png")
				# Shot 3: Close-up rear-3/4 of real GPU mud ruts + coated car body!
				c.throttle = 0.0
				c.brake = 1.0
				vehicle.chase.set_orbit(2.45, 0.14)
				vehicle.chase.teleport(true)
				_capture_step = 3
				_capture_timer = 0.0
		3:
			c.throttle = 0.0
			c.brake = 1.0
			if _capture_timer >= 0.55:
				_save_shot("03_dirtlab_deep_ruts_closeup.png")
				# Shot 4: RWD Drift Action on Drift Pad with CF-08
				world.wash_vehicle()
				world.apply_lighting(1) # Golden Hour
				world.jump_to_zone(2) # Drift Pad
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
				vehicle.chase.teleport(false)
				_capture_step = 4
				_capture_timer = 0.0
		4:
			c.shift_request = 1
			if _capture_timer < 2.8:
				c.throttle = 1.0
				c.steer = 0.0
				c.handbrake = 0.0
			elif _capture_timer < 3.45:
				c.throttle = 0.85
				c.steer = 1.0
				c.handbrake = 1.0
			else:
				c.throttle = 1.0
				c.steer = -0.25
				c.handbrake = 0.0
			if _capture_timer >= 4.25:
				_save_shot("04_rwd_drift_golden_hour.png")
				# Shot 5: Real DestructionLab Car-to-Car Collision (CF-05 FWD Street Kit into parked CF-08!)
				world.apply_lighting(0)
				_spawn_vehicle(0, true, 2, 0) # CF_05 Midnight Sapphire Aero Kit
				world.jump_to_zone(4) # Parked Target Crash Yard
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
				vehicle.chase.set_orbit(-0.45, 0.08)
				_capture_step = 5
				_capture_timer = 0.0
		5:
			c.shift_request = 1
			c.throttle = 1.0 if vehicle.damage.contact_events == 0 else 0.0
			c.brake = 0.0 if vehicle.damage.contact_events == 0 else 1.0
			if vehicle.damage.contact_events > 0 and _capture_timer >= 4.2:
				vehicle.chase.set_orbit(-0.82, 0.10)
				vehicle.chase.teleport(true)
				_capture_step = 6
				_capture_timer = 0.0
		6:
			c.throttle = 0.0
			c.brake = 1.0
			if _capture_timer >= 0.45:
				_save_shot("05_destructionlab_crash_dents_detach.png")
				# Shot 6: Breakable Props Gauntlet smash + flying wooden debris!
				_spawn_vehicle(2, false, 0, 1) # CF_J01 Emerald Metallic V8
				world.jump_to_zone(6) # Breakable Props Gauntlet
				vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
				vehicle.chase.set_orbit(0.25, 0.08)
				_capture_step = 7
				_capture_timer = 0.0
		7:
			c.shift_request = 1
			c.throttle = 0.95
			c.brake = 0.0
			vehicle.chase.set_orbit(0.25, 0.08)
			if _capture_timer >= 3.25:
				_save_shot("06_breakable_props_gauntlet.png")
				# Shot 7: Night Headlights + Automotive Materials Emerald Metallic + Rain Film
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
# DETERMINISTIC 60-SECOND PROMO SHOWCASE CHOREOGRAPHY (--capture-showcase)
# Records real gameplay + REAL MIT MotorAudio + CC0 DestructionLab audio via --write-movie!
# ==============================================================================
func _step_capture_video(dt: float) -> void:
	vehicle._ai_override = true
	_capture_timer += dt
	var c := vehicle.body.controls

	# Act 1 (0..10s): Hero Paint & ModKit Showcase + Launch on Handling Track (CF-14 AWD V10 GT!)
	if _capture_step == 0:
		world.apply_lighting(1) # Golden Hour
		_spawn_vehicle(3, true, 1, 2) # CF-14 AWD, Street/GT Kit, Crimson Pearl, V10 MIT audio
		world.jump_to_zone(0)
		vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
		_capture_step = 1
		_capture_timer = 0.0
	elif _capture_step == 1:
		c.shift_request = 1
		if _capture_timer < 4.0:
			# Slow cinematic orbit while cycling Automotive Materials finishes & revving V10!
			vehicle.chase.set_orbit(-0.9 + _capture_timer * 0.45, 0.07)
			c.throttle = 0.65 if fmod(_capture_timer, 1.4) < 0.45 else 0.0
			c.brake = 1.0
			if absf(_capture_timer - 1.5) < dt:
				vehicle.materials.apply_preset(2) # Midnight Sapphire
			elif absf(_capture_timer - 2.9) < dt:
				vehicle.materials.apply_preset(1) # Crimson Pearl
		else:
			vehicle.chase.recenter_orbit()
			c.throttle = 0.95
			c.brake = 0.0
		if _capture_timer >= 10.5:
			# Act 2 (10.5..24.5s): Real DirtLab Deformable Mud Track + Ruts + Spray + Dynamic Body Mud Coat!
			world.apply_lighting(0) # Clear Day
			_spawn_vehicle(1, true, 3, 0) # CF-08 RWD Turbo, Aero Kit, Sunset Copper, Kurogane I4 MIT audio
			world.set_soil_mode(2) # Deep Mud
			world.jump_to_zone(1)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
			vehicle.chase.set_orbit(0.25, 0.05)
			_capture_step = 2
			_capture_timer = 0.0
	elif _capture_step == 2:
		c.shift_request = 1
		if _capture_timer < 9.5:
			c.throttle = 0.88
			c.brake = 0.0
			c.steer = sin(_capture_timer * 1.9) * 0.30
			vehicle.chase.set_orbit(0.32 * sin(_capture_timer * 0.6), 0.06)
		else:
			# Stop & sweep camera behind car to showcase carved mud ruts + coated mud panels!
			c.throttle = 0.0
			c.brake = 1.0
			var u := clampf((_capture_timer - 9.5) / 2.2, 0.0, 1.0)
			vehicle.chase.set_orbit(lerpf(0.25, 2.35, u), lerpf(0.06, 0.14, u))
		if _capture_timer >= 13.5:
			# Act 3 (24..36s): RWD Drift Pad Action (CF-08 Sunset Copper + Golden Hour)
			world.wash_vehicle()
			world.apply_lighting(1) # Golden Hour
			world.jump_to_zone(2)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
			vehicle.chase.teleport(false)
			_capture_step = 3
			_capture_timer = 0.0
	elif _capture_step == 3:
		c.shift_request = 1
		if _capture_timer < 2.8:
			c.throttle = 1.0
			c.steer = 0.0
			c.handbrake = 0.0
		elif _capture_timer < 3.45:
			c.throttle = 0.85
			c.steer = 1.0
			c.handbrake = 1.0
		elif _capture_timer < 6.8:
			c.throttle = 1.0
			c.steer = -0.25
			c.handbrake = 0.0
		elif _capture_timer < 7.5:
			c.throttle = 0.85
			c.steer = -1.0
			c.handbrake = 1.0
		else:
			c.throttle = 1.0
			c.steer = 0.25
			c.handbrake = 0.0
		if _capture_timer >= 11.5:
			# Act 4 (35.5..48s): DestructionLab Real Car-to-Car Collision (CF-05 FWD + ModKit -> Parked Target)
			world.apply_lighting(0)
			_spawn_vehicle(0, true, 2, 0) # CF-05 Midnight Sapphire Aero Kit
			world.jump_to_zone(4) # Parked Target Car
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
			vehicle.chase.set_orbit(-0.22, 0.06)
			vehicle.chase.teleport(true)
			_capture_step = 4
			_capture_timer = 0.0
	elif _capture_step == 4:
		c.shift_request = 1
		if vehicle.damage.contact_events == 0:
			c.throttle = 1.0
			c.brake = 0.0
		else:
			c.throttle = 0.0
			c.brake = 1.0
			var u := clampf((_capture_timer - 4.0) / 3.0, 0.0, 1.0)
			vehicle.chase.set_orbit(lerpf(-0.22, -0.88, u), lerpf(0.06, 0.11, u))
		if _capture_timer >= 9.0:
			# Act 5 (44.5..56s): Breakable Props Gauntlet Smash (CF-J01 Emerald Metallic + Ironclad 6.2L V8 MIT!)
			_spawn_vehicle(2, false, 0, 1) # CF-J01 V3 Emerald Metallic, Ironclad 6.2L V8 MIT
			world.jump_to_zone(6)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_FAR
			vehicle.chase.set_orbit(0.18, 0.06)
			vehicle.chase.teleport(true)
			_capture_step = 5
			_capture_timer = 0.0
	elif _capture_step == 5:
		c.shift_request = 1
		c.throttle = 0.95
		c.brake = 0.0
		c.steer = 0.0
		if _capture_timer >= 8.5:
			# Act 6 (53..62s): Night Proving Ground + Headlights + Rain Water Film Finale
			world.apply_lighting(3) # Night
			world.repair_player()
			world.jump_to_zone(0)
			vehicle.materials.apply_preset(0) # Emerald Metallic
			vehicle.materials.set_rain(0.82)
			vehicle.set_headlights(true)
			vehicle.chase.view_mode = ChaseCamera.ViewMode.CHASE_NEAR
			vehicle.chase.set_orbit(-0.55, 0.06)
			vehicle.chase.teleport(true)
			_capture_step = 6
			_capture_timer = 0.0
	elif _capture_step == 6:
		c.shift_request = 1
		vehicle.chase.set_orbit(-0.55 + _capture_timer * 0.28, 0.06)
		c.throttle = 0.72 if _capture_timer > 2.2 else 0.0
		c.brake = 0.0 if _capture_timer > 2.2 else 1.0
		if _capture_timer >= 7.5:
			print("CAPTURE_VIDEO_COMPLETE")
			get_tree().quit(0)
