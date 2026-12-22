extends Node3D

const Fleet = preload("res://addons/simcade_destruction/fleet_adapter.gd")
var pool
var parking: Node3D
var lod := 0
var _elapsed08 := 0.0
var assets
var bay: MeshInstance3D
var lid
var fleet := {}
var rig := {}
var hood_slot
var code := "CF_05"

const MechanicalFX = preload("res://addons/simcade_destruction/mechanical_fx.gd")
const Mechanics = preload("res://addons/simcade_destruction/wheel_damage.gd")
const Surfaces = preload("res://addons/simcade_destruction/material_damage.gd")
const Kit = preload("res://addons/simcade_destruction/body_kit.gd")
const Structure = preload("res://addons/simcade_destruction/front_structure.gd")
const Drive = preload("res://addons/simcade_destruction/impact_body.gd")
const Profile = preload("res://addons/simcade_drive/vehicle_profile.gd")
const SlotController = preload("res://addons/simcade_mods/front_bumper_slot_controller.gd")
const Part = preload("res://addons/simcade_destruction/assembly.gd")
const Field = preload("res://addons/simcade_destruction/dent_field.gd")
const SkinBinder = preload("res://addons/simcade_destruction/skin.gd")
const STOCK := "res://demo/assets/vehicles/CF_05.glb"
const EXPORTS := "res://demo/assets/kits/"
const RADIUS := Drive.Suspension.RADIUS

class Settings:
	var enabled := true
	var severity := 1.0
	var crush := 1.0
	var threshold := 1.0
	var modern := false
	var full := false
	var materials := false
	var advanced := false
	var collision_lab := false
	var fleet_lab := false
	var full_fleet := false
	var final_lab := false
	var sounds
	var sensitivity := 0.28
	var crash_volume := 1.0
	var crush_volume := 1.0
	var glass_volume := 1.0
	var debris_volume := 1.0
	var environment_volume := 1.0
	var fx_density := 1.0
	var mechanical := false
	var system_gain := 1.0
	var engine_loss := 1.0
	var heat_rate := 1.0
	var drive_loss := 1.0
	var brake_loss := 1.0
	var rack_offset := 1.0
	var durability := 1.0
	var debris_gain := 1.0
	var fault_gain := 1.0
	var light_loss := 1.0
	var contact_fault := 1.0
	var mechanical_gain := 1.0
	var grip_loss := 1.0
	var misalignment := 1.0
	var spring_loss := 1.0
	var glass_strength := 1.0
	var paint_strength := 1.0
	var scratch_density := 1.0
	var lamp_strength := 1.0
	var glass_on := true
	var paint_on := true
	var scratches_on := true
	var lamps_on := true
	var chips_on := true
	var front_gain := 1.0
	var side_gain := 1.0
	var rear_gain := 1.0
	var target_kmh := 95.0
	var folds := 1.0
	var stiffness := 1.0
	var duel := 1.0
	var cones := 1.0

	# Incoming visual/structural energy is untouched. Both 04 and 05
	# subtract a 5 kJ preload internally, so add it back only above the gate.
	func mechanical_input(kj: float) -> float:
		if not collision_lab:
			return kj
		if kj<=30.0 or sensitivity<=0.0:
			return 0.0
		var transfer := 0.10+0.90*smoothstep(32.0,220.0,kj)
		return 5.0+(kj-30.0)*transfer*sensitivity

var surfaces: Surfaces
var wheels: Mechanics
var engine_fx: MechanicalFX
var body := Drive.new()
var field := Field.new()
var structure: Structure
var kit: Kit
var last_transfer := 0.0
var camera_kick := Vector3.ZERO
var slot := SlotController.new()
var model: Node3D
var bumper: Part
var hood: Part
var modified := false
var contact_events := 0
var vehicle_hits := {}
var last_energy := 0.0
var last_closing := 0.0
var last_point := Vector3.ZERO
var last_direction := Vector3.ZERO
var hit_age := 100.0
var _reverse_time := 0.0
var _previous_velocity := Vector3.ZERO
var _knuckles: Array[Node3D] = []
var _wheels: Array[Node3D] = []
var _hubs: Array[Vector3] = []

static func source(name_in_project: String) -> String:
	if name_in_project.begins_with("res://"):
		return ProjectSettings.globalize_path(name_in_project)
	return ProjectSettings.globalize_path("res://" + name_in_project)

