class_name SimcadeChaseCamera
extends Node
## Horizon-locked filtered chase camera with dynamic speed FOV, accel/brake reach,
## subtle speed/road vibration, mouse orbit, and optional collision trauma kick.
##
## Strictly presentation-only: reads interpolated chassis transform and telemetry
## without feeding any forces back into [SimcadeBody].

const Body = preload("../simcade_body.gd")
const Guard = preload("../collision_guard.gd")

enum ViewMode {
	CHASE_FAR,
	CHASE_NEAR,
	HOOD,
	ORBIT_LOW,
}

@export_group("Follow Arm")
## Active view preset.
@export var view_mode: ViewMode = ViewMode.CHASE_FAR
## Chase arm position filter time constant in seconds.
@export_range(0.05, 0.50, 0.005) var position_time: float = 0.19
## Look orientation filter time constant in seconds.
@export_range(0.04, 0.40, 0.005) var rotation_time: float = 0.115
## Vertical height filter time constant in seconds.
@export_range(0.05, 0.60, 0.01) var height_time: float = 0.31
## Maximum chase yaw slewing speed in deg/s.
@export_range(35.0, 240.0, 1.0) var yaw_limit_deg: float = 96.0
## Base distance in metres for CHASE_FAR (CHASE_NEAR uses 79% of this distance).
@export_range(3.5, 10.0, 0.05) var distance: float = 6.25
## Mouse orbit sensitivity in degrees per pixel.
@export_range(0.05, 0.50, 0.01) var mouse_gain: float = 0.14
## Physics collision mask used for camera obstacle sweep (0 disables sweep).
@export_flags_3d_physics var obstacle_mask: int = 16

@export_group("Speed Presentation")
## Base vertical camera field of view in degrees.
@export_range(45.0, 85.0, 1.0) var base_fov: float = 58.0
## Additional FOV degrees gained between fov_start_kmh and fov_full_kmh.
@export_range(0.0, 32.0, 0.5) var fov_gain: float = 16.0
## Speed where FOV widening begins (km/h).
@export_range(20.0, 180.0, 5.0) var fov_start_kmh: float = 55.0
## Speed where FOV widening reaches full gain (km/h).
@export_range(80.0, 380.0, 5.0) var fov_full_kmh: float = 210.0
## Camera arm pull-back under acceleration in metres.
@export_range(0.0, 1.8, 0.02) var accel_pull_m: float = 0.68
## Camera arm push-in under braking in metres.
@export_range(0.0, 1.4, 0.02) var brake_push_m: float = 0.48
## Disables FOV widening, arm push/pull, and camera shake for motion comfort.
@export var comfort_mode: bool = false

@export_group("Vibration & Impact")
## Overall speed/road camera vibration intensity (0..1).
@export_range(0.0, 1.0, 0.05) var vibration_gain: float = 0.45
## Speed where speed-induced vibration starts (km/h).
@export_range(40.0, 220.0, 5.0) var vibration_start_kmh: float = 110.0
## Speed where speed-induced vibration saturates (km/h).
@export_range(80.0, 380.0, 5.0) var vibration_full_kmh: float = 220.0
## Maximum positional camera shake offset in metres.
@export_range(0.0, 0.06, 0.002) var max_shift_m: float = 0.022
## Maximum pitch/yaw micro-shake angle in degrees (horizon never rolls).
@export_range(0.0, 0.6, 0.02) var max_angle_deg: float = 0.18
## Enables short directional camera kick on [method on_impact].
@export var impact_kick_enabled: bool = true

var _offset := Vector2.ZERO
var _idle: float = 0.0
var _ready_pose: bool = false
var _rail_yaw: float = 0.0
var _look_yaw: float = 0.0
var _pitch: float = 0.0
var _arm := Vector3.ZERO
var _base_y: float = 0.0
var _probe := PhysicsShapeQueryParameters3D.new()

var _fov_state: float = 58.0
var _arm_ext: float = 0.0
var _phase: float = 0.0
var _wind_phase: float = 0.0
var _pulse: float = 0.0
var _pulse_rate: float = 0.0
var _last_load: float = 1.0
var _last_vel := Vector3.ZERO
var _last_stroke := Vector4.ZERO

