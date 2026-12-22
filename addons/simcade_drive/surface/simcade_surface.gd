class_name SimcadeSurface
extends Resource
## Describes tire-surface interaction parameters applied per wheel via
## [member SimcadeBody.surface_response].

const Telemetry = preload("../vehicle_telemetry.gd")

## Human-readable surface name exposed in wheel telemetry.
@export var surface_name: String = "Dry Asphalt"
## Tire peak grip multiplier relative to dry asphalt (1.0 = dry asphalt).
@export_range(0.15, 1.35, 0.01) var grip_scale: float = 1.0
## Yielding-surface rolling resistance coefficient (0.0 = paved road, ~0.04..0.16 = gravel/mud).
@export_range(0.0, 0.30, 0.005) var rolling_drag: float = 0.0
## Softness factor controlling extra wheelspin past peak traction on loose ground (0.0..1.0).
@export_range(0.0, 1.0, 0.01) var softness: float = 0.0
## Optional UI/debug tint color.
@export var accent_color: Color = Color("5cedbc")


## Writes this surface's physical parameters onto a single grounded wheel.
func apply_to_wheel(wheel: Telemetry.Wheel) -> void:
	wheel.grip_scale = grip_scale
	wheel.soil_drag = rolling_drag
	wheel.soil_softness = softness
	wheel.surface_name = surface_name


static func asphalt() -> SimcadeSurface:
	var s: SimcadeSurface = new()
	s.surface_name = "Dry Asphalt"
	s.grip_scale = 1.00
	s.rolling_drag = 0.0
	s.softness = 0.0
	s.accent_color = Color("5cedbc")
	return s


static func wet_asphalt() -> SimcadeSurface:
	var s: SimcadeSurface = new()
	s.surface_name = "Wet Asphalt"
	s.grip_scale = 0.76
	s.rolling_drag = 0.008
	s.softness = 0.14
	s.accent_color = Color("58b4ff")
	return s


static func gravel() -> SimcadeSurface:
	var s: SimcadeSurface = new()
	s.surface_name = "Gravel / Dirt"
	s.grip_scale = 0.72
	s.rolling_drag = 0.045
	s.softness = 0.42
	s.accent_color = Color("d7a05b")
	return s


static func mud() -> SimcadeSurface:
	var s: SimcadeSurface = new()
	s.surface_name = "Deep Mud"
	s.grip_scale = 0.54
	s.rolling_drag = 0.125
	s.softness = 0.78
	s.accent_color = Color("9c6a43")
	return s


static func ice() -> SimcadeSurface:
	var s: SimcadeSurface = new()
	s.surface_name = "Low-Grip Ice"
	s.grip_scale = 0.36
	s.rolling_drag = 0.005
	s.softness = 0.30
	s.accent_color = Color("9ce8ff")
	return s
