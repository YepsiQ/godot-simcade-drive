extends Node3D
## Modular Opt-In Example: SimcadeDrive Physics + MIT MotorAudio + Automotive Materials
##
## Shows how to combine standalone `addons/simcade_drive/`, `addons/simcade_audio/`,
## and `addons/simcade_materials/standalone/` on any custom vehicle without requiring
## DestructionLab or DirtLab.

const SimBody = preload("res://addons/simcade_drive/simcade_body.gd")
const Profile = preload("res://addons/simcade_drive/vehicle_profile.gd")
const InputCollector = preload("res://addons/simcade_drive/input/simcade_input_collector.gd")
const ChaseCamera = preload("res://addons/simcade_drive/camera/simcade_chase_camera.gd")
const Synth = preload("res://addons/simcade_audio/vns_engine_synthesizer.gd")
const AudioBank = preload("res://addons/simcade_audio/engine_audio_profile.gd")
const AudioMod = preload("res://addons/simcade_audio/audio_mod_state.gd")
const StandalonePaint = preload("res://addons/simcade_materials/standalone/paint.gdshader")

var car: SimBody
var input_driver := InputCollector.new()
var chase := ChaseCamera.new()
var cam := Camera3D.new()
var synth := Synth.new()


func _ready() -> void:
	# 1. Core SimcadeDrive 120 Hz vehicle
	car = SimBody.new()
	car.profile = Profile.new()
	car.profile.drive_type = Profile.DriveType.RWD
	car.profile.power_hp = 280.0
	car.profile.top_speed_kmh = 245.0
	car.position = Vector3(0.0, car.profile.front_wheel_radius_m + 0.02, 0.0)
	add_child(car)

	# 2. Standalone Automotive Materials clearcoat metallic body mesh
	var body_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.8, 0.65, 4.3)
	body_mesh.mesh = box
	body_mesh.position = Vector3(0.0, 0.25, 0.0)
	var paint_mat := ShaderMaterial.new()
	paint_mat.shader = StandalonePaint
	paint_mat.set_shader_parameter("family", 1)
	paint_mat.set_shader_parameter("primary", Color("b91832"))
	paint_mat.set_shader_parameter("metal", 0.72)
	paint_mat.set_shader_parameter("coat", 0.88)
	paint_mat.set_shader_parameter("coat_rough", 0.045)
	body_mesh.material_override = paint_mat
	car.add_child(body_mesh)

	# 3. Standalone MIT MotorAudio synthesizer (6.2L V8)
	add_child(synth)
	var bank := AudioBank.load_from_json("res://addons/simcade_audio/profiles/ironclad_62_v8_mit.json")
	if bank:
		synth.load_profile(bank)
		synth.mod_state.exhaust_type = AudioMod.ExhaustType.SPORT

	add_child(chase)
	add_child(cam)
	cam.current = true


func _unhandled_input(event: InputEvent) -> void:
	input_driver.handle_input_event(event, car)


func _physics_process(dt: float) -> void:
	input_driver.poll(dt, car)
	var t := car.telemetry
	synth.step_audio(dt, t.rpm, car.controls.throttle, t.engine_load, t.gear, false, t.sync_rpm)
	chase.follow(dt, cam, car, false)
