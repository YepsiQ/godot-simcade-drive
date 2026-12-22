extends RefCounted

const DIRECTORY := "res://demo/assets/profiles/"
const CODES := ["CF_04","CF_09B","ARDA_MR6","CF_05"]
const FULL := CODES+["CF_06","CF_07","CF_08","CF_09","CF_10","CF_11","CF_12","CF_13","CF_14","CF_15","CF_J01","COUPE_01"]
const CORNERS := ["FL","FR","RL","RR"]

static func read(code: String) -> Dictionary:
	var f := DIRECTORY + code + ".json"
	if not FileAccess.file_exists(f):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(f))
	if not d is Dictionary or d.get("schema")!="fleet_damage_07_v1" or d.get("code")!=code:
		return {}
	if d.gpu.resolution!=[32.0,24.0,64.0]:
		return {}
	return d

static func scene(d: Dictionary, source: Callable, load_glb: Callable) -> Node3D:
	if d.axis_origin==0:
		return load_glb.call(d.source) as Node3D
	# Older axle-origin GLBs lack CarFab wheel and panel sockets. Re-express
	# vertices once in the local attachment frames. Never write a second GLB.
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(source.call(d.source),state)!=OK:
		return null
	var scene_root := doc.generate_scene(state) as Node3D
	if not scene_root:
		return null
	var root := Node3D.new()
	root.name = d.code+"_Root"
	var basis := Basis(Vector3.UP,-PI*0.5)
	var conversion := Transform3D(basis,Vector3(0,0,-d.axis_origin))
	var nodes := {}
	var pieces: Array[Node] = []
	if d.nodes.BodyShell.has("pieces"):
		pieces = scene_root.find_children("*","MeshInstance3D",true,false)
	var incoming := 0
	var emitted := 0
	for piece: MeshInstance3D in pieces:
		for i in piece.mesh.get_surface_count():
			incoming += piece.mesh.surface_get_array_index_len(i)
	for role: String in d.nodes:
		var part: Dictionary = d.nodes[role]
		if part.has("pieces"):
			var group := _group(pieces,part,conversion,d,role)
			if not group:
				root.free()
				scene_root.free()
				return null
			root.add_child(group)
			nodes[role] = group
			for i in group.mesh.get_surface_count():
				emitted += group.mesh.surface_get_array_index_len(i)
			continue
		var node := scene_root.find_child(String(part.source).replace(".","_"),true,false) as MeshInstance3D
		if not node:
			root.free()
			scene_root.free()
			return null
		var pose := node.transform
		var cursor := node.get_parent() as Node3D
		while cursor and cursor!=scene_root:
			pose = cursor.transform*pose
			cursor = cursor.get_parent() as Node3D
		var local := conversion*pose
		local.origin -= vec(part.pivot)
		node.mesh = _reframe(node.mesh,local,d,part)
		nodes[role] = node
	if not pieces.is_empty():
		if incoming!=emitted or incoming==0:
			push_error("CarFab 0C geometry lost during binding")
			root.free()
			scene_root.free()
			return null
		print("07A Coupe 01 | source meshes=",pieces.size()," | triangles=",incoming/3," -> ",emitted/3)
		scene_root.free()
		scene_root = Node3D.new()
	for corner in CORNERS:
		var hub := Node3D.new()
		hub.name = "Pivot_Knuckle_"+corner
		hub.position = vec(d.wheels[corner].hub)
		root.add_child(hub)
		var rotor := Node3D.new()
		rotor.name = "Pivot_Wheel_"+corner
		hub.add_child(rotor)
		nodes[hub.name] = hub
		nodes[rotor.name] = rotor
	for role: String in d.nodes:
		var part: Dictionary = d.nodes[role]
		var node: MeshInstance3D = nodes[role]
		var parent := root
		var pivot := vec(part.pivot)
		if part.parent!="":
			parent = nodes[part.parent]
			pivot -= vec(d.nodes[part.parent].pivot)
		elif role.begins_with("Tire_") or role.begins_with("Wheel_") or role.begins_with("Brake_"):
			var corner := role.right(2)
			parent = nodes[("Pivot_Knuckle_" if role.begins_with("Brake_") else "Pivot_Wheel_")+corner]
			pivot -= vec(d.wheels[corner].hub)
		node.owner = null
		node.get_parent().remove_child(node)
		node.name = d.code+"_"+role
		node.transform = Transform3D(Basis.IDENTITY,pivot)
		parent.add_child(node)
	scene_root.add_child(root)
	return scene_root

