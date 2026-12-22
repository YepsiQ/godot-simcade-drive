extends Node3D
## Original procedural 3D showcase vehicle meshes for the SimcadeDrive demo.
##
## Adapts proportions, livery, spoiler/wing trim, and wheel radii directly to the
## active [VehicleProfile] and drives secondary sprung motion via [SimcadeBodyMotion].

const Geometry = preload("geometry.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const BodyMotion = preload("res://addons/simcade_drive/presentation/simcade_body_motion.gd")

const LIVERIES := [
	{ # FWD Compact Hatch
		"paint": Color("1e78e8"),
		"accent": Color("f4f6f9"),
		"wheel": Color("c5cfd8"),
		"caliper": Color("e63946"),
		"style": "hatch",
	},
	{ # RWD Sport Coupe
		"paint": Color("f46a16"),
		"accent": Color("1e2329"),
		"wheel": Color("47505a"),
		"caliper": Color("ffb703"),
		"style": "coupe",
	},
	{ # AWD Grand GT
		"paint": Color("0d9468"),
		"accent": Color("f5c451"),
		"wheel": Color("b89648"),
		"caliper": Color("ff5c1c"),
		"style": "gt",
	},
]

const TRIM_COLOR := Color("1c2127")
const LIP_COLOR := Color("343b43")
const BRAKE_OFF := Color("660b16")
const BRAKE_ON := Color("ff2425")
const REV_OFF := Color("888d92")
const REV_ON := Color("ffffff")

var motion := BodyMotion.new()

var _shell: Node3D
var _wheels: Array[Node3D] = []
var _brake_lights: StandardMaterial3D
var _reverse_lights: StandardMaterial3D
var _braking: bool = false
var _reversing: bool = false
var _prev_vel: Vector3 = Vector3.ZERO
var _stroke: Vector4 = Vector4.ZERO
var _fresh: bool = true


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func rebuild_for_profile(profile: Drive.Profile) -> void:
	for child: Node in get_children():
		child.queue_free()
	_wheels.clear()
	_braking = false
	_reversing = false
	_prev_vel = Vector3.ZERO
	_stroke = Vector4.ZERO
	_fresh = true

	var livery: Dictionary = LIVERIES[clampi(int(profile.drive_type), 0, LIVERIES.size() - 1)]
	var wb := profile.wheelbase_m
	var half_w := profile.hull_size_m.x * 0.5
	var half_l := profile.hull_size_m.z * 0.5
	var front_r := profile.front_wheel_radius_m
	var rear_r := profile.rear_wheel_radius_m
	var front_hz := profile.suspension.front_frequency_hz if profile.suspension != null else 1.80
	motion.configure_from_dimensions(wb, maxf(profile.front_track_m, profile.rear_track_m), profile.mass_kg, front_hz)
	motion.reset()

	var paint_mat := Geometry.car_paint(livery.paint)
	var accent_mat := Geometry.car_paint(livery.accent)
	var trim_mat := Geometry.material(TRIM_COLOR, 0.62, 0.1)
	var lip_mat := Geometry.material(LIP_COLOR, 0.42, 0.25)
	var glass_mat := Geometry.glass_material()
	_brake_lights = Geometry.material(BRAKE_OFF, 0.25)
	_brake_lights.emission = Color("ff1814")
	_brake_lights.emission_energy_multiplier = 3.2
	_reverse_lights = Geometry.material(REV_OFF, 0.30)
	_reverse_lights.emission = Color("eef7ff")
	_reverse_lights.emission_energy_multiplier = 2.4

	_shell = Node3D.new()
	_shell.name = "SprungBody"
	add_child(_shell)

	_build_body(wb, half_w, half_l, livery.paint, livery.accent, livery.style, paint_mat, accent_mat, trim_mat, lip_mat)
	_build_cabin(half_w, half_l, livery.style, paint_mat, accent_mat, trim_mat, glass_mat)
	_build_lights(half_w, half_l, trim_mat, lip_mat)

	for i: int in 4:
		var side := -1.0 if i % 2 == 0 else 1.0
		var r := front_r if i < 2 else rear_r
		_wheels.append(_build_wheel(side, r, livery.wheel, livery.caliper, trim_mat))


func reset_visuals() -> void:
	motion.reset()
	_prev_vel = Vector3.ZERO
	_stroke = Vector4.ZERO
	_fresh = true


func sync(car: Drive, frame: Transform3D, dt: float) -> void:
	if _shell == null or _wheels.size() != 4:
		return
	global_transform = frame
	var t := Engine.get_physics_interpolation_fraction()
	var data := car.telemetry
	var vel := car.linear_velocity
	var accel := Vector3.ZERO if _fresh or dt <= 0.0 else frame.basis.transposed() * (vel - _prev_vel) / dt
	_prev_vel = vel

	var contacts := 0
	for i: int in 4:
		var w := data.wheels[i]
		var compression := lerpf(w.previous_compression, w.compression_m, t)
		var droop := car.get_suspension_droop(i < 2)
		var travel := compression - droop
		if w.grounded:
			contacts += 1
		_stroke[i] = travel if w.grounded else move_toward(_stroke[i], travel, 3.5 * dt)
		_wheels[i].position = w.hub + Vector3.UP * travel
		_wheels[i].rotation = Vector3(
			lerp_angle(w.previous_spin, w.spin_rad, t),
			lerpf(w.previous_steer, w.steer_rad, t),
			0.0,
		)

	var body_pose := motion.step(dt, accel, _stroke, data.steering, data.braking, contacts)
	var impact_pose := data.pose.previous.lerp(data.pose.values(), t)
	_shell.rotation = Vector3(body_pose.x, 0.0, body_pose.y)
	_shell.position.y = body_pose.z + impact_pose.w * 0.65

	if _braking != data.braking:
		_braking = data.braking
		_brake_lights.albedo_color = BRAKE_ON if _braking else BRAKE_OFF
		_brake_lights.emission_enabled = _braking

	var rev_now := data.gear < 0
	if _reversing != rev_now:
		_reversing = rev_now
		_reverse_lights.albedo_color = REV_ON if _reversing else REV_OFF
		_reverse_lights.emission_enabled = _reversing

	_fresh = false


func _section(z: float, wb: float, half_w: float, half_l: float, style: String) -> Array[Vector3]:
	var distance := absf(absf(z) - wb * 0.5)
	var arch_r := 0.44
	var arch := sqrt(maxf(0.0, arch_r * arch_r - distance * distance)) - 0.025
	var sill := arch if distance <= arch_r else -0.145
	var flare := 0.060 if style == "gt" else 0.042
	var width := half_w + flare * maxf(0.0, 1.0 - distance) - 0.36 * maxf(absf(z) - (half_l - 0.24), 0.0)
	var nose_drop := 0.22 if style != "hatch" else 0.16
	var belt := 0.52 + 0.024 * z - nose_drop * maxf(-z - (half_l - 0.58), 0.0)
	return [
		Vector3(width, sill, z),
		Vector3(width, sill + 0.032, z),
		Vector3(width - 0.018, belt - 0.055, z),
		Vector3(width - 0.105, belt, z),
		Vector3(0.45, belt, z),
		Vector3(-0.45, belt, z),
		Vector3(-width + 0.105, belt, z),
		Vector3(-width + 0.018, belt - 0.055, z),
		Vector3(-width, sill + 0.032, z),
		Vector3(-width, sill, z),
	]


func _build_body(
	wb: float,
	half_w: float,
	half_l: float,
	paint_col: Color,
	accent_col: Color,
	style: String,
	paint_mat: Material,
	accent_mat: Material,
	trim_mat: Material,
	lip_mat: Material,
) -> void:
	var shell := Geometry.new()
	var stations: Array[float] = [-half_l, -half_l + 0.24]
	for axle: float in [-1.0, 1.0]:
		var center := axle * wb * 0.5
		stations.append(center - 0.45)
		for i: int in 13:
			stations.append(center - 0.44 * cos(PI * i / 12.0))
		stations.append(center + 0.45)
	stations.append_array([half_l - 0.24, half_l])
	stations.sort()

	var previous := _section(stations[0], wb, half_w, half_l, style)
	for i: int in range(1, stations.size()):
		if absf(stations[i] - stations[i - 1]) < 0.005:
			continue
		var current := _section(stations[i], wb, half_w, half_l, style)
		for j: int in 9:
			var color := TRIM_COLOR if j in [0, 8] else (accent_col if j == 4 else paint_col)
			if j == 7:
				shell.quad(previous[8], previous[7], current[7], current[8], color, true, 0.22)
			else:
				shell.quad(previous[j], previous[j + 1], current[j + 1], current[j], color, false, 0.22 if j == 1 else 0.0)
		previous = current

	for z_end: float in [-half_l, half_l]:
		var face := _section(z_end, wb, half_w, half_l, style)
		for j: int in 3:
			shell.quad(face[j], face[j + 1], face[8 - j], face[9 - j], paint_col, z_end < 0.0)

	var body_mesh := shell.finish(_shell, "Shell")
	var mat := body_mesh.material_override as StandardMaterial3D
	mat.metallic = 0.28
	mat.roughness = 0.26
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.80
	mat.clearcoat_roughness = 0.14

	# Underbody floor, chassis core, side skirts & aero trim
	Geometry.box(_shell, Vector3(0.0, 0.11, 0.0), Vector3(half_w * 1.48, 0.48, half_l * 1.88), trim_mat)
	Geometry.box(_shell, Vector3(0.0, -0.12, 0.0), Vector3(half_w * 1.94, 0.085, wb - 0.92), trim_mat)
	# Front splitter
	var splitter_ext := 0.18 if style == "gt" else 0.12
	Geometry.box(_shell, Vector3(0.0, -0.135, -half_l - splitter_ext * 0.2), Vector3(half_w * 1.92, 0.036, splitter_ext), lip_mat)
	# Rear diffuser
	Geometry.box(_shell, Vector3(0.0, -0.055, half_l - 0.02), Vector3(half_w * 1.72, 0.18, 0.11), trim_mat)
	for fin: float in [-0.52, -0.18, 0.18, 0.52]:
		Geometry.box(_shell, Vector3(fin * half_w, -0.075, half_l + 0.04), Vector3(0.028, 0.13, 0.07), lip_mat)

	# Rear spoiler / GT wing tailored per vehicle class
	if style == "hatch":
		Geometry.box(_shell, Vector3(0.0, 1.03, half_l - 0.42), Vector3(half_w * 1.42, 0.05, 0.24), accent_mat)
	elif style == "coupe":
		Geometry.box(_shell, Vector3(0.0, 0.62, half_l - 0.08), Vector3(half_w * 1.80, 0.048, 0.21), accent_mat)
	else:
		# Tall GT wing on dual uprights
		for side: float in [-1.0, 1.0]:
			Geometry.box(_shell, Vector3(side * 0.52, 0.78, half_l - 0.14), Vector3(0.045, 0.36, 0.16), trim_mat)
			Geometry.box(_shell, Vector3(side * (half_w * 0.94), 0.96, half_l - 0.12), Vector3(0.032, 0.18, 0.34), paint_mat)
		Geometry.box(_shell, Vector3(0.0, 0.95, half_l - 0.12), Vector3(half_w * 1.88, 0.042, 0.28), accent_mat)


func _build_cabin(
	half_w: float,
	half_l: float,
	style: String,
	paint_mat: Material,
	accent_mat: Material,
	trim_mat: Material,
	glass_mat: Material,
) -> void:
	var roof_h := 1.05 if style == "hatch" else 0.98
	var top_w := half_w * 0.72
	var base_w := half_w * 0.87
	var z_front_base := -half_l * 0.52
	var z_front_top := -half_l * 0.18
	var z_rear_top := half_l * (0.64 if style == "hatch" else 0.32)
	var z_rear_base := half_l * (0.86 if style == "hatch" else 0.76)

	var cabin := Geometry.new()
	for side: float in [-1.0, 1.0]:
		var a := Vector3(base_w * side, 0.50, z_front_base)
		var b := Vector3(top_w * side, roof_h, z_front_top)
		var c := Vector3(top_w * side, roof_h, z_rear_top)
		var d := Vector3(base_w * side, 0.56, z_rear_base)
		var bottom := [0.0, 0.06, 0.52, 0.57, 0.86, 1.0]
		var top := [0.0, 0.08, 0.58, 0.66, 0.94, 1.0]
		for j: int in 5:
			var is_glass := j == 1 or j == 3
			var col := Color("203040") if is_glass else TRIM_COLOR
			cabin.quad(
				a.lerp(d, bottom[j]),
				b.lerp(c, top[j]),
				b.lerp(c, top[j + 1]),
				a.lerp(d, bottom[j + 1]),
				col,
				side < 0.0,
				0.35 if is_glass else 0.0,
			)
		# Side mirrors
		Geometry.box(_shell, Vector3(side * (half_w + 0.05), 0.58, z_front_base + 0.28), Vector3(0.21, 0.09, 0.14), trim_mat)
		Geometry.box(_shell, Vector3(side * (half_w + 0.06), 0.61, z_front_base + 0.28), Vector3(0.20, 0.052, 0.13), paint_mat)
	cabin.quad(
		Vector3(-base_w, 0.50, z_front_base),
		Vector3(-top_w, roof_h, z_front_top),
		Vector3(top_w, roof_h, z_front_top),
		Vector3(base_w, 0.50, z_front_base),
		Color("203040"),
		false,
		0.25,
	)
	cabin.quad(
		Vector3(base_w, 0.56, z_rear_base),
		Vector3(top_w, roof_h, z_rear_top),
		Vector3(-top_w, roof_h, z_rear_top),
		Vector3(-base_w, 0.56, z_rear_base),
		Color("203040"),
		false,
		0.30,
	)
	cabin.finish(_shell, "CabinGlass", glass_mat)

	var roof_len := z_rear_top - z_front_top + 0.06
	var roof_z := (z_front_top + z_rear_top) * 0.5
	Geometry.box(_shell, Vector3(0.0, roof_h, roof_z), Vector3(top_w * 2.02, 0.044, roof_len), paint_mat)
	Geometry.box(_shell, Vector3(0.0, roof_h + 0.025, roof_z), Vector3(0.32, 0.008, roof_len - 0.04), accent_mat)


func _build_lights(half_w: float, half_l: float, trim_mat: Material, lip_mat: Material) -> void:
	var headlight := Geometry.material(Color("f3fbff"), 0.12)
	headlight.emission_enabled = true
	headlight.emission = Color("e8f6ff")
	headlight.emission_energy_multiplier = 2.6

	# Front grille & rear light bar backing
	Geometry.box(_shell, Vector3(0.0, 0.06, -half_l - 0.01), Vector3(half_w * 1.56, 0.21, 0.04), trim_mat)
	Geometry.box(_shell, Vector3(0.0, 0.35, half_l + 0.005), Vector3(half_w * 1.72, 0.18, 0.045), trim_mat)
	# Center high-mount brake lamp
	Geometry.box(_shell, Vector3(0.0, 0.58, half_l * 0.76), Vector3(0.56, 0.036, 0.06), _brake_lights)

	for side: float in [-1.0, 1.0]:
		Geometry.box(_shell, Vector3(side * half_w * 0.62, 0.24, -half_l - 0.015), Vector3(0.46, 0.11, 0.045), trim_mat)
		Geometry.box(_shell, Vector3(side * half_w * 0.62, 0.25, -half_l - 0.042), Vector3(0.38, 0.044, 0.022), headlight)
		Geometry.box(_shell, Vector3(side * half_w * 0.56, 0.37, half_l + 0.032), Vector3(0.50, 0.064, 0.022), _brake_lights)
		Geometry.box(_shell, Vector3(side * half_w * 0.22, 0.34, half_l + 0.032), Vector3(0.14, 0.042, 0.020), _reverse_lights)
		Geometry.box(_shell, Vector3(side * half_w * 0.62, -0.05, half_l + 0.05), Vector3(0.18, 0.065, 0.03), lip_mat)


func _build_wheel(side: float, radius: float, rim_col: Color, caliper_col: Color, trim_mat: Material) -> Node3D:
	var wheel := Node3D.new()
	add_child(wheel)
	var tire_mat := Geometry.material(Color("161a1f"), 0.84)
	var rim_mat := Geometry.material(rim_col, 0.26, 0.72)
	var caliper_mat := Geometry.material(caliper_col, 0.35, 0.2)
	var width := 0.255
	_disc(wheel, radius, width, 0.0, tire_mat)
	_disc(wheel, radius * 0.88, width + 0.004, 0.0, trim_mat)
	_disc(wheel, radius * 0.68, 0.016, side * (width * 0.49), rim_mat)
	_disc(wheel, radius * 0.60, 0.018, side * (width * 0.50), trim_mat)
	for i: int in 5:
		var angle := TAU * i / 5.0
		var at := Vector3(side * (width * 0.54), radius * 0.33 * cos(angle), radius * 0.33 * sin(angle))
		Geometry.box(wheel, at, Vector3(0.018, radius * 0.58, 0.046), rim_mat).rotation.x = angle
	_disc(wheel, radius * 0.17, 0.026, side * (width * 0.56), trim_mat)
	# Visible brake caliper tint inside the rim
	Geometry.box(wheel, Vector3(side * (width * 0.44), 0.0, -radius * 0.38), Vector3(0.036, 0.11, 0.065), caliper_mat)
	return wheel


func _disc(wheel: Node3D, radius: float, width: float, offset: float, paint: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = width
	mesh.radial_segments = 28
	Geometry.part(wheel, mesh, Vector3(offset, 0.0, 0.0), paint).rotation.z = PI * 0.5
