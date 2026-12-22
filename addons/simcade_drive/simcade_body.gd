class_name SimcadeBody
extends RigidBody3D
## Core zero-dependency simcade vehicle rigid body for Godot 4.7+ and Jolt Physics 3D.
##
## Creates its own bevelled convex collision hull and wheel probes.
## Supply inputs through [member controls] and read live state from [member telemetry].
## Local forward is -Z, up is +Y, right is +X. Spawn its origin at
## `profile.front_wheel_radius_m` (default `0.34 m`) above a static floor on layer 1.

const Controls = preload("vehicle_input_state.gd")
const Telemetry = preload("vehicle_telemetry.gd")
const Suspension = preload("suspension.gd")
const SuspensionTuning = preload("suspension_tuning.gd")
const HandlingTuning = preload("handling.gd")
const Solver = preload("visual_chassis_solver.gd")
const Profile = preload("vehicle_profile.gd")
const Config = preload("profile_compiler.gd")
const Powertrain = preload("powertrain.gd")
const Driver = preload("driving_control.gd")
const Tire = preload("tire_model.gd")
const Guard = preload("collision_guard.gd")

## Emitted once per discrete wall or dynamic-body impact.
signal impact_occurred(impact: Guard.Impact)
## Emitted whenever the active gear changes (-1 = Reverse, 1..N = Forward).
signal gear_changed(gear: int)
## Emitted whenever the telemetry drift state transitions.
signal drift_state_changed(mode: Telemetry.Drift)

## Vehicle specification resource defining dimensions, drivetrain, and tuning.
@export var profile: Profile = Profile.new()

## Normalized driver controls written each physics step by your input layer or AI.
var controls: Controls = Controls.new()
## Live read-only physics telemetry updated every tick.
var telemetry: Telemetry = Telemetry.new()
## Optional full per-wheel terrain contact provider: `func(wheel_idx: int, wheel: VehicleTelemetry.Wheel, state: PhysicsDirectBodyState3D) -> bool`.
## Return true when the external provider handled contact for that wheel.
var terrain_contact: Callable
## Optional lightweight per-wheel surface modifier: `func(wheel: VehicleTelemetry.Wheel) -> void`.
## Called after built-in ground contact to set grip_scale, soil_drag, soil_softness, and surface_name.
var surface_response: Callable

## Enables manual forward gear shifting via [method request_shift].
var manual_transmission: bool:
	get:
		return _engine.manual_shift_mode
	set(value):
		_engine.manual_shift_mode = value

var _config: Config
var _engine: Powertrain = Powertrain.new()
var _driver: Driver = Driver.new()
var _guard: Guard = Guard.new()
var _suspension: Suspension = Suspension.new()
var _solver: Solver = Solver.new()
var _hull_node: CollisionShape3D
var _last_velocity: Vector3 = Vector3.ZERO
var _transfer: Vector3 = Vector3.ZERO
var _reset_pending: bool = false
var _reset_pose: Transform3D = Transform3D.IDENTITY


func _ready() -> void:
	if profile == null:
		profile = Profile.new()
	custom_integrator = false
	continuous_cd = true
	can_sleep = false
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	linear_damp_mode = DAMP_MODE_REPLACE
	angular_damp_mode = DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.0
	collision_layer = 2
	collision_mask = 3
	max_contacts_reported = 12
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.0
	physics_material_override.bounce = 0.0

	_hull_node = CollisionShape3D.new()
	_hull_node.name = "SimcadeHull"
	add_child(_hull_node)

	_apply_profile_body()
	_suspension.setup(self, telemetry, _config)


func _apply_profile_body() -> void:
	mass = profile.mass_kg
	_config = Config.new(profile)
	center_of_mass = Vector3(
		0.0,
		_config.cg_height - _config.wheel_radius.x,
		(0.5 - _config.front_weight) * _config.wheelbase,
	)
	inertia = profile.custom_inertia
	if is_instance_valid(_hull_node):
		_hull_node.shape = _make_hull()


func _make_hull() -> ConvexPolygonShape3D:
	# Cross-sections: half-width, local height, half-length (20 deg lower bevel).
	var points := PackedVector3Array()
	var bevel := 0.42 * tan(deg_to_rad(20.0))
	for ring: Vector3 in [
		Vector3(0.84, -0.17, 1.68),
		Vector3(0.91, -0.17 + bevel, 2.10),
		Vector3(0.91, 0.42, 2.05),
		Vector3(0.67, 1.00, 0.92),
	]:
		for x: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				for i: int in 4:
					var angle := i * PI / 6.0
					points.append(Vector3(
						x * (ring.x - 0.21 + 0.21 * cos(angle)),
						ring.y,
						z * (ring.z - 0.21 + 0.21 * sin(angle)),
					))
	var scale := profile.hull_size_m / Vector3(1.82, 1.312, 4.40)
	if not scale.is_equal_approx(Vector3.ONE):
		for i: int in points.size():
			points[i] *= scale
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


## Switches to a new [VehicleProfile] at runtime, updating mass, inertia, hull,
## wheel probes, and resetting cleanly to [param spawn].
func switch_profile(next: Profile, spawn: Transform3D) -> void:
	profile = next if next != null else Profile.new()
	_apply_profile_body()
	_suspension.reconfigure(self, telemetry, _config)
	reset_to(spawn)


