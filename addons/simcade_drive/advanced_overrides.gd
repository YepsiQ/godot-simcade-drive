class_name AdvancedOverrides
extends Resource
## Optional low-level tire, steering, and collision overrides for [VehicleProfile].

## Peak tire slip angle in degrees (used when handling tuning is disabled or as baseline).
@export_range(5.0, 12.0, 0.1) var peak_slip_deg: float = 7.0
## Lateral friction ellipse scaling multiplier while rolling.
@export_range(1.0, 1.6, 0.01) var lateral_scale: float = 1.38
## Post-peak sliding friction ratio relative to peak grip.
@export_range(0.70, 0.95, 0.01) var slide_ratio: float = 0.88
## Slip-angle falloff width past peak in degrees.
@export_range(4.0, 26.0, 0.1) var falloff_width_deg: float = 17.0
## Axle differential torque bias ratio (1.0 = open, higher = stronger locking).
@export_range(1.0, 6.0, 0.1) var torque_bias_ratio: float = 2.76

@export_group("Steering")
## Free-steering caster alignment assist when calibrated handling is disabled.
@export_range(0.0, 1.0, 0.01) var drift_assist: float = 0.24
## High-speed front tire response scaling.
@export_range(1.0, 1.4, 0.01) var high_speed_response: float = 1.14

@export_group("Collision")
## Tangential friction during glancing wall scrapes.
@export_range(0.0, 1.0, 0.01) var wall_friction: float = 0.54
## Restitution during glancing wall scrapes (< 22 deg).
@export_range(0.0, 0.2, 0.01) var scrape_restitution: float = 0.07
## Base planar speed loss fraction on oblique barrier impacts (22..58 deg).
@export_range(0.3, 0.5, 0.01) var oblique_loss: float = 0.40
## Restitution on near head-on barrier impacts (> 58 deg).
@export_range(0.0, 0.08, 0.001) var frontal_restitution: float = 0.012
## Post-impact angular stabilization window in seconds.
@export_range(0.1, 1.0, 0.01) var damping_seconds: float = 0.45
## Maximum yaw rate allowed during post-impact stabilization (rad/s).
@export_range(2.0, 4.0, 0.1) var max_impact_yaw: float = 3.0
## Visual chassis jolt multiplier on impact.
@export_range(0.0, 2.0, 0.05) var impact_jolt: float = 1.0
## Post-impact low-RPM torque recovery window in seconds.
@export_range(0.0, 4.0, 0.1) var recovery_seconds: float = 2.0
## Maximum low-RPM torque recovery multiplier after a hard impact.
@export_range(0.0, 0.6, 0.01) var recovery_gain: float = 0.28
