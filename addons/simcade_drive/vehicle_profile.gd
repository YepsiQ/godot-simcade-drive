class_name VehicleProfile
extends Resource
## High-level vehicle specification resource for [SimcadeBody].
##
## Works out of the box with default values (backwards-compatible with v1.0 `.tres`
## profiles) and exposes optional modular tuning resources for suspension, handling,
## drift, powertrain, and low-level overrides.

const Overrides = preload("advanced_overrides.gd")
const SuspensionTuning = preload("suspension_tuning.gd")
const HandlingTuning = preload("handling.gd")
const DriftTuning = preload("drift_tuning.gd")
const PowertrainTuning = preload("motor_tuning.gd")

enum DriveType {
	FWD,
	RWD,
	AWD,
}

## Optional display label used by UI/telemetry layers.
@export var display_name: String = "Simcade Vehicle"

@export_group("Core Specs")
## Curb mass in kilograms.
@export_range(650.0, 2600.0, 5.0) var mass_kg: float = 1120.0
## Driven axle layout (FWD, RWD, or AWD).
@export var drive_type: DriveType = DriveType.FWD
## Front-axle torque split for AWD vehicles (0.0 = RWD, 1.0 = FWD).
@export_range(0.0, 1.0, 0.01) var front_split: float = 0.33
## Peak engine power in mechanical horsepower.
@export_range(80.0, 1000.0, 5.0) var power_hp: float = 115.0
## Target top speed in km/h (used to derive aero drag and automatic gear scaling).
@export_range(100.0, 400.0, 1.0) var top_speed_kmh: float = 185.0
## Base tire friction multiplier.
@export_range(0.65, 1.60, 0.01) var grip: float = 1.02
## Handling balance (higher shifts lateral grip bias toward the front axle).
@export_range(0.0, 1.0, 0.01) var balance: float = 0.40
## Post-peak stability and slide retention.
@export_range(0.0, 1.0, 0.01) var stability: float = 0.75
## Turn-in responsiveness and default redline scaling.
@export_range(0.0, 1.0, 0.01) var responsiveness: float = 0.60
## Differential torque bias and drift willingness.
@export_range(0.0, 1.0, 0.01) var drift_ability: float = 0.46
## Aerodynamic downforce in kg-equivalent at 200 km/h.
@export_range(0.0, 350.0, 1.0) var downforce_kg_at_200: float = 12.0

@export_group("Dimensions & Chassis")
## Distance between front and rear axles in metres.
@export_range(2.0, 3.6, 0.01) var wheelbase_m: float = 2.64
## Front axle track width in metres.
@export_range(1.3, 2.2, 0.01) var front_track_m: float = 1.64
## Rear axle track width in metres.
@export_range(1.3, 2.2, 0.01) var rear_track_m: float = 1.64
## Front wheel nominal radius in metres.
@export_range(0.24, 0.46, 0.005) var front_wheel_radius_m: float = 0.34
## Rear wheel nominal radius in metres.
@export_range(0.24, 0.46, 0.005) var rear_wheel_radius_m: float = 0.34
## Static front-axle weight share (0.50 = 50/50, 0.60 = front-heavy).
@export_range(0.35, 0.68, 0.01) var front_weight_distribution: float = 0.50
## Center of gravity height above ground in metres.
@export_range(0.25, 0.65, 0.01) var cg_height_m: float = 0.34
## Overall convex collision hull bounding dimensions (width, height, length) in metres.
@export var hull_size_m: Vector3 = Vector3(1.82, 1.312, 4.40)
## Optional custom principal inertia tensor (pitch, yaw, roll) in kg*m^2.
## Leave at Vector3.ZERO to let Jolt compute inertia from the convex hull.
@export var custom_inertia: Vector3 = Vector3.ZERO

@export_group("Drivetrain & Brakes")
## Engine redline in RPM. Set 0.0 to auto-derive from responsiveness (6500..7900 RPM).
@export_range(0.0, 10000.0, 50.0) var redline_rpm: float = 0.0
## Optional forward gear ratios (1st..Nth). Leave empty for automatic 6-speed scaling.
@export var gear_ratios: PackedFloat32Array = PackedFloat32Array()
## Final drive ratio used when gear_ratios is non-empty.
@export_range(0.0, 6.0, 0.01) var final_drive: float = 0.0
## Maximum front wheel steer angle in degrees.
@export_range(26.0, 50.0, 0.5) var max_steer_lock_deg: float = 40.0
## Peak braking effort multiplier relative to tire friction capacity.
@export_range(0.60, 1.20, 0.01) var brake_strength: float = 0.92
## Front brake force share (0.50..0.75).
@export_range(0.45, 0.78, 0.01) var brake_bias_front: float = 0.62
## Optional explicit aerodynamic drag force coefficient in N/(m/s)^2.
## Leave 0.0 to auto-derive equilibrium drag from power_hp and top_speed_kmh.
@export_range(0.0, 2.5, 0.01) var drag_coefficient: float = 0.0
## If true, softly cuts drive torque past top_speed_kmh in top gear.
@export var limit_top_gear_speed: bool = false

@export_group("Modular Tuning")
## Optional suspension tuning resource (defaults to 5-ray digressive Balanced setup).
@export var suspension: SuspensionTuning
## Optional steering & tire calibration resource.
@export var handling: HandlingTuning
## Optional drift & countersteer rack budget resource.
@export var drift: DriftTuning
## Optional coupled powertrain tuning resource.
@export var powertrain: PowertrainTuning
## Optional low-level tire, steering, and collision guard overrides.
@export var advanced: Overrides

@export_group("Rollover")
## Lateral velocity change threshold (m/s) that triggers a rollover on severe side impacts.
@export_range(12.0, 70.0, 1.0) var rollover_side_delta_mps: float = 30.0
## Minimum speed (km/h) required for a one-sided obstacle to trip the vehicle.
@export_range(50.0, 300.0, 5.0) var rollover_trip_kmh: float = 115.0
## Minimum obstacle slope angle (deg) for one-sided tripping.
@export_range(10.0, 42.0, 1.0) var rollover_trip_deg: float = 18.0
## Downward impact speed (m/s) required for an awkward tilted landing to roll over.
@export_range(2.0, 25.0, 0.5) var rollover_landing_mps: float = 5.5
## Chassis tilt angle (deg) required for an awkward landing to roll over.
@export_range(20.0, 90.0, 1.0) var rollover_landing_deg: float = 42.0


## Returns a duplicate of this profile with all modular tuning sub-resources instantiated
## and configured for the requested [enum SimcadeHandlingTuning.FeelPreset].
func with_feel_preset(preset: HandlingTuning.FeelPreset) -> VehicleProfile:
	var copy := duplicate(true) as VehicleProfile
	if copy.handling == null:
		copy.handling = HandlingTuning.new()
	if copy.drift == null:
		copy.drift = DriftTuning.new()
	if copy.powertrain == null:
		copy.powertrain = PowertrainTuning.new()
	HandlingTuning.apply_preset(preset, copy.handling, copy.drift, copy.powertrain)
	return copy
