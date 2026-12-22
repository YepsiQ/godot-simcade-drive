extends "res://addons/simcade_destruction/runtime08/interior.gd"

# Reuse 08A's original textured top and generated normal map. The upper
# metal lip follows its recessed perimeter. The sump tapers toward the tray.
func _deck_height() -> float:
	return 0.113

func _load_surface() -> void:
	super()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings := [Vector3(0.50,-0.022,0.50),Vector3(0.50,-0.061,0.50),
		Vector3(0.445,-0.096,0.445),Vector3(0.445,-0.236,0.445),Vector3(0.33,-0.335,0.34)]
	var corners := [Vector3(-1,1,1),Vector3(1,1,1),Vector3(1,1,-1),Vector3(-1,1,-1)]
	for j in rings.size()-1:
		for i in 4:
			var a: Vector3 = corners[i]
			var b: Vector3 = corners[(i+1)%4]
			for p in [a*rings[j],b*rings[j],b*rings[j+1],a*rings[j],b*rings[j+1],a*rings[j+1]]:
				st.add_vertex(p)
	for i in [0,1,2,0,2,3]:
		st.add_vertex(corners[i]*rings.back())
	st.generate_normals()
	st.index()
	st.set_material(Geo.finish(Color("59626a"),0.62,0.48))
	st.commit(carrier)

func install(car, root: Node3D) -> void:
	super(car,root)
	var unit: MeshInstance3D = car.bay
	unit.scale *= Vector3(0.88,0.74 if car.fleet.mechanics.mid else 1.0,0.84)
	unit.set_meta("rest",unit.transform)
	var native := root.find_child("*_PowerUnit",true,false) as MeshInstance3D
	if native and native!=unit:
		unit.set_meta("native",native.get_path())

func sync(car) -> void:
	var unit: MeshInstance3D = car.bay
	var visible_before := unit.visible
	super(car)
	if visible_before!=unit.visible:
		for old in car.structure.placeholder:
			old.visible = not unit.visible
		if unit.has_meta("native"):
			var native := unit.get_node_or_null(unit.get_meta("native"))
			if native:
				native.visible = not unit.visible
	if not unit.visible:
		return
	# Always evaluate from rest and the persisted four rail offsets.
	# Rear rails store positive shortening in the opposite direction.
	var rear: bool = car.fleet.mechanics.mid
	var rails: PackedVector4Array = car.kit.rear_rails if rear else car.structure.cage.rails
	var l := rails[0].lerp(rails[1],0.64)
	var r := rails[3].lerp(rails[2],0.64)
	var mid := (l+r)*0.5
	var direction := -1.0 if rear else 1.0
	var crush := clampf(maxf(l.z,r.z),0.0,0.52)
	var load := smoothstep(0.025,0.43,crush)
	var rest: Transform3D = unit.get_meta("rest")
	var turn := Vector3(direction*clampf(mid.y*0.55-crush*0.13,-0.12,0.12),
		direction*clampf((l.z-r.z)*0.36,-0.105,0.105),clampf((r.y-l.y)*0.66,-0.09,0.09))
	var shove := Vector3(clampf(mid.x*0.38,-0.05,0.05),clampf(mid.y*0.25,-0.018,0.015)-0.035*load,
		direction*minf(0.16,maxf(mid.z,crush*0.50)*0.43))
	var shape := Vector3(1.0-0.026*load,1.0-0.09*load,1.0-0.19*load)
	unit.transform = Transform3D(Basis.from_euler(turn)*rest.basis.scaled_local(shape),rest.origin+shove)
