extends RefCounted

const Part = preload("res://addons/simcade_destruction/body_part.gd")
const Field = preload("res://addons/simcade_destruction/dent_field.gd")
const Cage = preload("res://addons/simcade_destruction/crush_cage.gd")
const Liner = preload("res://addons/simcade_destruction/body_liners.gd")
# CF-05 street set. IDs, ownership, pivots and fixed nodes come from the
# factory manifests. These indices address GPU copies, never vehicle slots.
const FAMILIES := ["rear_street_sport","skirt_street_sport","spoiler_street_gt"]
const DOORS := ["FL","FR","RL","RR"]
var parts: Array[Part] = []
var doors: Array[Part] = []
var slots := {}
var rear: Part
var trunk: Part
var spoiler: Part
var liners := Liner.new()
var rear_rails := PackedVector4Array()
var bends := Vector4.ZERO
var sides := PackedVector2Array([Vector2.ZERO,Vector2.ZERO,Vector2.ZERO,Vector2.ZERO])
var _mounts := {}
var _shell: Array[ShaderMaterial] = []
var _materials: Array[ShaderMaterial] = []
var _rigid := {}
var _enabled := true
var _field: Field
var _plastic: Field

func setup(root: Node3D, yard: Node3D, code: String, use_mod: bool, live: Field, plastic: Field,
		base: String, loader: Callable, rig := {}) -> bool:
	_field = live
	_plastic = plastic
	var api := load("res://addons/simcade_mods/modular_slot_controller.gd") as GDScript
	if not api:
		return false
	for contract_file in ["modfactory_rear_bumper_contract.json", "modfactory_side_spoiler_contract.json"]:
		var path := base.path_join(contract_file)
		var contract = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not contract is Dictionary or contract.get("schema_version") != "simcade_part_contract_v1":
			return false
		for spec: Dictionary in contract.parts:
			if spec.vehicle_code!=code or spec.layout_family not in FAMILIES:
				continue
			if not (spec.detachable and spec.deformable_skin and spec.single_active_assembly_enforced) or spec.exclusive_slot_policy!="remove_replaced_from_scene_tree":
				return false
			var parent := root if root.name==StringName(spec.mount_parent) else root.find_child(spec.mount_parent,true,false) as Node3D
			var stock: Node3D
			if not parent or slots.has(spec.slot_id):
				return false
			if spec.replaces_stock_node:
				stock = root.find_child(spec.replaces_stock_node,true,false)
				if not stock or stock.get_parent()!=parent:
					return false
			var fixed: Array[Node3D] = []
			for label: String in spec.fixed_body_nodes_separate:
				var piece := root.find_child(label,true,false) as Node3D
				if not piece or piece==stock:
					return false
				fixed.append(piece)
			var ctrl = api.new()
			slots[spec.slot_id] = ctrl
			ctrl.setup(spec.slot_id,code,parent,stock,yard,fixed,Vector3.ZERO,Vector3.ZERO)
			if use_mod:
				var scene := loader.call(base.path_join(spec.part_id + ".glb")) as Node3D
				if not scene:
					return false
				ctrl.register_mod_variant(spec.part_id,spec.style_id,scene,int(spec.triangles))
			ctrl.equip_variant(1 if use_mod else 0)
			var node := ctrl.get_active_variant().node as Node3D
			var pivot: Array = spec.local_pivot_godot_m
			if not ctrl.audit_contract().passed or (use_mod and not node):
				return false
			if node and node.position.distance_to(Vector3(pivot[0],pivot[1],pivot[2]))>0.0006:
				return false
			print("02 slot | ",spec.slot_id," | ",ctrl.get_active_variant().id," | active=",ctrl.count_slot_nodes_in_parent())
	if not rig.is_empty():
		# Riveted stock panels without a mod variant use the very same controller.
		for key in ["RearBumper","SideSkirt_L","SideSkirt_R"]:
			if slots.has(key):
				continue
			var stock := root.get_node_or_null(code+"_"+key) as Node3D
			if not stock:
				return false
			var ctrl = api.new()
			var fixed: Array[Node3D] = []
			ctrl.setup(key,code,root,stock,yard,fixed,Vector3.ZERO,Vector3.ZERO)
			slots[key] = ctrl
			ctrl.equip_variant(0)
			if not ctrl.audit_contract().passed:
				return false
	elif slots.size()!=4:
		return false
	rear = _attach(slots.RearBumper.get_active_variant().node,slots.RearBumper,Part.Kind.REAR)
	trunk = _attach(root.get_node(code+"_TrunkLid"),null,Part.Kind.LID)
	var keys: Array = ["Door_FL","Door_FR","Door_RL","Door_RR"] if rig.is_empty() else rig.doors
	for key in keys:
		doors.append(_attach(root.get_node(code+"_"+key),null,Part.Kind.DOOR))
	for key in ["SideSkirt_L","SideSkirt_R"]:
		_attach(slots[key].get_active_variant().node,slots[key],Part.Kind.SKIRT)
	if slots.has("Spoiler") and slots.Spoiler.get_active_variant().node:
		spoiler = _attach(slots.Spoiler.get_active_variant().node,slots.Spoiler,Part.Kind.SPOILER)
	elif not rig.is_empty() and rig.lip!="":
		var lip := root.find_child(code+"_"+rig.lip,true,false) as Node3D
		if not lip:
			return false
		if lip.get_parent()!=trunk.mount:
			lip.reparent(trunk.mount,true)
		spoiler = _attach(lip,null,Part.Kind.SPOILER)
	if not rig.is_empty():
		var names: Array = ["RearBumper","TrunkLid"]+keys+["SideSkirt_L","SideSkirt_R",rig.lip]
		for i in parts.size():
			preload("res://addons/simcade_destruction/fleet_adapter.gd").fit_assembly(parts[i],rig,names[i],root)
	rear_rails.resize(4)
	return live.textures.size()==parts.size()+3 and plastic.textures.size()==live.textures.size()

