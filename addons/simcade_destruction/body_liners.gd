extends RefCounted

const Geo = preload("res://addons/simcade_destruction/shapes.gd")
var _rear := Node3D.new()
var _well := Node3D.new()
var cards: Array[MeshInstance3D] = []
var _legs: Array[Node3D] = []

func _card(mount: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var node := Geo.box(mount,size,pos,material)
	node.name = "Inner_Door_"+str(cards.size())
	node.mesh.surface_set_material(0,material)
	node.material_override = null
	node.set_meta("door_card",true)
	cards.append(node)

func _open_doorways(root: Node3D) -> void:
	# CF-05 has permanent blank dash-coloured slabs across all four openings.
	# Mask just those side slabs, leaving seats, floor and dashboard in place.
	var interior := root.find_child("*_Interior_Cabin",true,false) as MeshInstance3D
	if not interior:
		return
	for i in interior.mesh.get_surface_count():
		var source := interior.get_active_material(i) as StandardMaterial3D
		if not source or source.resource_name!="M_Interior_Dash":
			continue
		var cover := ShaderMaterial.new()
		cover.shader = Shader.new()
		cover.shader.code = """shader_type spatial;
uniform vec4 tint : source_color;
varying vec3 p;
void vertex(){ p=VERTEX; }
void fragment(){
	if(abs(p.x)>0.663 && p.z>=-0.632 && p.z<=1.292 && p.y>=0.336 && p.y<=0.888) discard;
	ALBEDO=tint.rgb;
	ROUGHNESS=0.84;
}"""
		cover.set_shader_parameter("tint",source.albedo_color)
		interior.set_surface_override_material(i,cover)

func build(root: Node3D, doors: Array, rig := {}, improved := false) -> void:
	if rig.is_empty() and not improved:
		_open_doorways(root)
	var cabin := Node3D.new()
	cabin.name = "SillsAndWheelHousings"
	root.add_child(cabin)
	if not rig.is_empty():
		cabin.scale = Vector3(rig.sizes.width/1.763,rig.zones.belt/0.88,rig.zones.rear[1]/2.15)
	var liner := Geo.finish(Color("252a30"),0.08,0.83)
	var fabric := Geo.finish(Color("41454c"),0.0,0.91)
	var frame := Geo.finish(Color("545f68"),0.46,0.51)
	var zinc := Geo.finish(Color("99a6ac"),0.62,0.37)
	# Door cards and handles leave with each native door and its glass.
	for door in doors:
		if not rig.is_empty() and (rig.nodes.has("Wheelhouses") or rig.mechanics.mid):
			continue # Finished native interior and door cards.
		var w: float = door.region.size.z
		var s: float = door.side
		_card(door.mount,Vector3(0.045,0.52,w*0.88),Vector3(-s*0.131,0.029,w*0.5),fabric)
		_card(door.mount,Vector3(0.058,0.103,w*0.74),Vector3(-s*0.155,-0.019,w*0.5),liner)
		_card(door.mount,Vector3(0.057,0.034,0.17),Vector3(-s*0.145,0.13,w*0.38),zinc)
	# Closed floor, sill channels, B posts and wheel tub liners remain on the shell.
	Geo.box(cabin,Vector3(1.43,0.085,1.97),Vector3(0,0.209,0.13),fabric)
	Geo.box(cabin,Vector3(1.39,0.48,0.095),Vector3(0,0.49,-0.765),liner)
	for side: float in [-1,1]:
		Geo.box(cabin,Vector3(0.132,0.12,1.96),Vector3(0.707*side,0.23,0.07),frame)
		Geo.box(cabin,Vector3(0.068,0.023,1.77),Vector3(0.742*side,0.30,0.04),zinc)
		var pillar := 0.187 if rig.is_empty() else float(doors[0].region.end.z)/cabin.scale.z
		if rig.is_empty() or not rig.mechanics.mid:
			Geo.box(cabin,Vector3(0.088,0.68,0.046),Vector3(0.717*side,0.60,pillar),liner)
		if not rig.is_empty() and (rig.nodes.has("Wheelhouses") or rig.mechanics.mid):
			continue
		for z: float in [-1.27,1.27]:
			if not rig.is_empty():
				z = signf(z)*rig.sizes.wheelbase*0.5/cabin.scale.z
			for i in 10:
				var phi := (i+0.5)*PI/10.0
				var pos := Vector3(side*0.697,0.308+sin(phi)*0.363,z+cos(phi)*0.363)
				var rib := Geo.box(cabin,Vector3(0.211,0.12,0.021),pos,liner)
				rib.rotation.x = -phi
			Geo.cylinder(cabin,0.342,0.342,0.025,Vector3(0.584*side,0.35,z),fabric).rotation.z = PI/2
	# Shallow luggage well and boxed crossmember, clear of exhaust and latch.
	if not improved or rig.is_empty() or not rig.mechanics.mid:
		Geo.box(cabin,Vector3(1.32,0.54,0.081),Vector3(0,0.62,1.43),fabric)
	cabin.add_child(_well)
	Geo.box(_well,Vector3(1.21,0.072,0.56),Vector3(0,0.421,1.695),liner)
	for i in 6:
		Geo.box(_well,Vector3(0.046,0.023,0.40),Vector3((i-2.5)*0.17,0.46,1.684),fabric)
	cabin.add_child(_rear)
	Geo.box(_rear,Vector3(1.39,0.323,0.074),Vector3(0,0.045,0),frame)
	Geo.box(_rear,Vector3(1.25,0.118,0.078),Vector3(0,-0.076,0.079),zinc)
	Geo.box(_rear,Vector3(1.17,0.047,0.016),Vector3(0,-0.074,0.123),frame)
	Geo.box(_rear,Vector3(1.31,0.045,0.113),Vector3(0,0.21,-0.024),liner)
	for side: float in [-1,1]:
		_legs.append(Geo.box(cabin,Vector3(0.134,0.12,1.0),Vector3.ZERO,frame))
		Geo.box(_well,Vector3(0.069,0.32,0.51),Vector3(side*0.57,0.614,1.70),fabric)
		Geo.box(_rear,Vector3(0.13,0.142,0.026),Vector3(side*0.49,-0.075,0.131),frame)
		for y: float in [-0.118,-0.036]:
			Geo.cylinder(_rear,0.014,0.014,0.012,Vector3(side*0.49,y,0.149),zinc).rotation.x = PI/2

func update_rear(rails: PackedVector4Array) -> void:
	var a := rails[0].lerp(rails[1],0.47)
	var b := rails[3].lerp(rails[2],0.47)
	var mid := (a+b)*0.5
	var compression := minf(0.28,mid.z*0.89)
	_well.scale.z = 1.0-compression/0.545
	_well.position.z = 1.43*(1.0-_well.scale.z)
	_rear.position = Vector3(mid.x,0.47+mid.y,1.894-minf(0.28,mid.z*0.89))
	_rear.rotation.y = clampf((b.z-a.z)/1.1,-0.23,0.23)
	for i in 2:
		var origin := Vector3(-0.49 if i==0 else 0.49,0.375,1.40)
		var end := _rear.transform*Vector3(origin.x,-0.075,0.02)
		_legs[i].position = (origin+end)*0.5
		_legs[i].basis = Basis.looking_at(end-origin,Vector3.UP).scaled_local(Vector3(1,1,origin.distance_to(end)))
