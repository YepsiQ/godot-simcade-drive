class_name ProfileCompiler
extends RefCounted
## Compiles designer-facing [VehicleProfile] parameters into internal physics constants.

const Profile = preload("vehicle_profile.gd")
const SuspensionTuning = preload("suspension_tuning.gd")
const HandlingTuning = preload("handling.gd")
const DriftTuning = preload("drift_tuning.gd")
const PowertrainTuning = preload("motor_tuning.gd")

const DEFAULT_GEAR_SPEEDS := [0.27, 0.42, 0.57, 0.73, 0.89, 1.065]

var wheelbase: float = 2.64
var track: Vector2 = Vector2(1.64, 1.64)
var wheel_radius: Vector2 = Vector2(0.34, 0.34)
var front_weight: float = 0.50
var cg_height: float = 0.34
var brake_strength: float = 0.92
var brake_bias: float = 0.62
var limit_top_gear: bool = false

var split: float = 1.0
var speeds: Array[float] = []
var suspension_tuning: SuspensionTuning
var handling: HandlingTuning
var tuning: Profile.Overrides

var peak_slip: float = 0.14
var peak_mu: float = 1.02
var slide_ratio: float = 0.84
var falloff_width: float = 0.24
var rear_peak: float = 0.12
var front_bias: float = 0.0
var steer_rate: float = 6.6
var tbr: float = 2.4
var wheel_power: float = 75000.0
var redline: float = 7200.0
var vmax: float = 51.4
var drag: float = 0.45
var downforce: float = 0.04
var static_load: float = 2744.0


func _init(p: Profile) -> void:
	wheelbase = maxf(1.5, p.wheelbase_m)
	track = Vector2(maxf(1.0, p.front_track_m), maxf(1.0, p.rear_track_m))
	wheel_radius = Vector2(maxf(0.20, p.front_wheel_radius_m), maxf(0.20, p.rear_wheel_radius_m))
	front_weight = clampf(p.front_weight_distribution, 0.35, 0.68)
	cg_height = p.cg_height_m
	brake_strength = p.brake_strength
	brake_bias = p.brake_bias_front
	limit_top_gear = p.limit_top_gear_speed

	suspension_tuning = (p.suspension.duplicate() as SuspensionTuning) if p.suspension != null else SuspensionTuning.new()
	handling = (p.handling.duplicate() as HandlingTuning) if p.handling != null else HandlingTuning.new()
	handling.drift = (p.drift.duplicate() as DriftTuning) if p.drift != null else DriftTuning.new()
	handling.motor = (p.powertrain.duplicate() as PowertrainTuning) if p.powertrain != null else PowertrainTuning.new()
	handling.lock_deg = p.max_steer_lock_deg

	if p.advanced != null:
		tuning = p.advanced.duplicate() as Profile.Overrides
	else:
		tuning = Profile.Overrides.new()
		if not handling.enabled:
			tuning.lateral_scale = 1.0

	peak_mu = p.grip
	peak_slip = deg_to_rad(lerpf(10.0, 8.0, p.responsiveness))
	slide_ratio = lerpf(0.76, 0.88, p.stability)
	falloff_width = deg_to_rad(lerpf(9.0, 16.0, p.stability))
	tbr = lerpf(1.4, 3.6, p.drift_ability)
	if p.advanced != null:
		peak_slip = deg_to_rad(p.advanced.peak_slip_deg)
		slide_ratio = p.advanced.slide_ratio
		falloff_width = deg_to_rad(p.advanced.falloff_width_deg)
		tbr = p.advanced.torque_bias_ratio

	rear_peak = peak_slip * (0.94 - 0.12 * p.stability)
	front_bias = 0.14 * (p.balance - 0.5) - 0.045 * p.stability
	steer_rate = lerpf(5.4, 7.8, p.responsiveness)
	static_load = 0.25 * p.mass_kg * 9.8
	wheel_power = p.power_hp * 745.7 * 0.88
	redline = p.redline_rpm if p.redline_rpm > 1000.0 else lerpf(6500.0, 7900.0, p.responsiveness)
	vmax = maxf(15.0, p.top_speed_kmh / 3.6)

	split = p.front_split if p.drive_type == Profile.DriveType.AWD else float(p.drive_type == Profile.DriveType.FWD)
	speeds.clear()
	if not p.gear_ratios.is_empty() and p.final_drive > 0.0:
		var driven_radius := lerpf(wheel_radius.y, wheel_radius.x, split)
		for gear_ratio: float in p.gear_ratios:
			if gear_ratio > 0.0:
				speeds.append(redline * TAU / 60.0 * driven_radius / (gear_ratio * p.final_drive * vmax))
	if speeds.is_empty():
		for ratio_norm: float in DEFAULT_GEAR_SPEEDS:
			speeds.append(ratio_norm)

	# Equilibrium aero drag balances wheel power against rolling resistance at vmax.
	if p.drag_coefficient > 0.0:
		drag = p.drag_coefficient
	else:
		drag = maxf(0.15, (wheel_power / vmax - 0.013 * p.mass_kg * 9.8) / (vmax * vmax))
	downforce = p.downforce_kg_at_200 * 9.8 / pow(200.0 / 3.6, 2.0)


func steering_gain(speed: float) -> float:
	return lerpf(1.0, tuning.high_speed_response, smoothstep(36.0, 62.0, speed))


## Keeps low-speed parking contact and deliberate handbrake slides on base grip.
func cornering_scale(speed: float, hand_lock: float) -> float:
	var rolling := smoothstep(3.0, 10.0, speed)
	return lerpf(1.0, tuning.lateral_scale, rolling * (1.0 - hand_lock))