static func load_glb(path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(source(path), state) != OK:
		return null
	return doc.generate_scene(state) as Node3D

static func contract() -> Dictionary:
	var data = JSON.parse_string(FileAccess.get_file_as_string(source(EXPORTS + "destructionlab_part_contract.json")))
	if not data is Dictionary or data.get("schema_version") != "simcade_part_contract_v1":
		return {}
	for part: Dictionary in data.parts:
		if part.vehicle_code == "CF_05" and part.slot_id == SlotController.SLOT_ID and part.layout_family == "design05_street":
			if part.exclusive_slot_policy == "remove_replaced_from_scene_tree" and part.single_active_assembly_enforced and part.detachable and part.deformable_skin and part.oem_lock_self_contained:
				return part
	return {}

func asset(path: String) -> Node3D:
	return assets.variant(path,load_glb) if assets else load_glb(path)

func build(scene: Node3D, spec: Dictionary, use_mod: bool, skin: SkinBinder, modern := false, full := false) -> bool:
	modified = use_mod
	code = spec.vehicle_code
	# Driver owns the one Jolt body, its stock spec and the 07 suspension.
	model = scene
	body.add_child(model)
	var root := model.find_child(spec.mount_parent, true, false) as Node3D
	if not root:
		return false
	var stock := root.get_node_or_null(NodePath(spec.replaces_stock_node)) as Node3D
	if not stock:
		return false
	var fixed: Array[String] = []
	fixed.assign(spec.fixed_body_nodes_separate)
	slot.setup(spec.vehicle_code, root, stock, get_parent(), fixed)
	var front_mod: bool = modified and (fleet.is_empty() or fleet.mods.has("FrontBumper"))
	if front_mod:
		var variant := asset(EXPORTS + spec.part_id + ".glb" if fleet.is_empty() else fleet.mods.FrontBumper.model)
		if not variant:
			return false
		var materials: Array[String] = []
		slot.register_mod_variant(spec.part_id, spec.style_id, variant, null, int(spec.triangles), materials)
	slot.equip_variant(1 if front_mod else 0)
	var active := slot.get_active_variant().node as Node3D
	var pivot: Array = spec.local_pivot_godot_m
	var audit := slot.audit_destruction_contract()
	if not audit.passed or fixed.size() != slot.fixed_body_nodes.size() or active.position.distance_to(Vector3(pivot[0], pivot[1], pivot[2])) > 0.0005:
		return false
	print("Slot | ", active.get_meta("part_id"), " | active=", audit.root_slot_count, " | pivot error mm=", audit.pivot_err_mm)
	bumper = Part.new(active, slot)
	var hood_node := root.get_node(code+"_Hood") as Node3D
	if not fleet.is_empty() and fleet.mods.has("Hood"):
		var socket := Fleet.contract(fleet,"Hood",source)
		if socket.is_empty() or socket.replaces_stock_node!=String(hood_node.name) or socket.mount_parent!=String(root.name):
			return false
		hood_slot = load("res://addons/simcade_mods/modular_slot_controller.gd").new()
		var fixed_hood: Array[Node3D] = []
		hood_slot.setup(socket.slot_id,code,root,hood_node,get_parent(),fixed_hood,Vector3.ZERO,Vector3.ZERO)
		if modified:
			var scene_hood := asset(fleet.mods.Hood.model)
			if not scene_hood:
				return false
			hood_slot.register_mod_variant(socket.part_id,socket.style_id,scene_hood,int(socket.triangles))
		hood_slot.equip_variant(1 if modified else 0)
		var previous := hood_node
		hood_node = hood_slot.get_active_variant().node
		if not hood_slot.audit_contract().passed or hood_node.position.distance_to(Fleet.vec(socket.hinge_pivot_godot_m))>0.0006:
			return false
		var index := slot.fixed_body_nodes.find(previous)
		if index>=0:
			slot.fixed_body_nodes[index] = hood_node
	hood = Part.new(hood_node)
	hood._controller = hood_slot
	if not rig.is_empty():
		Fleet.fit_assembly(bumper,rig,"FrontBumper",root)
		Fleet.fit_assembly(hood,rig,"Hood",root)
	if modern:
		structure = Structure.new()
		structure.field.managed = pool!=null
		structure.setup(root,hood,bumper,field.textures.size()-1,rig)
	if full:
		structure.cage.full_body = true
		kit = Kit.new()
		if not kit.setup(root,get_parent(),spec.vehicle_code,modified,field,structure.field,"res://demo/assets/kits/",asset,rig):
			return false
	var paint := Color("ff652f") if modified else Color("39b8cc")
	for mesh: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if structure and structure.support_mesh(mesh):
			continue
		var label := String(mesh.name)
		if label.contains("Interior") or label.ends_with("_PowerUnit") or label.contains("_Tire_") or label.contains("_Wheel_") or label.contains("_Brake") or label.contains("_Glass_"):
			continue
		var front := mesh == active or active.is_ancestor_of(mesh)
		var rest := model.global_transform.affine_inverse() * mesh.global_transform
		var mats := skin.bind_mesh(mesh, rest, field, paint, front or label.ends_with("RearBumper") or (kit!=null and kit.is_plastic(mesh)))
		if structure:
			structure.bind(mesh,mats)
		if kit:
			kit.bind(mesh,mats)
		if front:
			bumper.materials.append_array(mats)
		elif mesh == hood.mount or hood.mount.is_ancestor_of(mesh):
			hood.materials.append_array(mats)
	if kit:
		var improved: bool = assets!=null and assets.interior!=null
		kit.liners.build(root,kit.doors,rig,improved)
		if improved:
			assets.interior.install(self,root)
		for card in kit.liners.cards:
			var rest := model.global_transform.affine_inverse()*card.global_transform
			var mats := skin.bind_mesh(card,rest,field,paint,false)
			structure.bind(card,mats)
			kit.bind(card,mats)
	for corner: String in ["FL", "FR", "RL", "RR"]:
		var joint := root.get_node("Pivot_Knuckle_" + corner) as Node3D
		_knuckles.append(joint)
		_wheels.append(joint.get_node("Pivot_Wheel_" + corner))
		_hubs.append(joint.position - Vector3.UP*RADIUS)
	return not bumper.materials.is_empty() and not hood.materials.is_empty()

func tick(dt: float, settings: Settings) -> void:
	camera_kick *= exp(-dt*10.0)
	var t := body.telemetry
	hit_age += dt
	var acceleration := (body.linear_velocity - _previous_velocity) / dt
	_previous_velocity = body.linear_velocity
	var apparent := body.global_basis.transposed() * (Vector3.DOWN*9.8 - acceleration)
	for hit in body.pending:
		if not is_instance_valid(hit.other):
			continue
		if hit.other.has_method("struck"):
			hit.other.struck(body.global_basis * -hit.normal, hit.closing, body.to_global(hit.point),settings.cones,body.mass)
		if settings.enabled and settings.severity > 0.0 and hit.energy_kj > 2.5:
			apply_contact(hit,settings)
		elif settings.sounds:
			settings.sounds.car_contact(body,hit,0.0)
	body.pending.clear()
	if surfaces:
		if settings.enabled and not body.rubs.is_empty():
			var inverse := model.transform.affine_inverse()
			for rub in body.rubs:
				surfaces.scrape(inverse*rub.point,inverse.basis*rub.shear,settings)
		if settings.sounds:
			for rub in body.rubs:
				var pos := body.to_global(rub.point)
				settings.sounds.slide(body,pos,rub.shear.length(),body.mass)
				if lod<2:
					engine_fx.rubbing(pos,rub.shear.length())
		body.rubs.clear()
		if lod<2:
			surfaces.chips.step(dt)
		if lod>0 and Engine.get_physics_frames()%(6 if lod==1 else 18)==0:
			surfaces.wear.flush()
		for lens in surfaces.circuits:
			lens.update_light(dt)
	bumper.step(dt, apparent, t.forward_mps)
	hood.step(dt, apparent, t.forward_mps)
	if kit:
		kit.step(dt,apparent,t.forward_mps)
	if bay:
		assets.interior.sync(self)
	if engine_fx and lod<2:
		_elapsed08 += dt
		if lod==0 or _elapsed08>=0.05:
			engine_fx.step(self,_elapsed08)
			_elapsed08 = 0

func detail(level: int, legacy: bool) -> void:
	field.postponed = level>0 and not legacy
	if not field.postponed and not field._waiting.is_empty():
		field.flush()
	if lod==level:
		return
	lod = level
	surfaces.lod = level
	surfaces.wear.set_lod(level)
	if level==2:
		surfaces.chips.clear()
		engine_fx.clear()
		_elapsed08 = 0
	for lens in surfaces.circuits:
		lens.lamp.visible = level<2

func apply_contact(hit: Drive.Hit, config: Settings) -> void:
	if config.enabled and hit.energy_kj>2.5:
		_dent(hit,config)

func _dent(hit: Drive.Hit, settings: Settings) -> void:
	var inverse := model.transform.affine_inverse()
	last_point = inverse * hit.point
	last_direction = (inverse.basis * (hit.normal - 0.21 * (hit.shear / hit.closing).limit_length(1.0))).normalized()
	contact_events += 1
	if hit.other.has_method("prior_velocity"):
		var peer := hit.other.get_instance_id()
		vehicle_hits[peer] = int(vehicle_hits.get(peer,0))+1
	last_energy = hit.energy_kj
	last_closing = hit.closing
	hit_age = 0.0
	var energy := hit.energy_kj * settings.severity
	var radius := clampf(0.54 + 0.049*sqrt(energy), 0.56, 1.38)
	var depth := clampf((sqrt(energy)-0.95) * 0.024 * settings.crush, 0.0, 0.49)
	if kit:
		var end_gain := settings.front_gain if last_point.z<0.0 else settings.rear_gain
		var end_weight := smoothstep(0.8,1.62,absf(last_point.z))
		if not rig.is_empty():
			var zone: Array = rig.zones.front if last_point.z<0 else rig.zones.rear
			end_weight = smoothstep(minf(absf(zone[0]),absf(zone[1])),maxf(absf(zone[0]),absf(zone[1])),absf(last_point.z))
		var gain := lerpf(settings.side_gain,end_gain,end_weight)
		depth = minf(depth*gain,0.49)
	if settings.sounds:
		settings.sounds.car_contact(body,hit,depth)
	field.stamp(last_point, last_direction, radius, depth, inverse.basis * hit.span_axis, minf(2.0, energy/78.0))
	var stiffness := settings.stiffness*(1.0 if rig.is_empty() else float(rig.stiffness))
	if structure:
		structure.strike(last_point,last_direction,radius,depth,inverse.basis*hit.span_axis,
			minf(2.0,energy/78.0),stiffness,settings.folds)
	if wheels:
		wheels.strike(last_point,last_direction,inverse.basis*hit.span_axis,settings.mechanical_input(energy))
	if surfaces:
		surfaces.hit(last_point,last_direction,inverse.basis*hit.span_axis,inverse.basis*hit.shear,energy,settings)
	for part: Part in [bumper, hood]:
		part.strike(last_point, last_direction, energy, settings.threshold, body, field, get_parent())
	if kit:
		kit.apply_hit(structure.cage,last_point,last_direction,energy,depth/pow(stiffness,0.63),
			settings.folds,settings.threshold,body,get_parent())
		body.fit_nose(structure.cage.rails,bumper.state==Part.State.DETACHED,kit.rear_rails,kit.sides,
			kit.rear.state==Part.State.DETACHED)
	elif structure and last_point.z < -0.8:
		body.fit_nose(structure.cage.rails,bumper.state == Part.State.DETACHED)
	if body.systems:
		body.systems.strike(self,last_point,last_direction,inverse.basis*hit.span_axis,settings.mechanical_input(energy))
	if wheels:
		# Detached panels can hit the other car and furniture. Exclude the
		# parent to prevent a fresh separation wedging in its own hull.
		for part in [bumper,hood]+kit.parts:
			var loose: RigidBody3D = part.debris
			if loose and loose.collision_mask==1:
				loose.add_collision_exception_with(body)
				loose.collision_mask = 1|2|8
				if settings.sounds:
					var family := "plastic" if loose.mass<10.0 else "body"
					loose.observe(settings.sounds,family)
					settings.sounds.release(loose,family,energy)
	print("Hit | ", name, " | ", snappedf(last_closing, 0.1), " m/s | ", snappedf(last_energy, 0.1),
		" kJ | p=", last_point.snapped(Vector3.ONE*0.01), " n=", last_direction.snapped(Vector3.ONE*0.01),
		" | ", Part.LABEL[bumper.state], " / ", Part.LABEL[hood.state])

func get_motor_audio_telemetry() -> Dictionary:
	return body.systems.snapshot() if body.systems else {}

func repair() -> void:
	if body.systems:
		body.systems.reset()
		engine_fx.clear()
	body.pending.clear()
	body.rubs.clear()
	if wheels:
		wheels.reset()
	if surfaces:
		surfaces.reset()
	bumper.repair(field)
	hood.repair(field)
	if kit:
		kit.repair()
	if bay:
		assets.interior.sync(self)
	field.clear()
	if structure:
		structure.reset()
		body.restore_nose()
	last_transfer = 0.0
	camera_kick = Vector3.ZERO
	contact_events = 0
	vehicle_hits.clear()
	last_energy = 0
	last_closing = 0
	hit_age = 100.0

func reset_at(pos: Vector3, yaw: float, preserve_damage := false) -> void:
	if not preserve_damage:
		repair()
	var pose := Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP*(RADIUS + 0.012))
	body.reset_history()
	body.global_transform = pose
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.reset_to(pose)
	model.transform = Transform3D(Basis.IDENTITY, Vector3.DOWN*RADIUS)
	body.reset_physics_interpolation()
	_reverse_time = 0
	_previous_velocity = Vector3.ZERO

func ready_fields() -> bool:
	return field.ready and (not structure or structure.field.ready) and (not surfaces or surfaces.wear.ready)

func failed_fields() -> bool:
	return field.failed or (structure and structure.field.failed) or (surfaces and surfaces.wear.failed)

func _exit_tree() -> void:
	if surfaces:
		surfaces.wear.close()
	if kit:
		kit.close()
	if structure:
		structure.field.close()
	if hood_slot:
		hood_slot.free_offtree_nodes()
	slot.free_offtree_nodes()
	field.close()
