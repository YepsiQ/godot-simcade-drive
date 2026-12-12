extends Node3D

const Geometry = preload("geometry.gd")
const Drive = preload("res://addons/simcade_drive/simcade_body.gd")
const Spring = Drive.Suspension
const PAINT := Color("ff8210")
const GLASS := Color("465e70")
const TRIM := Color("20252b")
const LIP := Color("393f46")
const OFF := Color("680a16")
const ON := Color("ff2425")

var _shell := Node3D.new()
var _wheels: Array[Node3D] = []
var _trim := Geometry.material(TRIM)
var _paint := Geometry.material(PAINT)
var _brake_lights := Geometry.material(OFF)
var _braking: bool = false

func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_shell.name = "SprungBody"
	add_child(_shell)
	_body()
	_cabin()
	_lights()
	for i: int in 4:
		_wheels.append(_wheel(-1.0 if i % 2 == 0 else 1.0))

func sync(car: Drive, frame: Transform3D) -> void:
	global_transform = frame
	var t := Engine.get_physics_interpolation_fraction()
	var data := car.telemetry
	var pose := data.pose.previous.lerp(data.pose.values(), t)
	_shell.rotation = Vector3(pose.x, 0.0, pose.y)
	_shell.position.y = pose.z + pose.w
	for i: int in 4:
		var wheel := data.wheels[i]
		var compression := lerpf(wheel.previous_compression, wheel.compression_m, t)
		_wheels[i].position = wheel.hub + Vector3.UP * (compression - Spring.SAG)
		_wheels[i].rotation = Vector3(lerp_angle(wheel.previous_spin, wheel.spin_rad, t),
			lerpf(wheel.previous_steer, wheel.steer_rad, t), 0)
	if _braking != data.braking:
		_braking = data.braking
		_brake_lights.albedo_color = ON if _braking else OFF
		_brake_lights.emission_enabled = _braking

func _section(z: float) -> Array[Vector3]:
	var distance := absf(absf(z) - Spring.WHEELBASE * 0.5)
	var arch := sqrt(maxf(0.0, 0.45 * 0.45 - distance * distance)) - 0.025
	var sill := arch if distance <= 0.45 else -0.145
	var width := 0.90 + 0.045 * maxf(0.0, 1.0 - distance) - 0.40 * maxf(absf(z) - 1.88, 0.0)
	var belt := 0.54 + 0.022 * z - 0.21 * maxf(-z - 1.55, 0.0)
	return [Vector3(width, sill, z), Vector3(width, sill + 0.032, z),
		Vector3(width - 0.015, belt - 0.055, z), Vector3(width - 0.102, belt, z),
		Vector3(0.46, belt, z), Vector3(0.30, belt, z),
		Vector3(-width + 0.102, belt, z), Vector3(-width + 0.015, belt - 0.055, z),
		Vector3(-width, sill + 0.032, z), Vector3(-width, sill, z)]

func _body() -> void:
	var shell := Geometry.new()
	var stations: Array[float] = [-2.12, -1.88]
	for axle: float in [-1.0, 1.0]:
		var center := axle * Spring.WHEELBASE * 0.5
		stations.append(center - 0.46)
		for i: int in 15:
			stations.append(center - 0.45 * cos(PI * i / 14.0))
		stations.append(center + 0.46)
	stations.append_array([1.88, 2.10])
	var previous := _section(stations[0])
	for i: int in range(1, stations.size()):
		var current := _section(stations[i])
		for j: int in 9:
			var color := TRIM if j in [0, 4, 8] else PAINT
			if j == 7:
				shell.quad(previous[8], previous[7], current[7], current[8], color, true, 0.23)
			else:
				shell.quad(previous[j], previous[j + 1], current[j + 1], current[j], color, false, 0.23 if j == 1 else 0.0)
		previous = current
	for z: float in [-2.12, 2.10]:
		var face := _section(z)
		for j: int in 3:
			shell.quad(face[j], face[j + 1], face[8 - j], face[9 - j], PAINT, z < 0.0)
	shell.finish(_shell, "Shell")
	Geometry.box(_shell, Vector3(0, 0.12, 0), Vector3(1.39, 0.51, 4.10), _trim)
	Geometry.box(_shell, Vector3(0, -0.12, 0), Vector3(1.82, 0.095, 1.69), _trim)

