extends Node3D

const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const StudioCar = preload("studio_car.gd")
const ImpactCamera = preload("impact_camera.gd")
const Hud = preload("hud.gd")
const Track = preload("track.gd")
const PROFILES := [preload("profiles/fwd.tres"), preload("profiles/rwd.tres"), preload("profiles/awd.tres")]
const VIEWS := [Vector3(2.45, 1.96, 6.15), Vector3(5.3, 0.8, 1.35),
	Vector3(-3.55, 1.22, -4.9), Vector3(0.0, 2.08, 6.6)]

@onready var car: Drive = $Chassis
@onready var model: StudioCar = $StudioCar
@onready var camera: ImpactCamera = $Camera
@onready var track: Track = $Track
@onready var hud: Hud = $HUD
@onready var _start: Transform3D = car.global_transform
@onready var _spawn: Transform3D = _start
var open_pad: bool = false
var view_index: int = 0
var _reset: bool = false
var _selection: int = -1
var _lane: int = -1

func _ready() -> void:
	car.reset_physics_interpolation()
	car.impact_occurred.connect(hud.show_impact)
	car.impact_occurred.connect(camera.on_impact)

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		if event.physical_keycode >= KEY_1 and event.physical_keycode <= KEY_3:
			_selection = event.physical_keycode - KEY_1
		if event.physical_keycode >= KEY_4 and event.physical_keycode <= KEY_8:
			_lane = event.physical_keycode - KEY_4
			open_pad = false
			_spawn = Transform3D(Basis.IDENTITY, Track.barrier_spawn(_lane))
			_reset = true
		if event.physical_keycode == KEY_R:
			_reset = true
		if event.physical_keycode == KEY_C:
			view_index = (view_index + 1) % VIEWS.size()
		if event.physical_keycode == KEY_TAB:
			open_pad = _lane < 0 and not open_pad
			_lane = -1
			_spawn = Transform3D(Basis.IDENTITY, Track.DRIFT_SPAWN) if open_pad else _start
			_reset = true

func _physics_process(_delta: float) -> void:
	if _selection >= 0 or _reset or car.position.y < -3.0:
		hud.hit = null
		camera.reset()
		track.reset_targets()
	if _selection >= 0:
		car.switch_profile(PROFILES[_selection], _spawn)
		_selection = -1
		_reset = false
		return
	if _reset or car.position.y < -3.0:
		_reset = false
		car.reset_to(_spawn)
		return
	var cmd := car.controls
	var right := Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var left := Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var up := Input.is_physical_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)
	var down := Input.is_physical_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)
	cmd.steer = float(right) - float(left)
	cmd.handbrake = float(Input.is_key_pressed(KEY_SHIFT))
	cmd.shift_request = int(up) - int(down)
	var opposite := cmd.shift_request * car.telemetry.forward_mps < -0.25
	cmd.brake = 1.0 if opposite or Input.is_key_pressed(KEY_SPACE) or (up and down) else 0.0
	cmd.throttle = 1.0 if cmd.shift_request != 0 and cmd.brake == 0.0 else 0.0

func _process(delta: float) -> void:
	var frame := car.get_global_transform_interpolated()
	model.sync(car, frame)
	var look_ahead := 1.65 if view_index == 0 or view_index == 3 else 0.0
	camera.follow(frame, VIEWS[view_index], look_ahead, delta)
	hud.data = car.telemetry
	hud.profile = car.profile
	hud.open_pad = open_pad
	hud.lane = _lane
	hud.queue_redraw()
