extends Node

const Car = preload("res://addons/simcade_destruction/car.gd")
const State = preload("res://addons/simcade_destruction/runtime08/damage_state.gd")
const TITLE := ["Near","Mid","Far"]
var pool := preload("res://addons/simcade_destruction/runtime08/debris_pool.gd").new()
const Block = preload("res://addons/simcade_destruction/runtime08/block.gd")
var interior
var skin := Car.SkinBinder.new()
var near_m := 24.0
var far_m := 60.0
var margin := 4.0
var stocks := {}
var variants := {}
var status: Label
var resources: Label
var last_packet := 0
var demo := 0
var _refresh := 0.0

func _ready() -> void:
	add_child(pool)

func configure(near_distance: float, far_distance: float, hysteresis: float) -> void:
	near_m = maxf(5.0,near_distance)
	far_m = maxf(near_m+4,far_distance)
	margin = clampf(hysteresis,0,minf(near_m*0.8,(far_m-near_m)*0.45))

# Only immutable GLB resources are shared. Each instance binds its own uniforms.
func _instance(cache: Dictionary, key: String, create: Callable, limit: int) -> Node3D:
	var template: Node3D = cache.get(key)
	if template:
		cache.erase(key)
	else:
		template = create.call()
		if not template:
			return null
		if cache.size()>=limit:
			var oldest = cache.keys()[0]
			if oldest=="CF_05" and cache.size()>1:
				oldest = cache.keys()[1]
			cache[oldest].free()
			cache.erase(oldest)
	cache[key] = template
	return template.duplicate() as Node3D

func stock(d: Dictionary) -> Node3D:
	return _instance(stocks,d.code,_template.bind(d),2)

func _template(d: Dictionary) -> Node3D:
	var scene := Car.Fleet.scene(d,Car.source,Car.load_glb)
	if scene and interior:
		interior.open_shell(scene,d)
		if interior is Block:
			preload("res://addons/simcade_destruction/runtime08/door_trim.gd").split(scene,d)
	return scene

func variant(path: String, loader: Callable) -> Node3D:
	return _instance(variants,path,loader.bind(path),6)

func prepare(car) -> void:
	car.pool = pool
	car.assets = self
	car.parking = Node3D.new()
	car.parking.visible = false
	car.add_child(car.parking)
	car.field.managed = true

func register_car(car) -> void:
	for p in [car.bumper,car.hood]+car.kit.parts:
		p.owner08 = car

func level(distance: float, old: int) -> int:
	if distance>far_m+margin or (old==2 and distance>=far_m-margin):
		return 2
	if distance>near_m+margin or (old>0 and distance>=near_m-margin):
		return 1
	return 0

func step(lab, dt: float) -> void:
	var eye: Vector3 = lab.cars[lab.current].body.global_position
	for car in lab.cars:
		var distance := eye.distance_to(car.body.global_position)
		car.detail(level(distance,car.lod),lab.version==0)
	pool.step(dt,eye,far_m+margin)
	if demo:
		_move_demo(lab)

func show_panel(panel) -> void:
	var box = panel._panel(368,90,699)
	status = panel._text(box,"",16,panel.ORANGE)
	resources = panel._text(box,"",15)

func fields_mib(cars: Array) -> float:
	var total := 0.0
	for car in cars:
		total += 0.375*(2+car.field.allocated.size()+car.structure.field.allocated.size())
		total += car.surfaces.wear.resolution**2/262144.0
	return total

func display(lab, dt: float) -> void:
	_refresh -= dt
	if _refresh>0:
		return
	_refresh = 0.16
	var eye: Vector3 = lab.cars[lab.current].body.global_position
	var row := PackedStringArray()
	for i in lab.cars.size():
		var car = lab.cars[i]
		row.append("%s   %s   %dm"%["ABCD"[i],TITLE[car.lod],roundi(eye.distance_to(car.body.global_position))])
	var c = lab.cars[2]
	status.text = "      /      ".join(row)
	resources.text = "Alanlar   %.1f MiB     •     Enkaz   %d / 24     •     C motor   %d%%     •     C tampon   %s\nF6   Hasarlı gidiş-dönüş       F7   Aktif aracı yeniden yükle       Son paket   %.1f KiB"%[
		fields_mib(lab.cars),pool.busy.size(),roundi(c.body.systems.engine*100),Car.Part.LABEL[c.bumper.state],last_packet/1024.0]

func strike(lab, car, rear: bool) -> void:
	var hit := Car.Drive.Hit.new()
	hit.point = Vector3(0.16,0.16,2.02 if rear else -2.1)
	hit.normal = Vector3.FORWARD if rear else Vector3.BACK
	hit.span_axis = Vector3(0.58,0,0)
	hit.closing = 15 if rear else 28
	hit.energy_kj = 105 if rear else 450
	hit.other = lab.cars[0].body
	car.apply_contact(hit,lab.settings)

func start_demo(lab) -> void:
	lab.route = 8
	lab._reset()
	lab.cars[0].reset_at(Vector3(-12,0,145),0)
	lab.cars[2].reset_at(Vector3(-11,0,135),PI)
	lab.cars[3].reset_at(Vector3(-18,0,108),PI)
	last_packet = 0
	demo = 1

# A scripted straight pass, no race AI or changes to the vehicle controller.
func _move_demo(lab) -> void:
	var c = lab.cars[2]
	var b: RigidBody3D = c.body
	if b._reset_pending:
		return
	if demo==1:
		strike(lab,c,false)
		c.body.systems.adjust(&"engine",0,false)
		demo = 2
	if demo==2 and b.position.z<=73:
		b.linear_velocity = Vector3.ZERO
		strike(lab,c,true)
		demo = 3
		lab.rebuild08.call_deferred(2)
		return
	if demo==3 and b.position.z>=135:
		b.linear_velocity = Vector3.ZERO
		demo = 0
		return
	b.linear_velocity = Vector3(clampf(-11-b.position.x,-1,1),b.linear_velocity.y,-11 if demo==2 else 11)

func _exit_tree() -> void:
	for cache in [stocks,variants]:
		for template in cache.values():
			template.free()
		cache.clear()