var _trauma: float = 0.0
var _trauma_age: float = 0.0
var _trauma_dir := Vector3.ZERO


func _init() -> void:
	var lens := SphereShape3D.new()
	lens.radius = 0.22
	_probe.shape = lens


## Rotates the free mouse orbit offset around the vehicle.
func orbit_mouse(delta: Vector2) -> void:
	_idle = 0.0
	_offset.x = wrapf(_offset.x - deg_to_rad(delta.x * mouse_gain), -PI, PI)
	_offset.y = clampf(_offset.y + deg_to_rad(delta.y * mouse_gain), -0.23, 0.92)


## Immediately sets a manual orbit yaw/pitch offset (radians) and pauses auto-recenter.
func set_orbit(yaw_rad: float, pitch_rad: float) -> void:
	_idle = 0.0
	_offset = Vector2(wrapf(yaw_rad, -PI, PI), clampf(pitch_rad, -0.23, 0.92))


## Immediately clears manual mouse orbit offset.
func recenter_orbit() -> void:
	_offset = Vector2.ZERO


## Cycles through the built-in camera views.
func cycle_view() -> ViewMode:
	view_mode = ((int(view_mode) + 1) % ViewMode.size()) as ViewMode
	recenter_orbit()
	return view_mode


## Returns a human-readable label for the active [member view_mode].
func get_view_name() -> String:
	match view_mode:
		ViewMode.CHASE_FAR: return "Chase Far"
		ViewMode.CHASE_NEAR: return "Chase Near"
		ViewMode.HOOD: return "Hood Cam"
		ViewMode.ORBIT_LOW: return "Orbit Low"
	return "Chase"


## Resets camera filters after teleporting or switching vehicles.
func teleport(keep_orbit: bool = false) -> void:
	if not keep_orbit:
		recenter_orbit()
	_ready_pose = false
	_fov_state = base_fov
	_arm_ext = 0.0
	_pulse = 0.0
	_pulse_rate = 0.0
	_last_load = 1.0
	_last_vel = Vector3.ZERO
	_last_stroke = Vector4.ZERO
	_trauma = 0.0
	_trauma_age = 0.0


## Optional impact hook: connect `body.impact_occurred.connect(chase_camera.on_impact)`.
func on_impact(hit: Guard.Impact) -> void:
	if not impact_kick_enabled or comfort_mode or hit == null:
		return
	var strength := smoothstep(1.5, 42.0, hit.delta_v.length())
	if strength < _trauma * 0.5:
		return
	_trauma_dir = -hit.delta_v.normalized()
	_trauma = minf(1.0, strength + 0.25 * _trauma)
	_trauma_age = 0.0