func _attach(node: Node3D, controller: RefCounted, kind: Part.Kind) -> Part:
	var panel := Part.new(node,controller,3+parts.size(),kind,_plastic)
	_mounts[node] = panel
	parts.append(panel)
	return panel

func is_plastic(mesh: MeshInstance3D) -> bool:
	var part := _mounts.get(mesh) as Part
	return part and part.kind in [Part.Kind.REAR,Part.Kind.SKIRT]

func bind(mesh: MeshInstance3D, mats: Array[ShaderMaterial]) -> void:
	var part := _mounts.get(mesh) as Part
	var name := String(mesh.name)
	var kind := 0
	if part:
		part.materials.append_array(mats)
		match part.kind:
			Part.Kind.LID: kind = 1
			Part.Kind.DOOR: kind = 2
			Part.Kind.SKIRT: kind = 3
			Part.Kind.REAR: kind = 4
			Part.Kind.SPOILER: kind = 5
	elif _mounts.has(mesh.get_parent()):
		# Mirrors move with the door. Their glass and housing stay rigid.
		var owner_part := _mounts[mesh.get_parent()] as Part
		owner_part.materials.append_array(mats)
		kind = 2 if mesh.has_meta("door_card") else 7
		part = owner_part
	elif name.ends_with("_BodyShell") or name.contains("_Fender_R"):
		kind = 6
		_shell.append_array(mats)
	elif name.contains("_Taillight_") or name.contains("_Exhaust_"):
		kind = 7
		_rigid[mesh] = mesh.transform
	else:
		return
	for m in mats:
		m.set_shader_parameter("body02",true)
		m.set_shader_parameter("piece",kind)
		if kind==2:
			m.set_shader_parameter("door_limits",Vector2(part.region.position.z,part.region.end.z))
	_materials.append_array(mats)

func show_full(active: bool) -> void:
	_enabled = active
	for m in _materials:
		m.set_shader_parameter("body02",active)
	_update_lights()

func _update_lights() -> void:
	for node: Node3D in _rigid:
		var start: Transform3D = _rigid[node]
		if not _enabled:
			node.transform = start
			continue
		var sign_x := signf(start.origin.x)
		var a := rear_rails[0 if sign_x<0 else 3]
		var b := rear_rails[1 if sign_x<0 else 2]
		var tip := a.lerp(b,0.32)
		var exhaust := start.origin.y<0.3
		var yaw := clampf(sign_x*(a.z-b.z)/0.52,-0.39,0.39)
		var rot := Vector3(tip.z*0.38,yaw,sign_x*tip.z*0.41)
		var delta := Vector3(tip.x,tip.y-tip.z*0.13,-tip.z)
		if exhaust:
			rot *= 0.35
			delta.y *= 0.3
		node.transform = Transform3D(Basis.from_euler(rot)*start.basis,start.origin+delta)

