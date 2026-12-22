extends Node3D
## Minimal standalone SimcadeDrive integration example (~45 lines).
##
## Open res://examples/minimal_vehicle.tscn and run Current Scene (F6) to drive
## a box-mesh car on a flat floor with keyboard or gamepad.

const SimBody = preload("res://addons/simcade_drive/simcade_body.gd")
const Profile = preload("res://addons/simcade_drive/vehicle_profile.gd")
const ChaseCamera = preload("res://addons/simcade_drive/camera/simcade_chase_camera.gd")
const InputCollector = preload("res://addons/simcade_drive/input/simcade_input_collector.gd")

var car := SimBody.new()
var chase := ChaseCamera.new()
var input_collector := InputCollector.new()
var camera := Camera3D.new()
var use_input_collector: bool = true


func _ready() -> void:
	# 1. Configure a vehicle profile (all modular tuning defaults work out of the box).
	var p := Profile.new()
	p.drive_type = Profile.DriveType.RWD
	p.power_hp = 260.0
	p.top_speed_kmh = 240.0
	car.profile = p
	car.position = Vector3(0.0, p.front_wheel_radius_m, 0.0)
	add_child(car)

	# 2. Attach a simple placeholder visual body.
	var body_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.8, 0.7, 4.2)
	body_mesh.mesh = box
	body_mesh.position = Vector3(0.0, 0.35, 0.0)
	car.add_child(body_mesh)

	# 3. Attach the horizon-locked chase camera.
	add_child(chase)
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.current = true
	add_child(camera)
	chase.teleport()

	# 4. Connect telemetry signals.
	car.gear_changed.connect(func(gear: int) -> void: print("Gear -> ", gear))
	car.impact_occurred.connect(func(hit: SimBody.Guard.Impact) -> void:
		print("Impact zone=%d angle=%.1f deg dv=%.1f m/s" % [hit.zone, hit.angle_deg, hit.delta_v.length()])
	)


func _unhandled_input(event: InputEvent) -> void:
	input_collector.handle_input_event(event, car)


func _physics_process(delta: float) -> void:
	if use_input_collector:
		input_collector.poll(delta, car)


func _process(delta: float) -> void:
	chase.follow(delta, camera, car)