# CarFab 0C has paired glazing and optics, plus one welded cabin surface.
# Partition the original triangles, keeping shared boundary positions identical.
# Only the untextured POSITION + NORMAL primitives use this path.
static func _patch(arrays: Array, role: String, cuts: Array) -> Array:
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var old: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var vertices := PackedVector3Array()
	var dirs := PackedVector3Array()
	var indices := PackedInt32Array()
	var remap := PackedInt32Array()
	remap.resize(pos.size())
	remap.fill(-1)
	var left := role.ends_with("_L")
	for k in range(0,old.size(),3):
		var q := (pos[old[k]]+pos[old[k+1]]+pos[old[k+2]])/3.0
		if cuts.is_empty():
			if (q.z>0)!=left:
				continue
		else:
			var panel := "BodyShell"
			if q.x>=cuts[0] and q.y>=cuts[1] and absf(q.z)<cuts[2]:
				panel = "TrunkLid"
			elif q.x>=cuts[3] and q.x<=cuts[4] and q.y<=cuts[5] and absf(q.z)>cuts[6]:
				panel = "Door_L" if q.z>0 else "Door_R"
			if panel!=role:
				continue
		for j in range(k,k+3):
			var source := old[j]
			if remap[source]<0:
				remap[source] = vertices.size()
				vertices.append(pos[source])
				dirs.append(normals[source])
			indices.append(remap[source])
	var patch := []
	patch.resize(Mesh.ARRAY_MAX)
	patch[Mesh.ARRAY_VERTEX] = vertices
	patch[Mesh.ARRAY_NORMAL] = dirs
	patch[Mesh.ARRAY_INDEX] = indices
	return patch

static func _group(parts: Array, spec: Dictionary, frame: Transform3D, d: Dictionary, role: String) -> MeshInstance3D:
	var result := ArrayMesh.new()
	for info: Dictionary in spec.pieces:
		var node := parts[int(info.index)] as MeshInstance3D
		if String(node.name)!=String(info.source).validate_node_name() or node.mesh.get_surface_count()!=info.materials.size():
			push_error("CarFab 0C source mismatch: "+info.source+" / "+String(node.name))
			return null
		var pose := node.transform
		if node.get_parent().name.begins_with("Axle_"):
			pose = node.get_parent().transform*pose
		var local := frame*pose
		local.origin -= vec(spec.pivot)
		_reframe(node.mesh,local,d,info,result,role)
	var target := MeshInstance3D.new()
	target.mesh = result
	return target

static func _reframe(mesh: Mesh, local: Transform3D, d: Dictionary, part: Dictionary,
		output: ArrayMesh = null, role := "") -> ArrayMesh:
	if not output:
		output = ArrayMesh.new()
	var rotate := Transform3D(local.basis,Vector3.ZERO)
	for i in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(i)
		if part.has("cut"):
			arrays = _patch(arrays,role,part.cut)
			if arrays[Mesh.ARRAY_INDEX].is_empty():
				continue
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		arrays[Mesh.ARRAY_VERTEX] = local*pos
		if arrays[Mesh.ARRAY_NORMAL]!=null:
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			arrays[Mesh.ARRAY_NORMAL] = rotate*normals
		if arrays[Mesh.ARRAY_TANGENT]!=null:
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			for j in range(0,tangents.size(),4):
				var x := tangents[j]
				tangents[j] = -tangents[j+2]
				tangents[j+2] = x
			arrays[Mesh.ARRAY_TANGENT] = tangents
		output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		var mat := mesh.surface_get_material(i)
		var label: String = d.materials[int(part.materials[i])]
		var alias: String = d.aliases.get(label.get_slice("/",0).strip_edges(),"")
		if mat and alias!="":
			mat.resource_name = alias
		output.surface_set_material(output.get_surface_count()-1,mat)
	return output

static func vec(v: Array) -> Vector3:
	return Vector3(v[0],v[1],v[2])

