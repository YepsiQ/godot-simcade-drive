extends RefCounted

# Trusted local snapshot, no scene references or resource identifiers.
const VERSION := "dl_damage_08_v1"
const MAX_BYTES := 32*1024*1024
const PANEL := ["state","fatigue","_pivot","_axis","_angle","_omega","_flex"]
const GLASS := ["damage","events","_seed","_focus","last_site","_misalignment","stage","dropouts","_off","_delay"]
const SYSTEMS := ["engine","radiator","circuit","gearbox","differential","rack","brakes","coolant","temperature",
	"misfire","stalled","shift_time","shift_total","diff_side","skew","engine_site","cooler_site","strike_site",
	"scrape_time","_next_skip","_skip_left","_pulse"]
const TIRES := ["wear","flat","toe","camber","spring","rim","grip","radius_loss"]
signal captured(data: Dictionary)

static func props(obj, keys: Array) -> Dictionary:
	var d := {}
	for k in keys:
		d[k] = obj.get(k)
	return d

static func assign(obj, d: Dictionary, keys: Array) -> void:
	for k in keys:
		obj.set(k,d[k])

static func identity(car) -> Array:
	var ids := []
	if car.modified:
		var slots: Array = car.fleet.mods.keys()
		slots.sort()
		for slot in slots:
			ids.append([slot,car.fleet.mods[slot].part_id])
	for p in [car.bumper,car.hood]+car.kit.parts:
		ids.append(String(p.mount.get_meta("part_id",p.mount.name)))
	return ids

# The caller gates contacts until export returns. Queue behind the last GPU
# stamp so every journal ends on the same simulation tick as the CPU state.
func export_damage(car) -> PackedByteArray:
	car.field.flush()
	car.surfaces.wear.flush()
	var cage = car.structure.cage
	var kit = car.kit
	var lengths := PackedFloat32Array()
	for bar in cage.beams:
		lengths.append(bar.rest)
	var d := {"schema":VERSION,"vehicle":car.code,"kit":car.modified,"ids":identity(car),
		"parts":[],"glass":{},"wheels":[],"systems":props(car.body.systems,SYSTEMS),
		"points":cage.points.duplicate(),"rest":lengths,"rails":cage.rails.duplicate(),"lift":cage.lift,"events":cage.events,
		"rear":kit.rear_rails.duplicate(),"sides":kit.sides.duplicate(),"bends":kit.bends,
		"motor_rng":car.body.systems._rng.state,"rubs":car.surfaces.rubs,
		"stamps":car.field.stamps,"wear_count":car.surfaces.wear.stamps}
	for p in [car.bumper,car.hood]+kit.parts:
		var part := props(p,PANEL)
		if d.parts.size()>=2:
			part.dent = p.dent
			part.carried = p.carried
		d.parts.append(part)
	for pane in car.surfaces.panes.values():
		var entry := props(pane,GLASS)
		entry.cracks = pane._map.get_data() if pane._map else PackedByteArray()
		entry.rng = pane._rng.state
		entry.fault = pane._fault_rng.state
		d.glass[pane.key] = entry
	for c in car.wheels.corners:
		var wheel := props(c,TIRES)
		wheel.missing = c.loose!=null
		d.wheels.append(wheel)
	RenderingServer.call_on_render_thread(_collect.bind(d,[car.field.journal,car.structure.field.journal,car.surfaces.wear.journal]))
	var complete: Dictionary = await captured
	var raw := var_to_bytes(complete)
	if raw.size()>MAX_BYTES:
		return PackedByteArray()
	var packet := PackedByteArray()
	packet.resize(4)
	packet.encode_u32(0,raw.size())
	packet.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return packet

func _collect(d: Dictionary, journals: Array) -> void:
	var logs := []
	for j in journals:
		logs.append(j.read())
	d.logs = logs
	captured.emit.call_deferred(d)

static func unpack(packet: PackedByteArray) -> Dictionary:
	if packet.size()<=4:
		return {}
	var length := packet.decode_u32(0)
	if length<1 or length>MAX_BYTES:
		return {}
	var raw := packet.slice(4).decompress(length,FileAccess.COMPRESSION_ZSTD)
	if raw.size()!=length:
		return {}
	var data = bytes_to_var(raw)
	if not data is Dictionary or data.get("schema")!=VERSION:
		return {}
	return data

static func restore_damage(car, d: Dictionary, config) -> bool:
	var cage = car.structure.cage
	var kit = car.kit
	if not car.ready_fields() or d.get("schema")!=VERSION or d.get("vehicle")!=car.code or d.get("kit")!=car.modified or d.get("ids")!=identity(car):
		return false
	if d.parts.size()!=kit.parts.size()+2 or d.wheels.size()!=4 or d.points.size()!=96 or d.rest.size()!=cage.beams.size() or d.logs.size()!=3:
		return false
	for key in car.surfaces.panes:
		if not d.glass.has(key):
			return false
	car.repair()
	cage.points = d.points.duplicate()
	for i in cage.beams.size():
		cage.beams[i].rest = d.rest[i]
	cage.rails = d.rails.duplicate()
	cage.lift = d.lift
	cage.events = d.events
	kit.rear_rails = d.rear.duplicate()
	kit.sides = d.sides.duplicate()
	kit.bends = d.bends
	var parts: Array = [car.bumper,car.hood]+kit.parts
	for i in parts.size():
		var p = parts[i]
		var row: Dictionary = d.parts[i]
		assign(p,row,PANEL)
		p._set_flex(row._flex)
		if i>=2:
			p.dent = row.dent
			p.carried = row.carried
		if p.state==p.State.DETACHED:
			p.park_missing()
		elif p.state==p.State.LOOSE:
			var turn := Basis(p._axis,p._angle)
			p.mount.transform = Transform3D(turn,p._pivot-turn*p._pivot)*p._bind
	car.structure._publish()
	kit._publish()
	kit._update_lights()
	kit.liners.update_rear(kit.rear_rails)
	car.body.fit_nose(cage.rails,car.bumper.state==2,kit.rear_rails,kit.sides,kit.rear.state==2)
	for pane in car.surfaces.panes.values():
		var data: Dictionary = d.glass[pane.key]
		assign(pane,data,GLASS)
		pane._rng.state = data.rng
		pane._fault_rng.state = data.fault
		for mat in pane._surfaces:
			mat.set_shader_parameter("variation",float(pane._seed%1373)*0.073)
		if not data.cracks.is_empty():
			pane._map = Image.create_from_data(pane._dims.x,pane._dims.y,false,Image.FORMAT_R8,data.cracks)
			pane.publish_map()
	car.surfaces.sync(config)
	for i in 4:
		var c = car.wheels.corners[i]
		assign(c,d.wheels[i],TIRES)
		if d.wheels[i].missing:
			car.wheels.park_missing(c)
		if c.wear>0 or c.loose:
			car.wheels.affected = true
			car.body.terrain_contact = car.wheels._contact
	assign(car.body.systems,d.systems,SYSTEMS)
	car.body.systems._rng.state = d.motor_rng
	car.surfaces.rubs = d.rubs
	car.body.systems.refresh()
	car.field.restore_log(d.logs[0],d.stamps)
	car.structure.field.restore_log(d.logs[1],d.stamps)
	car.surfaces.wear.restore_log(d.logs[2],d.wear_count)
	return true
