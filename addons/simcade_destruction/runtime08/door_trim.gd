extends RefCounted

# Split the stationary belt line once, on the shared template. Work in
# design space so mirrored and axle-origin vehicles use the same rule.
const Fleet = preload("res://addons/simcade_destruction/fleet_adapter.gd")

class Opening:
	var mount: Node3D
	var pane: AABB
	var side: float
	var lower: Array[Vector3] = []
	var trim := ArrayMesh.new()
	var count := 0

	func _init(door: Node3D, glass: MeshInstance3D, bounds: AABB) -> void:
		mount = door
		pane = bounds
		side = signf(bounds.get_center().x)
		# Use the actual lower glass contour, including rising rear windows.
		var xf := glass.transform
		if glass.get_parent()==door:
			xf = door.transform*xf
		lower.resize(48)
		lower.fill(Vector3.INF)
		for i in glass.mesh.get_surface_count():
			for vertex: Vector3 in glass.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				var p := xf*vertex
				var j := bin_at(p.z)
				if p.y<lower[j].y:
					lower[j] = p
		for j in lower.size():
			if lower[j].is_finite() and lower[j].y<bounds.position.y+0.16:
				continue
			var lo := j-1
			var hi := j+1
			while lo>=0 and lower[lo].y>bounds.position.y+0.16:
				lo -= 1
			while hi<lower.size() and lower[hi].y>bounds.position.y+0.16:
				hi += 1
			if lo>=0 and hi<lower.size():
				lower[j] = lower[lo].lerp(lower[hi],float(j-lo)/(hi-lo))
			elif hi<lower.size() or lo>=0:
				lower[j] = lower[hi if hi<lower.size() else lo]
			else:
				lower[j] = Vector3(bounds.get_center().x+side*bounds.size.x*0.5,bounds.position.y,0)

	func bin_at(z: float) -> int:
		return clampi(int((z-pane.position.z)*48.0/pane.size.z),0,47)

	func owns(p: Vector3) -> bool:
		if p.x*side<0.46 or p.z<pane.position.z or p.z>pane.end.z:
			return false
		var edge := lower[bin_at(p.z)]
		return absf(p.x-edge.x)<0.081 and p.y>=edge.y-0.084 and p.y<=edge.y+0.039

	func append(a: Array, indices: PackedInt32Array, source: Transform3D, mat: Material) -> void:
		if indices.is_empty():
			return
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var xf := mount.transform.affine_inverse()*source
		var normal := xf.basis.inverse().transposed()
		for k in indices:
			if a[Mesh.ARRAY_TEX_UV]!=null:
				st.set_uv(a[Mesh.ARRAY_TEX_UV][k])
			st.set_normal((normal*a[Mesh.ARRAY_NORMAL][k]).normalized())
			st.add_vertex(xf*a[Mesh.ARRAY_VERTEX][k])
		st.index()
		st.set_material(mat)
		st.commit(trim)
		count += indices.size()/3

static func split(scene: Node3D, d: Dictionary) -> void:
	var openings: Array[Opening] = []
	for key in d.doors:
		var door := scene.find_child(d.code+"_"+key,true,false) as Node3D
		var glass := scene.find_child(d.code+"_Glass_"+key,true,false) as MeshInstance3D
		if door and glass:
			openings.append(Opening.new(door,glass,Fleet.box(d.nodes["Glass_"+key].box)))
	for role in ["BodyShell","Tub_and_shut_returns"]:
		var shell := scene.find_child(d.code+"_"+role,true,false) as MeshInstance3D
		if shell:
			_split_mesh(shell,openings)
	for o in openings:
		if not o.count:
			continue
		var node := MeshInstance3D.new()
		node.name = "Owned_Door_Trim"
		node.mesh = o.trim
		node.set_meta("door_card",true)
		o.mount.add_child(node)
		print("08B trim | ",o.mount.name," | triangles=",o.count)

static func _split_mesh(shell: MeshInstance3D, openings: Array[Opening]) -> void:
	var mesh := ArrayMesh.new()
	var changed := false
	for i in shell.mesh.get_surface_count():
		var a := shell.mesh.surface_get_arrays(i)
		var mat := shell.get_active_material(i)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		var owned := []
		for o in openings:
			owned.append(PackedInt32Array())
		var keep := PackedInt32Array()
		for j in range(0,idx.size(),3):
			var x := shell.transform*v[idx[j]]
			var y := shell.transform*v[idx[j+1]]
			var z := shell.transform*v[idx[j+2]]
			var p := (x+y+z)/3
			var owner := -1
			# Never reassign a long structural triangle spanning the aperture.
			if absf(p.x)>0.46 and p.y>0.60 and p.y<1.19 and maxf(x.y,maxf(y.y,z.y))-minf(x.y,minf(y.y,z.y))<0.095:
				for k in openings.size():
					if openings[k].owns(p):
						owner = k
						break
			if owner<0:
				keep.append(idx[j])
				keep.append(idx[j+1])
				keep.append(idx[j+2])
			else:
				owned[owner].append_array(idx.slice(j,j+3))
		if keep.size()!=idx.size():
			changed = true
			for k in openings.size():
				openings[k].append(a,owned[k],shell.transform,mat)
			if keep.is_empty():
				continue
			a[Mesh.ARRAY_INDEX] = keep
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
		mesh.surface_set_material(mesh.get_surface_count()-1,mat)
	if changed:
		shell.mesh = mesh