func _cabin() -> void:
	var cabin := Geometry.new()
	for side: float in [-1.0, 1.0]:
		var a := Vector3(0.794 * side, 0.51, -1.12)
		var b := Vector3(0.645 * side, 1.015, -0.38)
		var c := Vector3(0.651 * side, 1.015, 0.72)
		var d := Vector3(0.786 * side, 0.57, 1.62)
		var bottom := [0.0, 0.052, 0.53, 0.57, 0.82, 1.0]
		var top := [0.0, 0.072, 0.59, 0.68, 0.95, 1.0]
		for j: int in 5:
			var color: Color = [PAINT, GLASS, TRIM, GLASS, PAINT][j]
			cabin.quad(a.lerp(d, bottom[j]), b.lerp(c, top[j]), b.lerp(c, top[j + 1]),
				a.lerp(d, bottom[j + 1]), color, side < 0.0, 0.65 if color == GLASS else 0.0)
		Geometry.box(_shell, Vector3(side * 0.94, 0.59, -0.79), Vector3(0.23, 0.098, 0.16), _trim)
		Geometry.box(_shell, Vector3(side * 0.95, 0.622, -0.79), Vector3(0.22, 0.056, 0.15), _paint)
		Geometry.box(_shell, Vector3(side * 0.91, 0.375, 0.24), Vector3(0.032, 0.032, 0.18), _trim)
	cabin.quad(Vector3(-0.794, 0.51, -1.12), Vector3(-0.645, 1.015, -0.38),
		Vector3(0.645, 1.015, -0.38), Vector3(0.794, 0.51, -1.12), GLASS, false, 0.55)
	cabin.quad(Vector3(0.786, 0.57, 1.62), Vector3(0.651, 1.015, 0.72),
		Vector3(-0.651, 1.015, 0.72), Vector3(-0.786, 0.57, 1.62), GLASS, false, 0.7)
	cabin.finish(_shell, "Glass")
	Geometry.box(_shell, Vector3(0, 1.014, 0.17), Vector3(1.314, 0.045, 1.13), _paint)
	Geometry.box(_shell, Vector3(0.38, 1.038, 0.17), Vector3(0.16, 0.005, 1.13), _trim)
	Geometry.box(_shell, Vector3(0, 0.60, 2.02), Vector3(1.64, 0.044, 0.19), _trim)

func _lights() -> void:
	_brake_lights.emission = Color("ff0804")
	_brake_lights.emission_energy_multiplier = 2.6
	var white := Geometry.material(Color("f3fcff"))
	white.emission_enabled = true
	white.emission = Color("e5f5ff")
	Geometry.box(_shell, Vector3(0, 0.352, 2.10), Vector3(1.60, 0.193, 0.047), _trim)
	Geometry.box(_shell, Vector3(0, 0.588, 1.62), Vector3(0.66, 0.04, 0.065), _brake_lights)
	Geometry.box(_shell, Vector3(0, -0.046, 2.09), Vector3(1.58, 0.195, 0.09), _trim)
	Geometry.box(_shell, Vector3(0, 0.043, -2.12), Vector3(1.52, 0.22, 0.038), _trim)
	Geometry.box(_shell, Vector3(0, -0.138, -2.10), Vector3(1.69, 0.046, 0.135), _trim)
	for side: float in [-1.0, 1.0]:
		Geometry.box(_shell, Vector3(side * 0.553, 0.24, -2.124), Vector3(0.48, 0.118, 0.05), _trim)
		Geometry.box(_shell, Vector3(side * 0.553, 0.252, -2.157), Vector3(0.4, 0.045, 0.024), white)
		Geometry.box(_shell, Vector3(side * 0.508, 0.376, 2.135), Vector3(0.51, 0.068, 0.024), _brake_lights)
		Geometry.box(_shell, Vector3(side * 0.695, 0.319, 2.135), Vector3(0.135, 0.05, 0.024), _brake_lights)
		Geometry.box(_shell, Vector3(side * 0.6, -0.048, 2.14), Vector3(0.20, 0.064, 0.02), Geometry.material(LIP))

func _wheel(side: float) -> Node3D:
	var wheel := Node3D.new()
	add_child(wheel)
	var silver := Geometry.material(Color("a1adb6"))
	_disc(wheel, Spring.RADIUS, 0.218, 0.0, Geometry.material(Color("171b20")))
	_disc(wheel, 0.304, 0.222, 0.0, _trim)
	_disc(wheel, 0.231, 0.012, side * 0.112, silver)
	_disc(wheel, 0.208, 0.014, side * 0.115, _trim)
	for i: int in 5:
		var angle := TAU * i / 5.0
		var at := Vector3(side * 0.123, 0.114 * cos(angle), 0.114 * sin(angle))
		Geometry.box(wheel, at, Vector3(0.018, 0.202, 0.048), silver).rotation.x = angle
	_disc(wheel, 0.057, 0.025, side * 0.128, _trim)
	Geometry.box(wheel, Vector3(side * 0.12, 0.272, 0), Vector3(0.018, 0.088, 0.063), _paint)
	return wheel

func _disc(wheel: Node3D, radius: float, width: float, offset: float, paint: Material) -> void:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = width
	cylinder.radial_segments = 36
	Geometry.part(wheel, cylinder, Vector3(offset, 0, 0), paint).rotation.z = PI * 0.5
