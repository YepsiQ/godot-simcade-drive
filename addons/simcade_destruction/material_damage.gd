extends RefCounted

const Pane = preload("res://addons/simcade_destruction/fracture.gd")
const Chips = preload("res://addons/simcade_destruction/glass_chips.gd")
const Wear = preload("res://addons/simcade_destruction/wear_field.gd")
var wear := Wear.new()
var circuits: Array[Pane] = []
var chips := Chips.new()
var panes: Dictionary[String,Pane] = {}
var panels: Array[PanelMap] = []
var _paints: Array[ShaderMaterial] = []
var _model: Node3D
var _body: RigidBody3D
var lod := 0
var rubs := 0
var rig := {}

# Indices here are internal atlas coordinates. The existing ModFactory
# controllers own every part and the original transforms, including swaps.
class PanelMap:
	var node: Node3D
	var box: AABB
	var tile: int
	var axis: int
	var offset: Vector2
	var extent: Vector2

	func project(p: Vector3) -> Vector2:
		match axis:
			1: return Vector2(p.z,p.y)
			2: return Vector2(p.x,p.z)
		return Vector2(p.x,p.y)

	func _init(owner: Node3D, region: AABB, index: int, plane: int) -> void:
		node = owner
		box = region
		tile = index
		axis = plane
		offset = project(box.position)
		extent = project(box.size).max(Vector2(0.02,0.02))

	func layout() -> Vector4:
		return Vector4(offset.x,offset.y,extent.x,extent.y)

func setup(car, settings) -> bool:
	rig = car.rig
	_model = car.model
	_body = car.body
	car.body.monitor_rubs = true
	car.add_child(chips)
	wear.managed = car.pool!=null
	wear.start()
	var shader := Shader.new()
	shader.code = FileAccess.get_file_as_string("res://addons/simcade_destruction/fracture.gdshader")
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://addons/simcade_destruction/light_part_contract.json"))
	if spec.get("schema_version")!="destructionlab_lights_v1" or spec.attachment!="rigid_housing":
		return false
	var owners: Array = [car.bumper,car.hood]+car.kit.parts
	var inverse := _model.global_transform.affine_inverse()
	for mesh: MeshInstance3D in _model.find_children("*","MeshInstance3D",true,false):
		var rest := inverse*mesh.global_transform
		var label := String(mesh.name)
		var slot := String(mesh.get_meta("slot_id",""))
		var light := {}
		for entry: Dictionary in spec.parts:
			if slot==entry.slot_id or label==entry.node or label==car.code+"_"+entry.slot_id:
				light = entry
				break
		if not light.is_empty() or label.contains("_Glass_"):
			var pane: Pane
			var key := label.get_slice("_Glass_",1) if light.is_empty() else String(light.slot_id)
			if key in ["Door_L","Door_R"]:
				key = "Door_F"+key.right(1)
			var front: bool = light.get("end","")=="front"
			for i in mesh.mesh.get_surface_count():
				var src := mesh.mesh.surface_get_material(i) as StandardMaterial3D
				if not src:
					continue
				var name := src.resource_name
				if (light.is_empty() and name=="M_Glass_OEM") or (not light.is_empty() and name.begins_with(spec.lens_prefix)):
					if not pane:
						var kind := Pane.Type.LAMINATE if key=="Windshield" else Pane.Type.TEMPERED
						pane = Pane.new(mesh,rest,kind if light.is_empty() else Pane.Type.LENS,key,randi())
						panes[key] = pane
					pane.bind_surface(i,src,shader)
			if pane and not light.is_empty():
				pane.strength = light.strength
				for i in mesh.mesh.get_surface_count():
					var mat := mesh.get_surface_override_material(i) as ShaderMaterial
					if not mat or mat.shader==shader:
						continue
					mat.set_shader_parameter("rigid_optic",true)
					var name := mesh.mesh.surface_get_material(i).resource_name
					if name.begins_with(spec.emitter_prefix):
						pane.bind_emitter(mat,name,front)
				pane.attach_light(front)
				if settings.advanced:
					pane.connect_circuit(settings)
					circuits.append(pane)
			continue
		var tile := -1
		for index in owners.size():
			var mount: Node3D = owners[index].mount
			if mesh==mount:
				tile = index
				if car.kit.doors.size()==2 and tile>=6:
					tile += 2
				break
		if label.contains("_Fender_R"):
			tile = 13 if label.ends_with("L") else 14
		if label.contains("_Fender_F"):
			tile = 11 if label.ends_with("L") else 12
		if label.ends_with("_BodyShell"):
			tile = 13
		if tile>=0:
			_bind_paint(mesh,rest*mesh.get_aabb(),tile)
	print("03 | ",car.name," | panes ",panes.keys()," | wear tiles ",panels.size())
	for key in ["Windshield","Rear","Door_FL","Door_FR","Door_RL","Door_RR","Headlight_L","Headlight_R","Taillight_L","Taillight_R"]:
		if key in ["Door_RL","Door_RR"] and car.kit.doors.size()==2:
			continue
		if not panes.has(key):
			return false
	sync(settings)
	return panels.size()>=owners.size()+5

