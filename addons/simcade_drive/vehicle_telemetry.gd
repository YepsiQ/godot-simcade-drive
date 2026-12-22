class_name VehicleTelemetry
extends RefCounted
## Live read-only telemetry snapshot written each physics step by [SimcadeBody].

const Solver = preload("visual_chassis_solver.gd")

enum Drift {
	GRIP,
	DRIFT_ENTRY,
	DRIFT_HOLD,
	RECOVER,
}


class Wheel:
	## Nominal wheel radius in metres.
	var radius: float = 0.34
	## Hub rest position in local chassis space (static equilibrium).
	var hub: Vector3 = Vector3.ZERO
	## True while the contact probe intersects a drivable surface.
	var grounded: bool = false
	## World-space contact point.
	var point: Vector3 = Vector3.ZERO
	## World-space filtered surface normal.
	var normal: Vector3 = Vector3.ZERO
	## Current suspension compression in metres.
	var compression_m: float = 0.0
	## Spring + damper + anti-roll support force in newtons.
	var support_n: float = 0.0
	## Effective normal tire load in newtons (includes virtual load transfer).
	var load_n: float = 0.0
	## Longitudinal drive force requested at the contact patch in newtons.
	var drive_n: float = 0.0
	## Filtered lateral slip angle in radians.
	var slip_angle: float = 0.0
	## Combined longitudinal slip ratio (dimensionless).
	var slip_ratio: float = 0.0
	## Rolling slip ratio before handbrake lock blending.
	var rolling_slip: float = 0.0
	## Internal flag indicating whether rim spin is coupled to the implicit solver.
	var rim_ready: bool = false
	## Local rear-tire sliding fraction in [0, 1] used for progressive recovery.
	var rear_scrub: float = 0.0
	## Rear lateral grip multiplier (drops during handbrake lock).
	var lateral_grip: float = 1.0
	## Resolved contact-patch force in newtons (x = longitudinal, y = lateral).
	var force_n: Vector2 = Vector2.ZERO
	## Current wheel steer angle in radians (counter-clockwise around +Y).
	var steer_rad: float = 0.0
	## Current wheel rotation angle in radians.
	var spin_rad: float = 0.0
	## Angular spin velocity in rad/s (negative when rolling forward along -Z).
	var spin_rate: float = 0.0
	## Previous tick values for render-frame interpolation.
	var previous_compression: float = 0.0
	var previous_spin: float = 0.0
	var previous_steer: float = 0.0
	## Surface interaction modifiers (neutral on dry asphalt).
	var grip_scale: float = 1.0
	var soil_drag: float = 0.0
	var soil_softness: float = 0.0
	var soil_spin_mps: float = 0.0
	var resistance_n: float = 0.0
	var surface_name: String = "Asphalt"


## Four corners in order: Front-Left (0), Front-Right (1), Rear-Left (2), Rear-Right (3).
var wheels: Array[Wheel] = [Wheel.new(), Wheel.new(), Wheel.new(), Wheel.new()]
## Total linear speed in km/h.
var speed_kmh: float = 0.0
## Signed forward speed along local -Z in m/s.
var forward_mps: float = 0.0
## Signed lateral speed along local +X in m/s.
var side_mps: float = 0.0
## Planar ground speed magnitude in m/s.
var ground_mps: float = 0.0
## Active gear (-1 = Reverse, 1..N = Forward gears).
var gear: int = 1
## Engine speed in RPM.
var rpm: float = 900.0
## Wheel-synchronized engine speed in RPM (useful for audio bridges).
var sync_rpm: float = 900.0
## Normalized engine load in [0.03, 1.0].
var engine_load: float = 0.03
## True while automatic slip/drift gear-hold is active.
var hold_active: bool = false
## True during a standing burnout (throttle + brake at low speed on 2WD).
var burnout: bool = false
## Remaining post-impact torque recovery time in seconds.
var recovery_left: float = 0.0
## Telemetry-only drift state machine.
var drift_state: Drift = Drift.GRIP
## Signed rear axle slip angle in radians.
var rear_slip: float = 0.0
## Smoothed handbrake lock amount in [0.0, 1.0].
var lock_amount: float = 0.0
## Continuous drift / traction-loss intensity in [0.0, 1.0].
var drift_factor: float = 0.0
## Unsigned chassis body slip angle in degrees.
var body_slip_deg: float = 0.0
## True when driven wheels are actively spinning past road speed.
var wheelspin_active: bool = false
## Reserved diagnostic field (always 0.0; no artificial yaw torque is injected).
var yaw_torque_nm: float = 0.0
## Current commanded front steering angle in radians.
var steering: float = 0.0
## True when service brake or handbrake is engaged.
var braking: bool = false
## Built-in lightweight visual chassis spring-damper pose.
var pose: Solver.VisualChassisPose = Solver.VisualChassisPose.new()
