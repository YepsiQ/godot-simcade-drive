class_name SimcadeHandlingTuning
extends Resource
## Steering rack, keyboard ramp, and tire slip-curve calibration parameters.
##
## Defaults match the accepted Balanced driving feel calibration.

const DriftTuning = preload("drift_tuning.gd")
const PowertrainTuning = preload("motor_tuning.gd")

enum FeelPreset {
	BALANCED,
	AGILE,
	SMOOTH,
}

## Enables calibrated steering and tire response curves.
## Set false to reproduce the v1.0 legacy steering and tire model.
@export var enabled: bool = true
## Enables coasting downshift hysteresis (56% vs 76%) and bounded countersteer unwind.
@export var calibrated: bool = true
## Mechanical steering rack limit in degrees (synced from VehicleProfile.max_steer_lock_deg).
@export_range(24.0, 52.0, 0.5) var lock_deg: float = 40.0
## Steering angle sensitivity scale applied to commanded lock.
@export_range(0.50, 1.25, 0.01) var sensitivity: float = 0.80
## Keyboard steering turn-in rate (1/s).
@export_range(3.0, 18.0, 0.25) var rise: float = 9.5
## Keyboard steering centering rate when keys are released (1/s).
@export_range(3.0, 18.0, 0.25) var unwind: float = 11.0
## Speed-sensitive steering damping factor at highway speeds.
@export_range(0.30, 1.40, 0.02) var speed_gain: float = 0.90
## Front axle rolling lateral grip multiplier.
@export_range(0.70, 1.25, 0.01) var front_grip: float = 0.95
## Rear axle rolling lateral grip multiplier.
@export_range(0.70, 1.25, 0.01) var rear_grip: float = 0.91
## Front tire peak slip angle in degrees.
@export_range(4.5, 9.5, 0.05) var peak_deg: float = 6.10
## Post-peak tire sliding friction ratio.
@export_range(0.75, 0.96, 0.01) var slide: float = 0.89
## Slip-angle falloff width past peak in degrees.
@export_range(8.0, 28.0, 0.5) var falloff_deg: float = 17.5

## Internal runtime references populated by [ProfileCompiler].
var motor: PowertrainTuning = PowertrainTuning.new()
var drift: DriftTuning = DriftTuning.new()


func steering(level: float, speed: float, course: float, wheelbase: float, forward: bool) -> float:
	var pace := smoothstep(9.0, 49.0, speed)
	var peak := deg_to_rad(peak_deg)
	var budget := peak * clampf(1.06 - 0.16 * speed_gain * pace, 0.70, 1.06)
	var geometry := atan(wheelbase * 15.0 / maxf(speed * speed, 1.0))
	# Allow only a bounded correction from front-axle trajectory so rapid
	# direction changes never pull the rack across center on their own.
	var path := clampf(course * signf(level), -0.38 * peak, geometry + 0.25 * peak)
	var follow := smoothstep(6.0, 17.0, speed) if forward else 0.0
	var lock := budget + lerpf(geometry, path, 0.83 * follow)
	var limit := deg_to_rad(lock_deg)
	return clampf(level * sensitivity * minf(limit, lock), -limit, limit)


## Applies one of the three verified feel presets (Balanced, Agile, or Smooth)
## onto the provided handling, drift, and powertrain resources.
static func apply_preset(preset: FeelPreset, h: SimcadeHandlingTuning, d: DriftTuning, m: PowertrainTuning) -> void:
	match preset:
		FeelPreset.BALANCED:
			h.rise = 9.5
			h.unwind = 11.0
			h.speed_gain = 0.90
			h.front_grip = 0.95
			h.rear_grip = 0.91
			h.peak_deg = 6.10
			h.slide = 0.89
			h.falloff_deg = 17.5
			d.hand_force = 0.65
			d.power_share = 0.90
			d.slide_grip = 1.00
			d.recovery = 0.38
			d.rack_gain = 0.52
			d.transition = 1.15
			m.response = 0.052
			m.engine_brake = 0.22
			m.rolling = 0.80
			m.air_drag = 0.84
			m.differential = 0.47
			m.scrub_relief = 0.30
		FeelPreset.AGILE:
			h.rise = 11.5
			h.unwind = 12.5
			h.speed_gain = 0.80
			h.front_grip = 0.98
			h.rear_grip = 0.92
			h.peak_deg = 5.95
			h.slide = 0.87
			h.falloff_deg = 16.0
			d.hand_force = 0.68
			d.power_share = 0.93
			d.slide_grip = 0.99
			d.recovery = 0.35
			d.rack_gain = 0.56
			d.transition = 1.20
			m.response = 0.047
			m.engine_brake = 0.26
			m.rolling = 0.85
			m.air_drag = 0.88
			m.differential = 0.50
			m.scrub_relief = 0.28
		FeelPreset.SMOOTH:
			h.rise = 8.0
			h.unwind = 9.0
			h.speed_gain = 1.00
			h.front_grip = 0.93
			h.rear_grip = 0.92
			h.peak_deg = 6.25
			h.slide = 0.92
			h.falloff_deg = 22.0
			d.hand_force = 0.61
			d.power_share = 0.82
			d.slide_grip = 1.03
			d.recovery = 0.44
			d.rack_gain = 0.49
			d.transition = 1.10
			m.response = 0.065
			m.engine_brake = 0.16
			m.rolling = 0.72
			m.air_drag = 0.78
			m.differential = 0.41
			m.scrub_relief = 0.32
