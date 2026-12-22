class_name SimcadePowertrainTuning
extends Resource
## Coupled driven-wheel powertrain, engine braking, differential, and aero resistance tuning.
##
## Defaults match the accepted Balanced driving feel calibration.

## Enables the coupled 120 Hz rim-inertia powertrain solver.
## Set false to fall back to the simpler v1.0 kinematic powertrain.
@export var enabled: bool = true
## Overall engine power multiplier (1.0 = profile power_hp).
@export_range(0.50, 1.50, 0.01) var power: float = 1.0
## Midrange torque fullness (0.0 = peaky high-RPM, 1.0 = broad midrange torque).
@export_range(0.0, 1.0, 0.01) var midrange: float = 0.55
## Throttle pedal smoothing time constant in seconds.
@export_range(0.015, 0.15, 0.002) var response: float = 0.052
## Off-throttle engine braking scale.
@export_range(0.05, 1.0, 0.01) var engine_brake: float = 0.22
## Tire rolling resistance multiplier (1.0 = 0.013 base coefficient).
@export_range(0.40, 1.50, 0.01) var rolling: float = 0.80
## Aerodynamic drag multiplier applied on top of compiled drag coefficient.
@export_range(0.40, 1.50, 0.01) var air_drag: float = 0.84
## Automatic upshift/downshift clutch duration in seconds.
@export_range(0.05, 0.35, 0.005) var shift_time: float = 0.145
## Axle differential locking strength (0.0 = open 50/50, 1.0 = full TBR lock).
@export_range(0.0, 1.0, 0.01) var differential: float = 0.47
## Automatic transmission gear-hold strength while drifting or sliding.
@export_range(0.0, 1.0, 0.01) var gear_hold: float = 0.80
## High slip-angle lateral scrub resistance relief (0.0..0.60).
@export_range(0.0, 0.60, 0.01) var scrub_relief: float = 0.30
