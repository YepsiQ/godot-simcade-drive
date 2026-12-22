class_name FrameworkVehicle
extends Node3D
## Unified complete-framework vehicle rig wiring all 6 modular addons cleanly:
##   1. SimcadeDrive       — 120 Hz Jolt physics, 5-ray digressive suspension, input, chase camera, body motion
##   2. SimcadeDestruction — GPU 3D dent fields, panel detachment, glass fracture, mechanical damage, CC0 audio
##   3. SimcadeDirt        — Wheel frame telemetry export & terrain contact hook
##   4. SimcadeAudio       — MIT VNS dual-layer engine/exhaust synthesizer + 7-key mechanical damage telemetry
##   5. SimcadeMods        — Exclusive Stock / Street Aero slot controllers wired into detachment
##   6. SimcadeMaterials   — Clearcoat metallic/flake/matte paint presets + live rain beading film

const Fleet = preload("res://demo/framework_fleet.gd")
const Car = preload("res://addons/simcade_destruction/car.gd")
const FleetRuntime = preload("res://addons/simcade_destruction/runtime08/fleet_runtime.gd")
const WheelFrame = preload("res://addons/simcade_dirt/wheel_frame.gd")
const ChaseCamera = preload("res://addons/simcade_drive/camera/simcade_chase_camera.gd")
const BodyMotion = preload("res://addons/simcade_drive/presentation/simcade_body_motion.gd")
const InputCollector = preload("res://addons/simcade_drive/input/simcade_input_collector.gd")
const HandlingTuning = preload("res://addons/simcade_drive/handling.gd")
const Synth = preload("res://addons/simcade_audio/vns_engine_synthesizer.gd")
const AudioBank = preload("res://addons/simcade_audio/engine_audio_profile.gd")
const AudioMod = preload("res://addons/simcade_audio/audio_mod_state.gd")
const Materials = preload("res://addons/simcade_materials/automotive_material_controller.gd")

var damage: Car = Car.new()
var body: Car.Drive
var frame: WheelFrame = WheelFrame.new()
var camera: Camera3D
var chase: ChaseCamera
var motion: BodyMotion = BodyMotion.new()
var input_collector: InputCollector = InputCollector.new()
var materials: Materials = Materials.new()
var audio: Synth

var spec: Dictionary = {}
var spec_index: int = 0
var fit_kit: bool = false
var audio_index: int = 0
var sport_exhaust: bool = true
var ride_height: float = 0.315
var is_player: bool = true
var headlights_on: bool = false

# Direct references matching DirtLab / ParticleFX / DestructionLab expectations
var _car: Node3D
var _knuckles: Array[Node3D] = []
var _wheels: Array[Node3D] = []
var _mounts: Array[Vector3] = []
var _headlights: Array[SpotLight3D] = []
var _stroke: Vector4 = Vector4.ZERO
var _previous_v: Vector3 = Vector3.ZERO
var _fresh: bool = true
var _audio_volume: float = 1.0
var _dry_gain: Vector2 = Vector2.ONE
var _ai_override: bool = false
var _feel_preset: HandlingTuning.FeelPreset = HandlingTuning.FeelPreset.BALANCED