func _read_frame(cage: Cage, fold: float) -> void:
	for x in 4:
		var tip := cage.offset(92+x).lerp(cage.offset(88+x),0.45)
		var squeeze := clampf(-tip.z,0.0,0.365)
		var old := rear_rails[x]
		var growth := maxf(0,squeeze-old.z)/maxf(0.0001,squeeze)
		var last_segment := maxf(0.0,cage.offset(80+x).z-tip.z)
		var crease := clampf(0.48+0.24*last_segment/maxf(0.01,squeeze)+tip.x*0.33,0.44,0.77)
		rear_rails[x] = Vector4(clampf(tip.x,-0.12,0.12),clampf(tip.y,-0.085,0.085),squeeze,lerpf(old.w,crease,growth))
		bends[x] = lerpf(bends[x],fold,growth)
	_update_lights()
	liners.update_rear(rear_rails)

func _publish() -> void:
	for m in _shell:
		m.set_shader_parameter("tail",rear_rails)
		m.set_shader_parameter("tail_fold",bends)
	for part in parts:
		if part.state==Part.State.DETACHED or part.carried:
			continue
		for m in part.materials:
			if part.kind==Part.Kind.DOOR:
				m.set_shader_parameter("door_dent",part.dent)
			else:
				m.set_shader_parameter("tail",rear_rails)
				m.set_shader_parameter("tail_fold",bends)

func _load_doors(cage: Cage, p: Vector3, n: Vector3, depth: float, folds: float) -> void:
	for i in doors.size():
		var door := doors[i]
		var weight := door.load_factor(p,n)
		if weight<0.01:
			continue
		var side_index := 0 if door.side<0.0 else 1
		var support := cage.offset(52+side_index*3)
		var pressure := maxf(0.0,-door.side*support.x)
		var amount := minf(0.166,weight*depth*0.52+pressure*0.26)
		var prev := door.dent
		var blend := amount/maxf(0.0001,prev.z+amount)
		var center := p.clamp(door.region.position,door.region.end)
		door.dent = Vector4(lerpf(prev.x,center.z,blend),lerpf(prev.y,center.y,blend),
			minf(0.17,prev.z+amount),lerpf(prev.w,folds,blend))
		var k := 1 if i<2 else 3
		if doors.size()==2:
			sides[2][side_index] = minf(0.145,maxf(sides[2][side_index],door.dent.z*0.77))
		sides[k][side_index] = minf(0.145,maxf(sides[k][side_index],door.dent.z*0.83))
		for j in [k-1,k+1]:
			if j<sides.size():
				sides[j][side_index] = maxf(sides[j][side_index],sides[k][side_index]*0.32)

func apply_hit(cage: Cage, p: Vector3, n: Vector3, energy: float, depth: float, folds: float,
		threshold: float, car: RigidBody3D, yard: Node3D) -> void:
	_read_frame(cage,folds)
	_load_doors(cage,p,n,depth,folds)
	_publish()
	# Resolve the spoiler's own mounts first. If they hold, it stays on
	# its parent lid, including when that lid leaves the body.
	if spoiler:
		spoiler.strike(p,n,energy,threshold,car,_field,yard)
	for part in parts:
		if part!=spoiler:
			part.strike(p,n,energy,threshold,car,_field,yard)
	if spoiler and not spoiler.carried and spoiler.state!=Part.State.DETACHED and trunk.state==Part.State.DETACHED:
		spoiler.carried = true
		for m in spoiler.materials:
			m.set_shader_parameter("dents",_field.textures[trunk._snapshot_index])
			m.set_shader_parameter("plastic_field",_plastic.textures[trunk._snapshot_index])

func step(dt: float, apparent: Vector3, speed: float) -> void:
	for part in parts:
		part.step(dt,apparent,speed)

func repair() -> void:
	for part in parts:
		part.repair(_field)
	sides.fill(Vector2.ZERO)
	bends = Vector4.ZERO
	rear_rails.fill(Vector4(0,0,0,0.64))
	_publish()
	_update_lights()
	liners.update_rear(rear_rails)

func close() -> void:
	for controller in slots.values():
		controller.free_offtree_nodes()
