class_name AdvancedOverrides
extends Resource

@export_range(7, 11, 0.1) var peak_slip_deg: float = 9.0
@export_range(0.75, 0.88, 0.01) var slide_ratio: float = 0.82
@export_range(4, 24, 0.1) var falloff_width_deg: float = 12.0
@export_range(1, 6, 0.1) var torque_bias_ratio: float = 2.4

@export_group("Steering")
@export_range(0.0, 1.0, 0.01) var drift_assist: float = 0.38
@export_range(1.0, 1.4, 0.01) var high_speed_response: float = 1.14

@export_group("Collision")
@export_range(0.0, 1.0, 0.01) var wall_friction: float = 0.54
@export_range(0.0, 0.2, 0.01) var scrape_restitution: float = 0.07
@export_range(0.3, 0.5, 0.01) var oblique_loss: float = 0.40
@export_range(0.0, 0.08, 0.001) var frontal_restitution: float = 0.012
@export_range(0.1, 1.0, 0.01) var damping_seconds: float = 0.45
@export_range(2.0, 4.0, 0.1) var max_impact_yaw: float = 3.0
@export_range(0.0, 2.0, 0.05) var impact_jolt: float = 1.0
@export_range(0.0, 4.0, 0.1) var recovery_seconds: float = 2.0
@export_range(0.0, 0.6, 0.01) var recovery_gain: float = 0.28