func _bind_paint(mesh: MeshInstance3D, box: AABB, index: int) -> void:
	var axis := 0 if index in [0,2] else 2 if index in [1,3,10] else 1
	if index==13 and mesh.name.ends_with("_BodyShell") and rig.is_empty():
		box = AABB(Vector3(-0.96,0.14,-0.88),Vector3(0.46,0.95,3.07))
	var shell := index==13 and mesh.name.ends_with("_BodyShell")
	var w := 0.96 if rig.is_empty() else float(rig.sizes.width)*0.5+0.04
	var h := 1.09 if rig.is_empty() else float(rig.zones.belt)+0.10
	if shell and not rig.is_empty():
		box = AABB(Vector3(-w,0.10,rig.zones.side[0]),Vector3(w*0.49,h-0.10,rig.zones.rear[1]-rig.zones.side[0]))
	var panel := PanelMap.new(mesh,box,index,axis)
	var roof: PanelMap
	if shell:
		# Opposite rear quarters and roof must never mirror a side strike.
		panels.append(PanelMap.new(mesh,AABB(Vector3(-box.end.x,box.position.y,box.position.z),panel.box.size),14,axis))
		roof = PanelMap.new(mesh,AABB(Vector3(-0.80,1.09,-0.87),Vector3(1.6,0.40,2.58)),15,2)
		if not rig.is_empty():
			var area := AABB(Vector3(-w*0.81,h,rig.zones.side[0]),Vector3(w*1.62,rig.sizes.height-h+0.10,rig.zones.side[1]-rig.zones.side[0]+0.52))
			roof = PanelMap.new(mesh,area,15,2)
		panels.append(roof)
	panels.append(panel)
	for i in mesh.mesh.get_surface_count():
		var mat := mesh.get_surface_override_material(i) as ShaderMaterial
		if not mat:
			continue
		var name := mesh.mesh.surface_get_material(i).resource_name
		if not (name.begins_with("M_Paint_") or name.begins_with("M_Carbon") or name.begins_with("M_Black_")):
			continue
		mat.set_shader_parameter("wear_tex",wear.texture)
		mat.set_shader_parameter("wear_slot",index)
		mat.set_shader_parameter("wear_layout",panel.layout())
		mat.set_shader_parameter("wear_axis",axis)
		mat.set_shader_parameter("black_trim",name.begins_with("M_Black_"))
		if roof:
			mat.set_shader_parameter("roof_layout",roof.layout())
			mat.set_shader_parameter("roof_line",h)
		_paints.append(mat)

func sync(settings) -> void:
	for pane: Pane in panes.values():
		pane.show_layer(settings.lamps_on if pane.kind==Pane.Type.LENS else settings.glass_on)
	for m in _paints:
		m.set_shader_parameter("paint_on",settings.paint_on)
		m.set_shader_parameter("scratches_on",settings.scratches_on)
	chips.visible = settings.chips_on
	if not settings.chips_on:
		chips.clear()

# Nearest point on the actual Jolt contact chord, in vehicle space.
func _nearest(p: Vector3, chord: Vector3, center: Vector3) -> Vector3:
	return p+chord*clampf((center-p).dot(chord)/maxf(0.00001,chord.length_squared()),-1,1)

