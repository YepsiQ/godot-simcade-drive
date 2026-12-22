extends Node3D
## Example: Binding custom multi-surface zones and custom per-wheel terrain callbacks
## to SimcadeBody without modifying any addon files.

const SimBody = preload("res://addons/simcade_drive/simcade_body.gd")
const Surface = preload("res://addons/simcade_drive/surface/simcade_surface.gd")
const SurfaceSampler = preload("res://addons/simcade_drive/surface/simcade_surface_sampler.gd")

var sampler := SurfaceSampler.new()


func bind_surfaces_to_vehicle(car: SimBody) -> void:
	# Built-in presets
	sampler.add_zone(Rect2(-15.0, -100.0, 30.0, 60.0), Surface.wet_asphalt(), 10)
	sampler.add_zone(Rect2(-15.0, -160.0, 30.0, 60.0), Surface.gravel(), 10)

	# Custom surface preset (e.g., sandy desert shoulder)
	var sand := Surface.new()
	sand.surface_name = "Loose Sand"
	sand.grip_scale = 0.62
	sand.rolling_drag = 0.085
	sand.softness = 0.65
	sampler.add_zone(Rect2(15.0, -160.0, 40.0, 120.0), sand, 5)

	# Bind the sampler directly to SimcadeBody.surface_response
	car.surface_response = sampler.apply_to_wheel
