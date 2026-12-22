extends RefCounted

const Geo = preload("res://addons/simcade_destruction/shapes.gd")
const Cage = preload("res://addons/simcade_destruction/crush_cage.gd")
const Field = preload("res://addons/simcade_destruction/dent_field.gd")
const Part = preload("res://addons/simcade_destruction/assembly.gd")
enum Sheet { SHELL, HOOD, WING, LIGHT, DOOR }

var cage := Cage.new()
var field := Field.new()
var _materials: Array[ShaderMaterial] = []
var _wings: Array[ShaderMaterial] = []
var _hood: Part
var _lamps: Array[Node3D] = []
var _rests: Array[Transform3D] = []
var placeholder: Array[MeshInstance3D] = []
var _inside := Node3D.new()
var _carrier := Node3D.new()
var _legs: Array[Node3D] = []
var _enabled := true

func setup(root: Node3D, hood: Part, bumper: Part, parts := 2, rig := {}) -> void:
	if not rig.is_empty():
		cage = Cage.new(rig)
		field.configure(rig)
		_inside.scale = Vector3(float(rig.cage.x[3])/0.84,float(rig.cage.y[2])/0.84,-float(rig.zones.front[0])/2.12)
	_hood = hood
	hood.structural_field = field
	bumper.structural_field = field
	_inside.name = "FrontStructure"
	root.add_child(_inside)
	_build_supports(not rig.is_empty() and rig.mechanics.mid)
	field.start(true,parts)

func support_mesh(mesh: MeshInstance3D) -> bool:
	return _inside.is_ancestor_of(mesh)

func bind(mesh: MeshInstance3D, mats: Array[ShaderMaterial]) -> void:
	var label := String(mesh.name)
	var kind := Sheet.SHELL
	if mesh == _hood.mount or _hood.mount.is_ancestor_of(mesh):
		kind = Sheet.HOOD
	elif label.contains("_Fender_F"):
		kind = Sheet.WING
		_wings.append_array(mats)
	elif label.contains("_Headlight_") or label.contains("_Taillight_") or label.contains("_Mirror_"):
		kind = Sheet.LIGHT
		if label.contains("_Headlight_"):
			_lamps.append(mesh)
			_rests.append(mesh.transform)
	elif label.contains("_Door_"):
		kind = Sheet.DOOR
	for m in mats:
		m.set_shader_parameter("panel_kind",kind)
		m.set_shader_parameter("structural",true)
		m.set_shader_parameter("plastic_field",field.textures[Field.LIVE])
	_materials.append_array(mats)

func strike(p: Vector3, n: Vector3, radius: float, depth: float, patch: Vector3,
		stress: float, stiffness: float, folds: float) -> void:
	var packet := cage.strike(p,n,patch,depth,stiffness,folds)
	field.stamp(p,n,radius*0.74,minf(0.51,depth/pow(stiffness,0.63)),patch,stress,packet)
	_publish()

func reset() -> void:
	cage.reset()
	field.clear()
	_publish()

func _publish() -> void:
	# Frozen panels retain both their original uniform values and texture.
	for m in _wings:
		m.set_shader_parameter("rail",cage.rails)
		m.set_shader_parameter("lift",cage.lift)
	if _hood.state != Part.State.DETACHED:
		for m in _hood.materials:
			m.set_shader_parameter("rail",cage.rails)
			m.set_shader_parameter("lift",cage.lift)
	_position_hardpoints()

func show_structural(enabled: bool) -> void:
	_enabled = enabled
	for m in _materials:
		m.set_shader_parameter("structural",enabled)
	_position_hardpoints()