func hit(p: Vector3, n: Vector3, span: Vector3, shear: Vector3, energy: float, settings) -> void:
	_mark(p,span,shear,clampf(sqrt(energy/90.0),0.10,1.6),false,settings)
	for pane: Pane in panes.values():
		if not _model.is_ancestor_of(pane.node):
			continue
		var lens := pane.kind==Pane.Type.LENS
		if (lens and not settings.lamps_on) or (not lens and not settings.glass_on):
			continue
		var box := pane.bounds
		var center := box.get_center()
		var site := _nearest(p,span,center)
		var point := site.clamp(box.position,box.end)
		var amount := 0.0
		if lens:
			var distance := absf(site.x-point.x)+maxf(0.0,absf(site.z-point.z)-0.29)
			var alignment := 1.0-smoothstep(0.08,0.89,distance)
			amount = energy*alignment/(100.0*pane.strength*settings.lamp_strength)
		elif pane.key.begins_with("Door") or pane.key.begins_with("Quarter"):
			if p.x*center.x<=0.0:
				continue
			var local_z := absf(p.z-clampf(p.z,box.position.z,box.end.z))
			var side := smoothstep(0.28,0.86,absf(n.x))
			amount = energy*side*(1.0-smoothstep(0.02,0.78,local_z))/93.0
		else:
			# Loads transmitted through the cowl / rear header reach the lower
			# rim even when a low bumper initiated the impact.
			var front := pane.kind==Pane.Type.LAMINATE
			var end_load := smoothstep(0.77,1.78,-p.z if front else p.z)*(0.35+0.65*absf(n.z))
			var direct := 1.0-smoothstep(0.02,0.29,site.distance_to(point))
			amount = energy*maxf(direct,end_load)/(183.0 if front else 133.0)
		if not lens:
			amount *= settings.glass_strength
		var before := pane.damage
		if pane.strike(point,amount)<=0.0:
			continue
		var threshold := 0.84 if pane.kind==Pane.Type.LAMINATE else 0.55
		if pane.damage>=threshold and (before<threshold or pane.damage>=0.96):
			if settings.sounds:
				settings.sounds.fracture(pane.node.to_global(pane.last_site),energy,lens)
			if not settings.chips_on or lod==2:
				continue
			var count := 6 if pane.kind==Pane.Type.LAMINATE else 18 if lens else 65
			if settings.collision_lab:
				count = roundi(count*settings.fx_density*clampf(0.45+amount*0.55,0.42,1.2))
			if lod==1:
				count = roundi(count*0.35)
			chips.burst(pane.node.to_global(pane.last_site),-(_model.global_basis*n),_body.linear_velocity,count)

func scrape(p: Vector3, shear: Vector3, settings) -> void:
	rubs += 1
	_mark(p,Vector3.ZERO,shear,clampf(shear.length()/26.0,0.22,0.78),true,settings)

func _mark(p: Vector3, chord: Vector3, shear: Vector3, dose: float, rub: bool, settings) -> void:
	if not settings.paint_on and not settings.scratches_on:
		return
	var travel := -shear.limit_length(29.0)*(0.051 if rub else 0.033)
	var radius := 0.034+minf(1.3,dose)*(0.084 if rub else 0.147)
	var reach := (0.21 if rub else 0.18+0.36*dose)
	var batch: Array[PackedFloat32Array] = []
	var seed := randf()*1500.0
	for panel in panels:
		if not _model.is_ancestor_of(panel.node):
			continue
		var box := panel.box
		var q := _nearest(p,chord,box.get_center())
		var center := _nearest(q+0.5*travel,0.5*travel,box.get_center())
		var dist := center.distance_to(center.clamp(box.position,box.end))
		if dist>reach:
			continue
		var start := panel.project(q.clamp(box.position,box.end))-panel.offset
		var stop := panel.project((q+travel).clamp(box.position,box.end))-panel.offset
		if (stop-start).length()<0.01:
			var along := panel.project(chord).limit_length(0.24*dose)
			if along.length()<0.01:
				along = Vector2(0.0,radius*0.21)
			stop += along
			start -= along
		var delta := stop-start
		var extent := panel.extent
		var scale := Vector2.ONE*Wear.TILE/extent
		var a := ((start.min(stop)-Vector2.ONE*radius)*scale).floor().max(Vector2.ZERO)
		var b := ((start.max(stop)+Vector2.ONE*radius)*scale).ceil().min(Vector2.ONE*Wear.TILE)
		if a.x>=b.x or a.y>=b.y:
			continue
		var falloff := 1.0-smoothstep(reach*0.32,reach,dist)
		var peel: float = dose*falloff*settings.paint_strength if settings.paint_on else 0.0
		var lines: float = minf(1,dose*1.6)*falloff*settings.scratch_density if settings.scratches_on else 0.0
		batch.append(PackedFloat32Array([(panel.tile%4)*Wear.TILE,(panel.tile>>2)*Wear.TILE,extent.x,extent.y,
			start.x,start.y,delta.x,delta.y,radius,peel,lines,seed,a.x,a.y,b.x,b.y]))
	wear.stamp(batch)

func reset() -> void:
	for pane: Pane in panes.values():
		pane.reset()
	chips.clear()
	rubs = 0
	wear.clear()