## Applies one of the three verified feel presets (Balanced, Agile, Smooth) live
## without resetting the vehicle position, velocity, or gear.
func apply_feel_preset(preset: HandlingTuning.FeelPreset) -> void:
	if _config == null:
		return
	HandlingTuning.apply_preset(preset, _config.handling, _config.handling.drift, _config.handling.motor)


## Switches ground contact probe mode at runtime (5-ray PATCH vs legacy SPHERE).
func set_contact_mode(mode: SuspensionTuning.ContactMode) -> void:
	_suspension.tuning.contact_mode = mode
	_suspension.clear_history()


## Requests a manual gear step (+1 upshift, -1 downshift) when [member manual_transmission] is true.
func request_shift(delta: int) -> void:
	if manual_transmission:
		_engine.manual_gear_delta = clampi(delta, -1, 1)


## Returns the static ride-height suspension droop (metres) for the front or rear axle.
func get_suspension_droop(front: bool) -> float:
	return _suspension.droop(front)


## Returns the maximum suspension compression travel (metres).
func get_suspension_max_travel() -> float:
	return _suspension.max_travel()


## Returns the compiled active [ProfileCompiler] configuration for inspection or live tuning.
func get_compiled_config() -> Config:
	return _config


## Returns the active [SimcadeSuspension] solver instance.
func get_suspension() -> Suspension:
	return _suspension


## Safely teleports the vehicle to [param pose] on the next physics step,
## clearing velocities, contact history, and physics interpolation.
func reset_to(pose: Transform3D) -> void:
	_reset_pose = pose
	_reset_pending = true


func _reset_state(state: PhysicsDirectBodyState3D) -> void:
	var keep_manual := _engine.manual_shift_mode
	_reset_pending = false
	state.transform = _reset_pose
	state.linear_velocity = Vector3.ZERO
	state.angular_velocity = Vector3.ZERO
	global_transform = _reset_pose
	_last_velocity = Vector3.ZERO
	_transfer = Vector3.ZERO
	_solver = Solver.new()
	_engine = Powertrain.new()
	_engine.manual_shift_mode = keep_manual
	_driver = Driver.new()
	_guard = Guard.new()
	_suspension.clear_history()
	controls = Controls.new()
	var fresh := Telemetry.new()
	for i: int in 4:
		var rest := _suspension.droop(i < 2)
		fresh.wheels[i].radius = telemetry.wheels[i].radius
		fresh.wheels[i].hub = telemetry.wheels[i].hub
		fresh.wheels[i].compression_m = rest
		fresh.wheels[i].previous_compression = rest
	telemetry = fresh
	reset_physics_interpolation()


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	var hit: Guard.Impact
	if _reset_pending:
		_reset_state(state)
	else:
		hit = _guard.step(state, _last_velocity, telemetry, _config.tuning, profile)
	var axes := state.transform.basis
	var dv := state.linear_velocity - _last_velocity
	_last_velocity = state.linear_velocity
	var acceleration := axes.transposed() * dv / state.step
	_transfer = _transfer.lerp(acceleration.limit_length(12.0), 1.0 - exp(-12.0 * state.step))
	telemetry.speed_kmh = state.linear_velocity.length() * 3.6
	telemetry.forward_mps = state.linear_velocity.dot(-axes.z)
	telemetry.side_mps = state.linear_velocity.dot(axes.x)
	telemetry.ground_mps = Vector2(telemetry.forward_mps, telemetry.side_mps).length()
	var old_gear := telemetry.gear
	var old_mode := telemetry.drift_state
	telemetry.braking = maxf(controls.brake, controls.handbrake) > 0.01

	_suspension.solve(state, telemetry, terrain_contact, surface_response)
	for wheel: Telemetry.Wheel in telemetry.wheels:
		wheel.load_n = _normal_load(wheel) if wheel.support_n > 0.0 else 0.0

	_driver.step(state, controls, telemetry, _config)
	_engine.step(controls, telemetry, profile, _config, state.step, hit != null and hit.hard)
	_engine.aero(state, _config)
	for i: int in 4:
		Tire.solve(state, telemetry.wheels[i], i < 2, controls, telemetry, _config)

	var shift := signi(telemetry.gear - old_gear)
	if hit != null:
		_solver.jolt(axes.transposed() * hit.delta_v, _config.tuning.impact_jolt)
	var shock := maxf(dv.length() - 0.9, 0.0) if hit == null else 0.0
	_solver.step(telemetry.pose, acceleration, shift, shock, state.step)

	if hit != null:
		impact_occurred.emit(hit)
	if shift != 0:
		gear_changed.emit(telemetry.gear)
	if old_mode != telemetry.drift_state:
		drift_state_changed.emit(telemetry.drift_state)


func _normal_load(wheel: Telemetry.Wheel) -> float:
	# Virtual load transfer modifies tire friction capacity without feeding back into springs.
	var longitudinal := -signf(wheel.hub.z) * _transfer.z / _config.wheelbase
	var axle_track := _config.track.x if wheel.hub.z < 0.0 else _config.track.y
	var lateral := -signf(wheel.hub.x) * _transfer.x / axle_track
	var extra := 0.5 * mass * (0.22 * longitudinal + 0.30 * lateral)
	return maxf(0.0, wheel.support_n + extra)