func setup(
	runtime: FleetRuntime,
	damage_settings: Car.Settings,
	index: int,
	p_is_player: bool = true,
	use_mod_kit: bool = true,
	paint_preset: int = -1,
	p_audio_index: int = -1,
) -> bool:
	is_player = p_is_player
	spec_index = posmod(index, Fleet.VEHICLES.size())
	spec = Fleet.VEHICLES[spec_index].duplicate(true)
	fit_kit = use_mod_kit and bool(spec.has_kit)
	audio_index = p_audio_index if p_audio_index >= 0 else int(spec.audio_index)
	ride_height = float(spec.radius.x)

	var d := Car.Fleet.read(String(spec.code))
	if d.is_empty():
		push_error("FrameworkVehicle: missing damage profile for %s" % spec.code)
		return false

	body = damage.body
	body.profile = Fleet.build_profile(spec, _feel_preset)
	body.position.y = ride_height
	frame.radii = Vector4(spec.radius.x, spec.radius.x, spec.radius.y, spec.radius.y)

	damage.name = String(spec.code)
	add_child(damage)
	damage.fleet = d
	if bool(d.get("adaptive", false)):
		damage.rig = d
		damage.field.configure(d)
		body.rig = d
	runtime.prepare(damage)
	body.sounds = damage_settings.sounds
	damage.add_child(body)

	# Configure presentation body motion for this wheelbase & track
	motion.configure_from_dimensions(float(spec.base), maxf(float(spec.track.x), float(spec.track.y)), float(spec.kg), float(spec.springs[0]))

	var stock := runtime.stock(d)
	var contract := Car.Fleet.contract(d, "FrontBumper", Car.source)
	if not stock or contract.is_empty():
		push_error("FrameworkVehicle: failed to load GLB or FrontBumper contract for %s" % spec.code)
		return false

	damage.field.start(false, Car.Fleet.snapshots(d, fit_kit))
	if not damage.build(stock, contract, fit_kit, runtime.skin, true, true):
		push_error("FrameworkVehicle: Car.build failed for %s" % spec.code)
		return false

	damage.surfaces = Car.Surfaces.new()
	if not damage.surfaces.setup(damage, damage_settings):
		push_error("FrameworkVehicle: MaterialDamage setup failed for %s" % spec.code)
		return false

	damage.wheels = Car.Mechanics.new()
	damage.wheels.setup(damage, damage_settings)

	body.systems = Car.Drive.Systems.new(damage_settings)
	body.systems.top_gear = (spec.ratios as Array).size()
	body.systems.rig = damage.rig
	body.systems.reset()

	damage.engine_fx = Car.MechanicalFX.new()
	damage.add_child(damage.engine_fx)
	runtime.register_car(damage)

	_car = damage.model
	_car.position.y = -ride_height
	_knuckles = damage._knuckles
	_wheels = damage._wheels
	_mounts.clear()
	for joint: Node3D in _knuckles:
		_mounts.append(joint.position)

	# Attach Automotive Materials (clearcoat metallic/pearl/matte + rain film) onto the deformable skin
	var chosen_paint := paint_preset if paint_preset >= 0 else int(spec.default_paint)
	materials.attach_vehicle(_car, chosen_paint)
	_build_headlights()

	if is_player:
		chase = ChaseCamera.new()
		camera = Camera3D.new()
		add_child(chase)
		add_child(camera)
		body.impact_occurred.connect(chase.on_impact)
		camera.current = true
		camera.fov = 60.0
		camera.near = 0.055
		camera.far = 550.0
		audio = Synth.new()
		add_child(audio)
		if not load_audio_bank(audio_index):
			push_error("FrameworkVehicle: failed to load MIT MotorAudio bank index %d" % audio_index)
			return false
		set_sport_exhaust(sport_exhaust)

	return true


func _build_headlights() -> void:
	_headlights.clear()
	var size: Vector3 = spec.size
	var half_x := size.x * 0.34
	var head_y := size.y * 0.48
	var front_z := -size.z * 0.49
	for i: int in 2:
		var spot := SpotLight3D.new()
		spot.name = "HeadlightBeam_%s" % ("L" if i == 0 else "R")
		spot.position = Vector3(-half_x if i == 0 else half_x, head_y, front_z)
		spot.rotation_degrees = Vector3(-5.0, 2.5 if i == 0 else -2.5, 0.0)
		spot.light_color = Color(0.95, 0.98, 1.0)
		spot.light_energy = 26.0
		spot.spot_range = 95.0
		spot.spot_angle = 48.0
		spot.spot_attenuation = 1.15
		spot.shadow_enabled = is_player
		spot.visible = headlights_on
		_car.add_child(spot)
		_headlights.append(spot)


func set_headlights(on: bool) -> void:
	headlights_on = on
	for i: int in _headlights.size():
		_headlights[i].visible = on
	for lens in damage.surfaces.circuits:
		lens.apply_time(on)


func load_audio_bank(idx: int) -> bool:
	if not is_instance_valid(audio):
		return false
	audio_index = posmod(idx, Fleet.AUDIO_PROFILES.size())
	var entry: Dictionary = Fleet.AUDIO_PROFILES[audio_index]
	var bank := AudioBank.load_from_json(String(entry.path))
	if not bank or bank.bank_tier != "production_licensed" or not bank.commercial_redistribution:
		return false
	audio.load_profile(bank)
	_dry_gain = Vector2(audio.engine_layer.user_gain, audio.exhaust_layer.user_gain)
	set_sport_exhaust(sport_exhaust)
	return true


func set_sport_exhaust(sport: bool) -> void:
	sport_exhaust = sport
	if not is_instance_valid(audio):
		return
	audio.mod_state.exhaust_type = AudioMod.ExhaustType.SPORT if sport else AudioMod.ExhaustType.STOCK
	audio.mod_state.muffler_level = 0.0 if sport else 0.35


func set_feel_preset(preset: HandlingTuning.FeelPreset) -> void:
	_feel_preset = preset
	body.apply_feel_preset(preset)


func get_motor_audio_telemetry() -> Dictionary:
	return damage.get_motor_audio_telemetry()


func get_active_audio_label() -> String:
	return String(Fleet.AUDIO_PROFILES[audio_index].label)


func get_kit_status_label() -> String:
	if not bool(spec.has_kit):
		return "OEM Only"
	return "Street Aero Kit" if fit_kit else "Stock Body"


func camera_mode_label() -> String:
	return chase.get_view_name() if is_instance_valid(chase) else "Chase"


func place(pos: Vector3, yaw: float = 0.0, drop: float = 0.0) -> void:
	var pose := Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP * (ride_height + 0.014 + drop))
	body.global_transform = pose
	body.reset_to(pose)
	body.reset_history()
	body.get_suspension().clear_history()
	_stroke = Vector4.ZERO
	damage._previous_velocity = Vector3.ZERO
	motion.reset()
	if is_player:
		chase.teleport()
	_fresh = true
	body.reset_physics_interpolation()