static func box(bounds: Array) -> AABB:
	return AABB(vec(bounds[0]),vec(bounds[1])-vec(bounds[0]))

static func contract(d: Dictionary, slot: String, source: Callable) -> Dictionary:
	if d.mods.has(slot):
		var ref: Dictionary = d.mods[slot]
		var data = JSON.parse_string(FileAccess.get_file_as_string(source.call(ref.contract)))
		if not data is Dictionary or data.get("schema_version") != "simcade_part_contract_v1":
			return {}
		for part: Dictionary in data.parts:
			if part.part_id==ref.part_id and part.vehicle_code==d.code and part.slot_id==slot:
				if not (part.detachable and part.deformable_skin and part.exclusive_slot_policy=="remove_replaced_from_scene_tree"):
					return {}
				if not part.get("single_active_assembly_enforced",part.get("stock_never_reappears_on_detach",false)):
					return {}
				if slot=="FrontBumper" and not part.oem_lock_self_contained:
					return {}
				return part
		return {}
	if slot!="FrontBumper":
		return {}
	# A stock-only socket reuses the authored node and factory controller.
	var prefix: String = d.code+"_"
	return {"vehicle_code":d.code,"mount_parent":prefix+"Root","replaces_stock_node":prefix+slot,
		"fixed_body_nodes_separate":[prefix+"Fender_FL",prefix+"Fender_FR",prefix+"Headlight_L",prefix+"Headlight_R"],
		"local_pivot_godot_m":d.mounts.FrontBumper.pivot}

static func snapshots(d: Dictionary, modified: bool) -> int:
	var aero: bool = d.lip!="" or (modified and d.mods.has("Spoiler"))
	return 6+d.doors.size()+int(aero)

static func fit_wheels(car) -> void:
	for i in 4:
		var item: Dictionary = car.rig.wheels[CORNERS[i]]
		var hub: Vector3 = car._hubs[i]
		car.body.telemetry.wheels[i].hub = hub
		var probe: ShapeCast3D = car.body._suspension._probes[i]
		probe.shape.radius = item.radius*0.85
		probe.position = hub+Vector3.UP*(-probe.target_position.y-preload("res://addons/simcade_drive/suspension.gd").SAG-item.radius*0.15)

static func fit_assembly(part, rig: Dictionary, key: String, root: Node3D) -> void:
	var spec: Dictionary = rig.mounts[key]
	var area := box(spec.box)
	# Slot variants keep the stock pivot, but their active bounds can differ.
	if part.mount is MeshInstance3D and not part.mount.get_meta("is_stock",true):
		area = root.global_transform.affine_inverse()*part.mount.global_transform*part.mount.get_aabb()
	var offset: Vector3 = root.to_local(part.mount.get_parent().global_position)
	part.fit_region = area
	part._center = area.get_center()-offset
	part._box_size = area.size.max(Vector3.ONE*0.045)
	if key=="Hood":
		part._box_size.y = maxf(0.08,area.size.y*0.42)
	if spec.has("anchors"):
		part.anchors = [vec(spec.anchors[0]),vec(spec.anchors[1])]
	part._mass *= clampf(float(rig.mechanics.mass)/1090.0,0.82,1.42)
	if key not in ["Hood","FrontBumper"]:
		part.region = area
		if key.begins_with("Door_"):
			part.region.size.y += maxf(0,rig.sizes.height*0.92-area.end.y)
			part._center = part.region.get_center()
			part._box_size.y = part.region.size.y
		if key=="TrunkLid" and rig.mechanics.mid and part._bind.origin.z>area.get_center().z:
			part._axis = Vector3.RIGHT
		if key==rig.lip:
			part.region = area.grow(0.11)

static func shape_points(rig: Dictionary) -> PackedVector3Array:
	var result := PackedVector3Array()
	for ring: Array in rig.collision:
		var bevel: float = ring[0]*0.23
		for x: float in [-1,1]:
			for z: float in [-1,1]:
				var end_z: float = ring[2] if z<0 else ring[3]
				for k in 4:
					var angle := k*PI/6.0
					result.append(Vector3(x*(ring[0]-bevel+bevel*cos(angle)),ring[1]-0.34,
						end_z-z*bevel*(1.0-sin(angle))))
	return result
