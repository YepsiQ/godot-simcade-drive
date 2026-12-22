extends "res://addons/simcade_drive/vehicle_telemetry.gd"

const Source = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
# Four hub samples, FL FR RL RR. All world distances and speeds are in SI.
# This buffer is owned by the vehicle adapter and reused across ticks.
var chassis := Transform3D.IDENTITY
var velocity := Vector3.ZERO
var angular_velocity := Vector3.ZERO
var radii := Vector4.ONE * 0.34

func set_motion(transform: Transform3D, linear: Vector3, angular: Vector3) -> void:
	chassis = transform
	velocity = linear
	angular_velocity = angular
	speed_kmh = linear.length() * 3.6
	forward_mps = linear.dot(-transform.basis.z)

func set_wheel(i: int, touching: bool, location: Vector3, up: Vector3, load_newtons: float,
		drive_newtons: float, steering_rad: float, angle_rad: float, radians_sec: float,
		longitudinal_slip: float, lateral_rad: float) -> void:
	var w := wheels[i]
	w.grounded = touching
	w.point = location
	w.normal = up
	w.load_n = load_newtons
	w.drive_n = drive_newtons
	w.steer_rad = steering_rad
	w.spin_rad = angle_rad
	w.spin_rate = radians_sec
	w.slip_ratio = longitudinal_slip
	w.slip_angle = lateral_rad

func from_simcade(body: RigidBody3D, data: Source) -> void:
	set_motion(body.global_transform, body.linear_velocity, body.angular_velocity)
	for i in 4:
		var w := data.wheels[i]
		set_wheel(i, w.grounded, w.point, w.normal, w.load_n, w.drive_n,
				w.steer_rad, w.spin_rad, w.spin_rate, w.slip_ratio, w.slip_angle)

func valid_motion() -> bool:
	return wheels.size() == 4 and chassis.is_finite() and velocity.is_finite() and angular_velocity.is_finite() and radii.is_finite() and radii[radii.min_axis_index()] > 0.01

func usable(i: int) -> bool:
	var w := wheels[i]
	return w.grounded and w.load_n > 1.0 and w.point.is_finite() and w.normal.is_finite() and w.normal.length_squared() > 0.01 and Vector4(w.load_n, w.drive_n, w.steer_rad, w.spin_rad).is_finite() and Vector3(w.spin_rate, w.slip_ratio, w.slip_angle).is_finite()