## Updates [param camera] transform and FOV for the current frame.
func follow(dt: float, camera: Camera3D, body: Body, orbiting: bool = false) -> void:
	if dt <= 0.0 or camera == null or body == null:
		return
	var frame := body.get_global_transform_interpolated()
	var origin := frame.origin
	var t := body.telemetry

	var vel := body.linear_velocity
	var accel := Vector3.ZERO if not _ready_pose else frame.basis.transposed() * (vel - _last_vel) / dt
	_last_vel = vel
	var longitudinal := -accel.z * signf(t.forward_mps)

	var load_n := 0.0
	var stroke_rate := 0.0
	for i: int in 4:
		var w := t.wheels[i]
		var travel := w.compression_m - body.get_suspension_droop(i < 2)
		if w.grounded:
			load_n += w.load_n
			stroke_rate += 0.25 * clampf((travel - _last_stroke[i]) / maxf(0.001, dt * 0.64), -1.0, 1.0)
		_last_stroke[i] = travel if w.grounded else move_toward(_last_stroke[i], travel, 3.5 * dt)
	var load_factor := load_n / maxf(1.0, body.mass * 9.8)

	# Dynamic speed FOV
	var wide := smoothstep(fov_start_kmh, maxf(fov_full_kmh, fov_start_kmh + 5.0), t.speed_kmh)
	var desired_fov := base_fov + (fov_gain * wide if not comfort_mode else 0.0)
	var next_fov := lerpf(_fov_state, desired_fov, 1.0 - exp(-dt / 0.205))
	_fov_state = move_toward(_fov_state, next_fov, 24.0 * dt)

	# Hood camera sits on the chassis frame with speed FOV and subtle trauma kick.
	if view_mode == ViewMode.HOOD:
		var hood_pos := frame * Vector3(0.0, 0.94, -0.45)
		var hood_target := frame * Vector3(0.0, 0.78, -14.0)
		camera.global_position = hood_pos
		camera.look_at(hood_target, frame.basis.y)
		camera.fov = _fov_state + _step_trauma(dt, camera, frame.basis, false)
		_ready_pose = true
		return

	# Acceleration arm pull / braking push
	var gas := body.controls.throttle
	var brake := body.controls.brake
	var thrust := gas * (0.68 + 0.32 * smoothstep(0.0, 4.8, longitudinal)) * (1.0 - brake)
	var stop := 0.72 * brake + 0.28 * smoothstep(1.5, 10.5, -longitudinal)
	var travel_ext := (accel_pull_m * thrust - brake_push_m * stop) * smoothstep(1.0, 24.0, t.speed_kmh)
	if comfort_mode:
		travel_ext = 0.0
	var tau := 0.125 if brake > 0.1 else 0.19
	_arm_ext = move_toward(_arm_ext, lerpf(_arm_ext, travel_ext, 1.0 - exp(-dt / tau)), 3.8 * dt)

	# Horizon-locked chase arm
	var back := frame.basis.z
	var yaw := atan2(back.x, back.z) if back.y * back.y < 0.96 else _rail_yaw
	_idle = 0.0 if orbiting else _idle + dt
	if _idle > 2.25 and body.linear_velocity.length_squared() > 4.0:
		_offset *= exp(-3.2 * dt)
	var limit := deg_to_rad(yaw_limit_deg) * dt
	var mode_yaw_offset := 0.44 if view_mode == ViewMode.ORBIT_LOW else 0.0
	var target_yaw := yaw + _offset.x + mode_yaw_offset
	if not _ready_pose:
		_rail_yaw = target_yaw
		_base_y = origin.y
	_rail_yaw = rotate_toward(_rail_yaw, target_yaw, limit)
	_base_y = lerpf(_base_y, origin.y, 1.0 - exp(-dt / height_time))
	var pivot := Vector3(origin.x, _base_y + 0.55, origin.z)

	var reach := distance
	var elevation := 0.231
	if view_mode == ViewMode.CHASE_NEAR:
		reach = distance * 0.79
		elevation = 0.19
	elif view_mode == ViewMode.ORBIT_LOW:
		reach = distance * 0.86
		elevation = 0.14
	elevation += _offset.y

	var desired_arm := Basis(Vector3.UP, _rail_yaw) * Vector3(0.0, sin(elevation), cos(elevation)) * reach
	var kp := 1.0 - exp(-dt / position_time)
	_arm = _arm.lerp(desired_arm, kp) if _ready_pose else desired_arm
	var arm := _arm
	if _arm_ext != 0.0:
		arm += arm.normalized() * maxf(_arm_ext, minf(0.0, 3.65 - arm.length()))

	var roof := Vector3(origin.x, origin.y + 1.45, origin.z)
	var fraction := 1.0
	if obstacle_mask != 0 and body.get_world_3d() != null:
		_probe.collision_mask = obstacle_mask
		_probe.transform = Transform3D(Basis.IDENTITY, roof)
		_probe.motion = pivot + arm - roof
		fraction = body.get_world_3d().direct_space_state.cast_motion(_probe)[0]
	var eye := roof + (pivot + arm - roof) * fraction
	var delta := eye - pivot
	var az := atan2(delta.x, delta.z)
	var el := atan2(delta.y, maxf(0.2, Vector2(delta.x, delta.z).length()))
	if not _ready_pose:
		_look_yaw = az
		_pitch = el
	var kr := 1.0 - exp(-dt / rotation_time)
	_look_yaw = rotate_toward(_look_yaw, az, minf(limit, absf(angle_difference(_look_yaw, az)) * kr))
	_pitch = move_toward(_pitch, el, minf(0.65 * limit, absf(el - _pitch) * kr))
	var view := Basis(Vector3.UP, _look_yaw) * Basis(Vector3.RIGHT, -_pitch)

	# Speed/road micro-vibration (horizon never rolls)
	var vib := Vector2.ZERO
	var ang := Vector2.ZERO
	if not comfort_mode and not orbiting and vibration_gain > 0.0:
		var shake_out := _compute_vibration(dt, t.speed_kmh, t.rpm, load_factor, stroke_rate)
		vib = shake_out[0]
		ang = shake_out[1]

	eye += (view.x * vib.x + view.y * vib.y) * fraction
	if ang != Vector2.ZERO:
		view = Basis(Vector3.UP, ang.x) * view * Basis(Vector3.RIGHT, ang.y)
	camera.global_transform = Transform3D(view, eye)
	var trauma_fov := _step_trauma(dt, camera, Basis(Vector3.UP, _look_yaw), true)
	camera.fov = _fov_state + trauma_fov
	if not _ready_pose:
		camera.reset_physics_interpolation()
	_ready_pose = true