func handle_input_event(event: InputEvent) -> void:
	if not is_player or _ai_override:
		return
	input_collector.handle_input_event(event, body)


func step_input(dt: float) -> void:
	if not is_player or _ai_override:
		return
	input_collector.poll(dt, body)


func step_audio(dt: float) -> void:
	if not is_player or not is_instance_valid(audio):
		return
	var t := body.telemetry
	var cfg := body.get_compiled_config()
	audio.bridge.transmission_mode = (
		Synth.BridgeScript.TransmissionMode.MANUAL
		if body.manual_transmission
		else Synth.BridgeScript.TransmissionMode.AUTOMATIC
	)
	audio.bridge.shift_smooth_ms = 1000.0 * cfg.handling.motor.shift_time * (0.85 if body.manual_transmission else 1.0)
	var health := get_motor_audio_telemetry()
	var eng_hp := float(health.get("EngineHealth", 1.0))
	var trans_hp := float(health.get("TransmissionHealth", 1.0))
	var stalled := bool(health.get("EngineStalled", false))
	var misfire := float(health.get("MisfireIntensity", 0.0))
	var eff := float(health.get("DrivetrainEfficiency", 1.0))

	audio.mod_state.engine_damage_level = 1.0 - eng_hp
	audio.bridge.shift_smooth_ms += 120.0 * (1.0 - trans_hp)
	_audio_volume = move_toward(_audio_volume, 0.0 if stalled else 1.0, dt / 0.15)
	audio.set_engine_layer_gain(_dry_gain.x * _audio_volume)
	audio.set_exhaust_layer_gain(_dry_gain.y * _audio_volume)

	var firing := 0.0 if stalled else (1.0 - misfire)
	var load_factor := firing * lerpf(1.0, eff, body.controls.throttle)
	audio.step_audio(
		dt,
		t.rpm,
		body.controls.throttle * firing,
		t.engine_load * load_factor,
		t.gear,
		false,
		t.sync_rpm,
	)


func step_visuals(dt: float, orbit_active: bool = false) -> void:
	if is_player:
		step_audio(dt)

	var t := body.telemetry
	var velocity := body.linear_velocity
	var accel := Vector3.ZERO if _fresh else body.global_basis.transposed() * (velocity - _previous_v) / maxf(dt, 0.0001)
	_previous_v = velocity

	var contacts := 0
	var soil_roughness := 0.0
	for i: int in 4:
		var w := t.wheels[i]
		var travel := w.compression_m - body.get_suspension_droop(i < 2)
		if w.grounded:
			contacts += 1
			soil_roughness += 0.25 * clampf((1.0 - w.grip_scale) / 0.15, 0.0, 1.0)
		_stroke[i] = travel if w.grounded else move_toward(_stroke[i], travel, 3.5 * dt)

	var pose := motion.step(dt, accel, _stroke, t.steering, t.braking, contacts)
	_car.rotation = Vector3(pose.x, 0.0, pose.y)
	var pivot := Vector3.UP * _mounts[0].y
	_car.position = Vector3.UP * (pose.z - ride_height) + pivot - _car.basis * pivot

	var inv := _car.transform.affine_inverse()
	for i: int in 4:
		var wheel := t.wheels[i]
		var joint := _knuckles[i]
		var axle := _mounts[i]
		var rise := _stroke[i] + wheel.radius - ride_height
		axle.y += (rise - (_car.transform * axle).y) / maxf(0.90, _car.basis.y.y)
		axle.y = clampf(axle.y, _mounts[i].y - 0.115, _mounts[i].y + 0.084)
		var tuck := smoothstep(0.012, 0.076, axle.y - _mounts[i].y)
		axle.x -= signf(axle.x) * tuck * 0.041
		joint.position = axle
		joint.basis = inv.basis * Basis(Vector3.UP, wheel.steer_rad)
		_wheels[i].rotation.x = wheel.spin_rad
		damage.wheels.pose(i, wheel)

	# Modulate headlight beam intensity & aim from DestructionLab headlight pane health
	if damage.surfaces and damage.surfaces.panes.has("Headlight_L") and damage.surfaces.panes.has("Headlight_R"):
		for i: int in 2:
			var pane = damage.surfaces.panes[["Headlight_L", "Headlight_R"][i]]
			pane.lamp.visible = false
			if i < _headlights.size():
				_headlights[i].light_energy = 26.0 * pane.power
				_headlights[i].visible = headlights_on and pane.power > 0.05

	if is_player:
		chase.follow(dt, camera, body, orbit_active)

	if _fresh:
		_car.reset_physics_interpolation()
	_fresh = false


func step_materials(dt: float, parallel: bool = false) -> void:
	materials.step(dt, body.telemetry.speed_kmh, parallel)
