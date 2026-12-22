extends Resource

# XYZ = grip multiplier, extra rolling resistance, yielding under torque.
# XYZW = absorption, surface film, rut depth scale, rim height scale.
@export_range(25, 150, 1) var depth_pct := 125
@export_range(0, 200, 1) var drag_pct := 25
@export_range(0, 150, 1) var fx_pct := 150
@export_range(0.0, 2.0) var spray_gain := 1.16
@export_enum("Kuru", "Hafif çamur", "Derin çamur") var initial_surface := 1
@export var dry_physics := Vector3(0.85, 0.012, 0.055)
@export var damp_physics := Vector3(0.675, 0.038, 0.55)
@export var mud_physics := Vector3(0.505, 0.064, 1.0)
@export var dry_soil := Vector4(0.03, 0.00, 0.30, 0.19)
@export var damp_soil := Vector4(0.79, 0.48, 0.98, 0.66)
@export var wet_soil := Vector4(1.00, 0.83, 1.82, 1.08)

func physics(index: int) -> Vector3:
	return dry_physics if index == 0 else (damp_physics if index == 1 else mud_physics)

func appearance(index: int) -> Vector4:
	return dry_soil if index == 0 else (damp_soil if index == 1 else wet_soil)

func valid() -> bool:
	if initial_surface < 0 or initial_surface > 2 or not is_finite(spray_gain):
		return false
	for i in 3:
		var f := physics(i)
		var s := appearance(i)
		if not f.is_finite() or not s.is_finite() or f.x <= 0.0 or f.y < 0.0 or f.z < 0.0:
			return false
		if s.x < 0.0 or s.y < 0.0 or s.z < 0.0 or s.w < 0.0:
			return false
	return true
