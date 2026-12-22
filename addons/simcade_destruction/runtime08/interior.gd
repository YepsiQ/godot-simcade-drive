extends RefCounted

# Process only the cached, lab-local GLB template. Imported vertices split at
# UV seams and hard edges, so use welded positions for connectivity only.
const Fleet = preload("res://addons/simcade_destruction/fleet_adapter.gd")
const Geo = preload("res://addons/simcade_destruction/shapes.gd")
var material: StandardMaterial3D
var carrier: ArrayMesh

static func _root(parent: PackedInt32Array, i: int) -> int:
	while parent[i]!=i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i

static func _filter(arrays: Array, pose: Transform3D, removed: Array) -> void:
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var parent := PackedInt32Array()
	var weld := {}
	for i in v.size():
		var key := Vector3i((pose*v[i]*10000).round())
		parent.append(weld.get_or_add(key,i))
	for i in range(0,idx.size(),3):
		for j in [1,2]:
			parent[_root(parent,idx[i+j])] = _root(parent,idx[i])
	var bounds := {}
	for i in v.size():
		var k := _root(parent,i)
		var p := pose*v[i]
		var box: AABB = bounds.get(k,AABB(p,Vector3.ZERO))
		bounds[k] = box.expand(p)
	var skip := {}
	for k in bounds:
		var b: AABB = bounds[k]
		# Narrow longitudinal side blanks and the tub's narrow armrest.
		# Seats, transverse dash, pillars, sill and floor fail these tests.
		if absf(b.get_center().x)>0.55 and b.size.x<0.115 and b.size.z>0.80 and b.size.y>0.045 and b.end.y<1.12:
			skip[k] = true
			removed.append(b)
	if skip.is_empty():
		return
	var kept := PackedInt32Array()
	for i in range(0,idx.size(),3):
		if not skip.has(_root(parent,idx[i])):
			kept.append_array(idx.slice(i,i+3))
	arrays[Mesh.ARRAY_INDEX] = kept

static func open_shell(scene: Node3D, d: Dictionary) -> void:
	var tub: bool = d.nodes.has("Interior_tub")
	var cabin := scene.find_child("*_Interior_tub" if tub else "*_Interior_Cabin",true,false) as MeshInstance3D
	if not cabin or d.nodes.get("Interior_Cabin",{}).has("pieces"):
		return # Coupe 01 has separate seats, shelf and floor, no welded side.
	var source := cabin.mesh
	var output := ArrayMesh.new()
	var removed := []
	for i in source.get_surface_count():
		var a := source.surface_get_arrays(i)
		var mat := source.surface_get_material(i)
		if mat and (mat.resource_name in ["M_Interior_Dash","M_Shadow_Gap"] or tub):
			var start := removed.size()
			_filter(a,cabin.transform,removed)
			if removed.size()>start and a[Mesh.ARRAY_INDEX].is_empty():
				continue
		output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		output.surface_set_material(output.get_surface_count()-1,mat)
	if removed.is_empty():
		push_warning("08A | No fixed interior slab matched "+d.code)
		return
	cabin.mesh = output
	print("08A | ",d.code," | interior strips=",removed.size())
	# Keep the fixed quarter trim behind short coupe doors.
	for b: AABB in removed:
		var rear := b.position.z
		for key in d.doors:
			var door := Fleet.box(d.nodes[key].box)
			if door.get_center().x*b.get_center().x>0:
				rear = maxf(rear,door.end.z)
		if b.end.z-rear>0.055 and b.size.y>0.25:
			var trim := Geo.box(cabin.get_parent(),Vector3(b.size.x,b.size.y,b.end.z-rear),
				Vector3(b.get_center().x,b.get_center().y,(rear+b.end.z)*0.5),Geo.finish(Color("32363b"),0.03,0.87))
			trim.name = "Interior_Quarter_"+("L" if b.get_center().x<0 else "R")

func _deck_height() -> float:
	return 0.058

func _load_surface() -> void:
	# Original RGB + height PNG. Decode once for the entire session.
	var image := Image.load_from_file(ProjectSettings.globalize_path("res://addons/simcade_destruction/runtime08/power_unit.png"))
	var bytes := image.get_data()
	var h := PackedByteArray()
	h.resize(image.get_width()*image.get_height())
	for i in h.size():
		h[i] = bytes[4*i+3]
	var normal := Image.create_from_data(image.get_width(),image.get_height(),false,Image.FORMAT_L8,h)
	normal.bump_map_to_normal_map(2.6)
	normal.generate_mipmaps()
	image.convert(Image.FORMAT_RGB8)
	image.generate_mipmaps()
	material = StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(normal)
	material.roughness = 0.57
	material.metallic = 0.24
	material.texture_repeat = false
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# One raised centre and recessed perimeter in a single draw.
	var uv := [0.0,0.23,0.30,0.70,0.77,1.0]
	for j in 6:
		for i in 6:
			var u: float = uv[i]
			var v: float = uv[j]
			var high := i in [2,3] and j in [2,3]
			st.set_uv(Vector2(u,v))
			st.add_vertex(Vector3(u-0.5,_deck_height() if high else -0.022,0.5-v))
	for j in 5:
		for i in 5:
			var a := j*6+i
			for k in [0,6,1,1,6,7]:
				st.add_index(a+k)
	st.generate_normals()
	st.generate_tangents()
	carrier = st.commit()
	carrier.surface_set_material(0,material)

func install(car, root: Node3D) -> void:
	var d: Dictionary = car.fleet
	var rear: bool = d.mechanics.mid
	var box := Fleet.box(d.nodes["TrunkLid" if rear else "Hood"].box)
	var unit := MeshInstance3D.new()
	unit.name = "Interior_PowerUnit"
	unit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	unit.visible = false
	root.add_child(unit)
	var scale_y: float = car.structure._inside.scale.y
	if rear:
		var height := box.position.y-0.05
		if d.nodes.has("PowerUnit"):
			height = maxf(height,Fleet.box(d.nodes.PowerUnit.box).end.y-0.035)
		unit.position = Vector3(0,height,box.get_center().z)
		unit.rotation.y = PI
	else:
		unit.position = Vector3(0,0.649*scale_y,box.get_center().z)
	unit.scale = Vector3(minf(box.size.x*0.94,1.14),1.0,minf(box.size.z*0.88,0.93))
	car.bay = unit
	car.lid = car.kit.trunk if rear else car.hood

func sync(car) -> void:
	var reveal: bool = car.lid.state==2 or (car.lid.state==1 and absf(car.lid._angle)>0.025)
	if reveal and not car.bay.mesh:
		if not carrier:
			_load_surface()
		car.bay.mesh = carrier
	car.bay.visible = reveal
