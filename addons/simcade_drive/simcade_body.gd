class_name SimcadeBody
extends RigidBody3D

const Controls = preload("vehicle_input_state.gd")
const Telemetry = preload("vehicle_telemetry.gd")
const Suspension = preload("suspension.gd")
const Solver = preload("visual_chassis_solver.gd")
const Profile = preload("vehicle_profile.gd")
const Config = preload("profile_compiler.gd")
const Powertrain = preload("powertrain.gd")
const Driver = preload("driving_control.gd")
const Tire = preload("tire_model.gd")
const Guard = preload("collision_guard.gd")

signal impact_occurred(impact: Guard.Impact)
signal gear_changed(gear: int)
signal drift_state_changed(mode: Telemetry.Drift)

@export var profile: Profile = Profile.new()
var _config: Config
var _engine := Powertrain.new()
var _driver := Driver.new()
var _guard := Guard.new()

var controls := Controls.new()
var telemetry := Telemetry.new()
var _suspension := Suspension.new()
var _solver := Solver.new()
var _last_velocity: Vector3
var _transfer: Vector3
var _reset_pending: bool = false
var _reset_pose: Transform3D

func _ready() -> void:
	mass = profile.mass_kg
	_config = Config.new(profile)
	custom_integrator = false
	continuous_cd = true
	can_sleep = false
	center_of_mass_mode = CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 0.32 - Suspension.RADIUS, 0.0)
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
	var hull := CollisionShape3D.new()
	hull.shape = _make_hull()
	add_child(hull)
	_suspension.setup(self, telemetry)

func _make_hull() -> ConvexPolygonShape3D:
	# Kesitler: yarı genişlik, yerel yükseklik, yarı uzunluk.
	var points := PackedVector3Array()
	var bevel := 0.42 * tan(deg_to_rad(20.0))
	for ring: Vector3 in [Vector3(0.84, -0.17, 1.68), Vector3(0.91, -0.17 + bevel, 2.10),
			Vector3(0.91, 0.42, 2.05), Vector3(0.67, 1.0, 0.92)]:
		for x: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				for i: int in 4:
					var angle := i * PI / 6.0
					points.append(Vector3(x * (ring.x - 0.21 + 0.21 * cos(angle)), ring.y,
						z * (ring.z - 0.21 + 0.21 * sin(angle))))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape

func switch_profile(next: Profile, spawn: Transform3D) -> void:
	profile = next
	mass = profile.mass_kg
	_config = Config.new(profile)
	_suspension.retune(mass)
	reset_to(spawn)

func reset_to(pose: Transform3D) -> void:
	_reset_pose = pose
	_reset_pending = true

func _reset_state(state: PhysicsDirectBodyState3D) -> void:
	# Eski temas kuvvetlerinin yeni konuma bir adım daha taşınmasını önle.
	_reset_pending = false
	state.transform = _reset_pose
	state.linear_velocity = Vector3.ZERO
	state.angular_velocity = Vector3.ZERO
	global_transform = _reset_pose
	_last_velocity = Vector3.ZERO
	_transfer = Vector3.ZERO
	_solver = Solver.new()
	_engine = Powertrain.new()
	_driver = Driver.new()
	_guard = Guard.new()
	controls = Controls.new()
	var fresh := Telemetry.new()
	for i: int in 4:
		fresh.wheels[i].hub = telemetry.wheels[i].hub
		fresh.wheels[i].compression_m = Suspension.SAG
		fresh.wheels[i].previous_compression = Suspension.SAG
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
	var old_gear := telemetry.gear
	var old_mode := telemetry.drift_state
	telemetry.braking = maxf(controls.brake, controls.handbrake) > 0.01
	_suspension.solve(state, telemetry)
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
	# Sanal yük aktarımı yalnızca tutuşu değiştirir, yay kuvvetine eklenmez.
	var longitudinal := -signf(wheel.hub.z) * _transfer.z / Suspension.WHEELBASE
	var lateral := -signf(wheel.hub.x) * _transfer.x / Suspension.TRACK
	var extra := 0.5 * mass * 0.32 * (longitudinal + lateral)
	return maxf(0.0, wheel.support_n + extra)
