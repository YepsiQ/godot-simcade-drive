class_name VehicleTelemetry
extends RefCounted

const Solver = preload("visual_chassis_solver.gd")
enum Drift { GRIP, DRIFT_ENTRY, DRIFT_HOLD, RECOVER }

class Wheel:
	var hub: Vector3 # Şasi yerelinde, statik denge konumu.
	var grounded: bool = false
	var point: Vector3
	var normal: Vector3
	var compression_m: float = 0.0
	var support_n: float = 0.0
	var load_n: float = 0.0
	var drive_n: float = 0.0
	var slip_angle: float = 0.0
	var slip_ratio: float = 0.0
	var rolling_slip: float = 0.0
	var lateral_grip: float = 1.0
	var force_n: Vector2 # Boyuna, yanal
	var steer_rad: float = 0.0
	var spin_rad: float = 0.0
	var spin_rate: float = 0.0
	var previous_compression: float = 0.0
	var previous_spin: float = 0.0
	var previous_steer: float = 0.0

# Ön sol, ön sağ, arka sol, arka sağ.
var wheels: Array[Wheel] = [Wheel.new(), Wheel.new(), Wheel.new(), Wheel.new()]
var speed_kmh: float = 0.0
var forward_mps: float = 0.0
var gear: int = 1
var rpm: float = 900.0
var recovery_left: float = 0.0
var drift_state: Drift = Drift.GRIP
var rear_slip: float = 0.0
var lock_amount: float = 0.0
var yaw_torque_nm: float = 0.0
var steering: float = 0.0
var braking: bool = false
var pose: Solver.VisualChassisPose = Solver.VisualChassisPose.new()