func _position_hardpoints() -> void:
	_inside.visible = _enabled
	for i in _lamps.size():
		var rest := _rests[i]
		if not _enabled:
			_lamps[i].transform = rest
			continue
		var side := signf(rest.origin.x)
		var index := 0 if side < 0 else 3
		var inner := 1 if side < 0 else 2
		var outer := cage.offset(4+index).lerp(cage.offset(8+index),0.50)
		var anchor := cage.offset(4+inner).lerp(cage.offset(8+inner),0.50)
		var top := cage.offset(8+index)
		var low := cage.offset(4+index)
		var delta := outer.lerp(anchor,0.26)
		var crush := maxf(delta.z,0.0)
		var tilt := clampf((top.z-low.z)/0.31 - crush*0.83,-0.53,0.48)
		var yaw := clampf(side*(anchor.z-outer.z)/0.52 + delta.x*0.74,-0.63,0.63)
		var roll := clampf(side*(outer.y-anchor.y)*1.9 - side*crush*0.73,-0.45,0.45)
		delta.y -= minf(0.115,crush*0.27)
		_lamps[i].transform = Transform3D(Basis.from_euler(Vector3(tilt,yaw,roll))*rest.basis,rest.origin+delta)
	# A stiff carrier spans the two longitudinal members. It follows both
	# supports, while the legs shorten independently against the bulkhead.
	var left := cage.offset(4).lerp(cage.offset(5),0.63)
	var right := cage.offset(7).lerp(cage.offset(6),0.63)
	var mid := (left+right)*0.44
	_carrier.position = Vector3(0,0.46,-1.69)+mid
	_carrier.rotation = Vector3(clampf(-0.24*mid.z,-0.16,0.12),
		clampf((left.z-right.z)/1.03,-0.47,0.47),clampf((right.y-left.y)/1.03,-0.26,0.26))
	for i in 2:
		var back := Vector3(-0.47 if i==0 else 0.47,0.33,-0.93)
		var tip := _carrier.transform * Vector3(back.x,-0.13,-0.06)
		var leg := _legs[i]
		leg.position = (back+tip)*0.5
		leg.basis = Basis.looking_at(tip-back,Vector3.UP).scaled_local(Vector3(1,1,tip.distance_to(back)))

func _build_supports(remote_engine: bool) -> void:
	var steel := Geo.finish(Color("8b969e"),0.70,0.39)
	var beam := Geo.finish(Color("535d65"),0.56,0.47)
	var rubber := Geo.finish(Color("222932"),0.1,0.64)
	var core := Geo.finish(Color("39434a"),0.32,0.61)
	_inside.add_child(_carrier)
	# Shallow tray, cooler matrix and its upper tie bar. No physics or slot.
	Geo.box(_inside,Vector3(1.15,0.054,0.86),Vector3(0,0.25,-1.34),rubber)
	Geo.box(_inside,Vector3(1.14,0.51,0.08),Vector3(0,0.53,-0.96),beam)
	if not remote_engine:
		placeholder.append(Geo.box(_inside,Vector3(0.91,0.27,0.51),Vector3(0,0.45,-1.28),core))
		placeholder.append(Geo.box(_inside,Vector3(0.84,0.04,0.46),Vector3(0,0.60,-1.28),beam))
	Geo.box(_carrier,Vector3(0.91,0.398,0.086),Vector3(0,0.0,0.036),core)
	for i in 16:
		Geo.box(_carrier,Vector3(0.90,0.007,0.016),Vector3(0,-0.175+i*0.023,-0.013),steel)
	Geo.box(_carrier,Vector3(1.13,0.05,0.09),Vector3(0,0.202,0.018),beam)
	Geo.box(_carrier,Vector3(1.22,0.125,0.11),Vector3(0,-0.061,-0.115),steel)
	Geo.box(_carrier,Vector3(1.21,0.035,0.01),Vector3(0,-0.065,-0.174),beam)
	for side: float in [-1,1]:
		var leg := Geo.box(_inside,Vector3(0.134,0.134,1.0),Vector3.ZERO,beam)
		_legs.append(leg)
		Geo.box(_inside,Vector3(0.106,0.10,0.56),Vector3(0.535*side,0.627,-1.305),beam)
		Geo.cylinder(_inside,0.089,0.079,0.048,Vector3(0.51*side,0.696,-1.27),steel)
		Geo.cylinder(_inside,0.048,0.048,0.021,Vector3(0.51*side,0.725,-1.27),rubber)
		Geo.box(_carrier,Vector3(0.064,0.398,0.121),Vector3(0.474*side,0,0.022),rubber)
		Geo.box(_carrier,Vector3(0.117,0.265,0.063),Vector3(0.55*side,-0.024,-0.049),beam)
		Geo.box(_carrier,Vector3(0.124,0.133,0.025),Vector3(0.54*side,-0.061,-0.184),beam)
		for y: float in [-0.10,-0.022]:
			var bolt := Geo.cylinder(_carrier,0.014,0.014,0.014,Vector3(0.54*side,y,-0.204),steel)
			bolt.rotation.x = PI*0.5
	_position_hardpoints()