func _compute_vibration(dt: float, speed_kmh: float, rpm: float, load_factor: float, stroke_rate: float) -> Array:
	var pace := clampf(speed_kmh / 185.0, 0.0, 1.4)
	_phase = fposmod(_phase + dt * TAU * 12.0 * (0.63 + 0.37 * clampf(rpm / 7200.0, 0.0, 1.0)), TAU)
	_wind_phase = fposmod(_wind_phase + dt * TAU * (0.75 + 1.12 * pace), 100.0 * TAU)
	var mech := Vector2(0.52 * cos(_phase) + 0.14 * sin(2.0 * _phase), sin(_phase))
	var buffeting := Vector2(
		0.74 * sin(_wind_phase) + 0.26 * sin(_wind_phase * 1.61),
		0.46 * sin(_wind_phase * 1.39) + 0.34 * cos(_wind_phase * 2.13),
	)
	var impulse := clampf(load_factor - _last_load, -1.0, 1.0)
	_last_load = load_factor
	_pulse_rate += impulse * 24.0 + dt * (2600.0 * (stroke_rate - _pulse) - 65.0 * _pulse_rate)
	_pulse = clampf(_pulse + dt * _pulse_rate, -1.0, 1.0)
	var kick := Vector2(0.14, -1.0) * _pulse
	var gain := smoothstep(vibration_start_kmh, maxf(vibration_start_kmh + 5.0, vibration_full_kmh), speed_kmh) * vibration_gain
	var shift := (mech * 0.32 + buffeting * 0.60 + kick * 0.82).limit_length() * gain * max_shift_m
	var look := (Vector2(mech.y, -mech.x) * 0.21 + buffeting * 0.76 + kick * 0.60).limit_length() * deg_to_rad(max_angle_deg) * gain
	return [shift, look]


func _step_trauma(dt: float, camera: Camera3D, heading: Basis, allow_roll: bool) -> float:
	if _trauma <= 0.0:
		return 0.0
	var kick := _trauma * exp(-9.0 * _trauma_age)
	var shake := _trauma * _trauma
	var wave := Vector3(sin(_trauma_age * 87.0), cos(_trauma_age * 111.0), sin(_trauma_age * 69.0))
	camera.global_position += _trauma_dir * (0.30 * kick) + heading * wave * (0.065 * shake)
	camera.rotate_object_local(Vector3.RIGHT, -0.020 * kick + wave.y * 0.014 * shake)
	if allow_roll:
		var side := _trauma_dir.dot(heading.x)
		camera.rotate_object_local(Vector3.BACK, side * 0.042 * kick + wave.z * 0.018 * shake)
	_trauma_age += dt
	_trauma = move_toward(_trauma, 0.0, 2.25 * dt)
	return 4.0 * kick
