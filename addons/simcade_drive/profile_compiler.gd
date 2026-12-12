class_name ProfileCompiler
extends RefCounted

const Profile = preload("vehicle_profile.gd")

var tuning: Profile.Overrides
var peak_slip: float
var peak_mu: float
var slide_ratio: float
var falloff_width: float
var rear_peak: float
var front_bias: float
var steer_rate: float
var tbr: float
var wheel_power: float
var redline: float
var vmax: float
var drag: float
var downforce: float
var static_load: float

func _init(p: Profile) -> void:
	tuning = p.advanced if p.advanced != null else Profile.Overrides.new()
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
	redline = lerpf(6500, 7900, p.responsiveness)
	vmax = p.top_speed_kmh / 3.6
	# Son viteste tekerlek gücü, hava ve yuvarlanma direncini dengeler.
	drag = maxf(0.15, (wheel_power / vmax - 0.013 * p.mass_kg * 9.8) / (vmax * vmax))
	downforce = p.downforce_kg_at_200 * 9.8 / pow(200.0 / 3.6, 2.0)

func steering_gain(speed: float) -> float:
	return lerpf(1.0, tuning.high_speed_response, smoothstep(36.0, 62.0, speed))
