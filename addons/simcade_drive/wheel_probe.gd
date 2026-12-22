class_name WheelProbe
extends ShapeCast3D
## Single sphere-cast ground probe used in [enum SimcadeSuspensionTuning.ContactMode.SPHERE].

const Telemetry = preload("vehicle_telemetry.gd")
const MIN_UP_DOT := 0.70710678 # cos(45 deg)


func _init(hub: Vector3, radius: float, sag: float, travel: float) -> void:
	var sphere := SphereShape3D.new()
	sphere.radius = radius * 0.85
	shape = sphere
	# Align the smaller probe sphere bottom with the nominal tire contact patch.
	position = hub + Vector3.UP * (travel - sag - (radius - sphere.radius))
	target_position = Vector3.DOWN * travel
	enabled = false # Queried explicitly once per physics tick.
	exclude_parent = true
	collision_mask = 1


func sample(wheel: Telemetry.Wheel, up: Vector3, max_compression: float) -> void:
	wheel.previous_compression = wheel.compression_m
	wheel.grounded = false
	wheel.normal = Vector3.ZERO
	wheel.point = Vector3.ZERO
	wheel.compression_m = 0.0
	wheel.support_n = 0.0
	force_shapecast_update()
	for i: int in get_collision_count():
		var normal := get_collision_normal(i)
		var alignment := normal.dot(up)
		if alignment < MIN_UP_DOT:
			continue
		var point := get_collision_point(i)
		# Project onto the contact plane to eliminate fractional sweep jitter.
		var gap := (global_position - point).dot(normal) - (shape as SphereShape3D).radius
		wheel.compression_m = clampf(-target_position.y - gap / alignment, 0.0, max_compression)
		wheel.grounded = true
		wheel.point = point
		wheel.normal = normal
		return
