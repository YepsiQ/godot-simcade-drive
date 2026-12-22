class_name SimcadeSurfaceSampler
extends RefCounted
## Lightweight world-space zone registry for multi-surface driving.
##
## Register world XZ rectangles with [SimcadeSurface] presets and bind
## `car.surface_response = sampler.apply_to_wheel`.

const Surface = preload("simcade_surface.gd")
const Telemetry = preload("../vehicle_telemetry.gd")


class Zone:
	var rect: Rect2
	var surface: Surface
	var priority: int

	func _init(p_rect: Rect2, p_surface: Surface, p_priority: int = 0) -> void:
		rect = p_rect
		surface = p_surface
		priority = p_priority


## Fallback surface returned outside registered zones.
var default_surface: Surface = Surface.asphalt()
var _zones: Array[Zone] = []


## Registers an axis-aligned XZ zone (`Rect2(min_x, min_z, size_x, size_z)`).
## Higher priority overrides overlapping lower-priority zones.
func add_zone(xz_rect: Rect2, surface: Surface, priority: int = 0) -> void:
	_zones.append(Zone.new(xz_rect, surface, priority))
	_zones.sort_custom(func(a: Zone, b: Zone) -> bool: return a.priority > b.priority)


func clear() -> void:
	_zones.clear()


## Resolves the active [SimcadeSurface] at world position [param world_pos].
func sample_at(world_pos: Vector3) -> Surface:
	var p := Vector2(world_pos.x, world_pos.z)
	for zone: Zone in _zones:
		if zone.rect.has_point(p):
			return zone.surface
	return default_surface


## Callback designed to bind directly to [member SimcadeBody.surface_response].
func apply_to_wheel(wheel: Telemetry.Wheel) -> void:
	sample_at(wheel.point).apply_to_wheel(wheel)
