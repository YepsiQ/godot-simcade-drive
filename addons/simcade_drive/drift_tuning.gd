class_name SimcadeDriftTuning
extends Resource
## Rear-axle slide behavior and manual countersteer rack budget parameters.
##
## Defaults match the accepted Balanced driving feel calibration.
## There is no automatic drift trigger, artificial yaw torque, or auto-countersteer.

## Enables progressive rear scrub tracking and manual countersteer rack room.
@export var enabled: bool = true
## Handbrake locking effectiveness on the rear axle (0..1).
@export_range(0.30, 1.0, 0.01) var hand_force: float = 0.65
## Share of rear grip budget allocated to longitudinal drive during slides.
@export_range(0.40, 1.20, 0.01) var power_share: float = 0.90
## Retained rear lateral grip multiplier while scrubbing.
@export_range(0.75, 1.15, 0.01) var slide_grip: float = 1.00
## Rear scrub recovery time constant in seconds when straightening out.
@export_range(0.08, 0.80, 0.01) var recovery: float = 0.38
## Fraction of extra countersteer rack angle opened when the player steers into a slide.
@export_range(0.0, 1.0, 0.01) var rack_gain: float = 0.52
## Keyboard steering transition speed multiplier while the rear axle is sliding.
@export_range(1.0, 1.80, 0.01) var transition: float = 1.15


func rack_weight(rear_angle: float, forward_mps: float) -> float:
	return smoothstep(4.0, 10.0, forward_mps) * smoothstep(deg_to_rad(5.0), deg_to_rad(17.0), absf(rear_angle))


func manual_lock(base: float, level: float, rear_angle: float, course: float, weight: float, max_lock_deg: float = 42.0) -> float:
	# Open extra rack travel only in the direction the player actively steers.
	# Neutral input always returns zero; never injects a target yaw angle.
	if level * rear_angle <= 0.0 or weight <= 0.0:
		return base
	var available := minf(deg_to_rad(max_lock_deg), maxf(0.0, course * signf(level)) + deg_to_rad(5.0))
	var extra := maxf(0.0, available * absf(level) - absf(base))
	return base + signf(level) * extra * weight * rack_gain
