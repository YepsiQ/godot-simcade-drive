extends Node3D
## Main controller for the standalone SimcadeDrive v2.0 Proving Ground demo.
##
## Integrates:
##   - SimcadeBody (120 Hz Jolt physics core)
##   - SimcadeChaseCamera (horizon-locked camera + speed FOV + impact kick)
##   - SimcadeInputCollector (keyboard + gamepad auto-switching)
##   - SimcadeSurfaceSampler (multi-surface grip/drag/softness zones)
##   - StudioCar + SkidMarks (procedural 3D vehicles, body motion, tire tracks)

const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const ChaseCamera = preload("res://addons/simcade_drive/camera/simcade_chase_camera.gd")
const InputCollector = preload("res://addons/simcade_drive/input/simcade_input_collector.gd")
const Handling = preload("res://addons/simcade_drive/handling.gd")
const SuspensionTuning = preload("res://addons/simcade_drive/suspension_tuning.gd")
const StudioCar = preload("studio_car.gd")
const SkidMarks = preload("skid_marks.gd")
const Track = preload("track.gd")
const Hud = preload("hud.gd")

const PROFILES := [
	preload("profiles/fwd.tres"),
	preload("profiles/rwd.tres"),
	preload("profiles/awd.tres"),
]

@onready var car: Drive = $Chassis
@onready var model: StudioCar = $StudioCar
@onready var camera: Camera3D = $Camera
@onready var track: Track = $Track
@onready var hud: Hud = $HUD

var chase_camera := ChaseCamera.new()
var input_collector := InputCollector.new()
var skid_marks := SkidMarks.new()

var profile_index: int = 1 # Start in the Sport RWD Coupe on the Handling Circuit
var zone_index: int = 0
var impact_lane: int = 0
var feel_preset: int = 0
var autopilot_active: bool = false

var _orbiting: bool = false
var _spawn: Transform3D = Transform3D.IDENTITY
var _pending_profile: int = -1
var _pending_reset: bool = false


func _ready() -> void:
	add_child(chase_camera)
	add_child(skid_marks)

	car.surface_response = track.surface_sampler.apply_to_wheel
	car.impact_occurred.connect(hud.show_impact)
	car.impact_occurred.connect(chase_camera.on_impact)

	hud.car = car
	_spawn = Track.zone_spawn(zone_index, PROFILES[profile_index].front_wheel_radius_m, impact_lane)
	car.switch_profile(PROFILES[profile_index], _spawn)
	model.rebuild_for_profile(car.profile)
	chase_camera.teleport()


func select_profile(index: int) -> void:
	profile_index = clampi(index, 0, PROFILES.size() - 1)
	_spawn = Track.zone_spawn(zone_index, PROFILES[profile_index].front_wheel_radius_m, impact_lane)
	_pending_profile = profile_index


func select_zone(zone: int, lane: int = -1) -> void:
	zone_index = clampi(zone, 0, Track.ZONE_NAMES.size() - 1)
	if lane >= 0:
		impact_lane = clampi(lane, 0, Track.IMPACT_LANES.size() - 1)
	_spawn = Track.zone_spawn(zone_index, car.profile.front_wheel_radius_m, impact_lane)
	_pending_reset = true


func select_feel(preset: int) -> void:
	feel_preset = clampi(preset, 0, 2)
	car.apply_feel_preset(feel_preset as Handling.FeelPreset)


func reset_now() -> void:
	_pending_reset = true


func _unhandled_input(event: InputEvent) -> void:
	if autopilot_active:
		return
	input_collector.handle_input_event(event, car)

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_orbiting = event.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if _orbiting else Input.MOUSE_MODE_VISIBLE
		return
	if event is InputEventMouseMotion and _orbiting:
		chase_camera.orbit_mouse(event.relative)
		return

	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_Y:
				chase_camera.cycle_view()
			JOY_BUTTON_BACK:
				reset_now()
			JOY_BUTTON_DPAD_RIGHT:
				select_profile((profile_index + 1) % PROFILES.size())
			JOY_BUTTON_DPAD_LEFT:
				select_profile((profile_index - 1 + PROFILES.size()) % PROFILES.size())
			JOY_BUTTON_DPAD_UP:
				select_zone((zone_index + 1) % Track.ZONE_NAMES.size())
			JOY_BUTTON_DPAD_DOWN:
				select_zone((zone_index - 1 + Track.ZONE_NAMES.size()) % Track.ZONE_NAMES.size())
		return

	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		match event.physical_keycode:
			KEY_ESCAPE:
				get_tree().quit()
			KEY_1, KEY_2, KEY_3:
				select_profile(event.physical_keycode - KEY_1)
			KEY_4:
				select_zone(0)
			KEY_5:
				select_zone(1)
			KEY_6:
				select_zone(2)
			KEY_7:
				select_zone(3)
			KEY_8:
				if zone_index == 4:
					select_zone(4, (impact_lane + 1) % Track.IMPACT_LANES.size())
				else:
					select_zone(4, 0)
			KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9:
				select_zone(4, event.physical_keycode - KEY_F5)
			KEY_TAB:
				select_zone((zone_index + 1) % Track.ZONE_NAMES.size())
			KEY_U:
				select_feel(0)
			KEY_I:
				select_feel(1)
			KEY_O:
				select_feel(2)
			KEY_M:
				car.manual_transmission = not car.manual_transmission
			KEY_E:
				car.request_shift(1)
			KEY_Q:
				car.request_shift(-1)
			KEY_V:
				var cur := car.get_suspension().tuning.contact_mode
				var next_mode := SuspensionTuning.ContactMode.SPHERE if cur == SuspensionTuning.ContactMode.PATCH else SuspensionTuning.ContactMode.PATCH
				car.set_contact_mode(next_mode)
			KEY_C:
				chase_camera.cycle_view()
			KEY_T:
				hud.show_telemetry = not hud.show_telemetry
			KEY_H:
				hud.show_help = not hud.show_help
			KEY_R:
				reset_now()


func _physics_process(delta: float) -> void:
	if _pending_profile >= 0 or _pending_reset or car.position.y < -4.0:
		hud.hit = null
		hud.hit_timer = 0.0
		input_collector.reset()
		track.reset_targets()
		skid_marks.clear_marks()
		chase_camera.teleport()
		model.reset_visuals()

	if _pending_profile >= 0:
		car.switch_profile(PROFILES[_pending_profile], _spawn)
		car.apply_feel_preset(feel_preset as Handling.FeelPreset)
		model.rebuild_for_profile(car.profile)
		_pending_profile = -1
		_pending_reset = false
		return

	if _pending_reset or car.position.y < -4.0:
		_pending_reset = false
		car.reset_to(_spawn)
		return

	if not autopilot_active:
		input_collector.poll(delta, car)

	skid_marks.sample(car)


func _process(delta: float) -> void:
	var frame := car.get_global_transform_interpolated()
	model.sync(car, frame, delta)
	if not autopilot_active:
		chase_camera.follow(delta, camera, car, _orbiting)

	var surf := track.surface_sampler.sample_at(frame.origin)
	hud.zone_index = zone_index
	hud.impact_lane = impact_lane
	hud.feel_preset = feel_preset
	hud.view_mode = int(chase_camera.view_mode)
	hud.active_surface_name = surf.surface_name
	hud.active_surface_grip = surf.grip_scale
	hud.active_surface_color = surf.accent_color
	hud.tick(delta)
	hud.queue_redraw()
