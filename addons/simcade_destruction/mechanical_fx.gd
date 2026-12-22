extends Node3D

# Local emitters, world-space wake. Fixed upper bounds for two cars, no
# physics bodies, texture stamps, high-resolution maps or per-particle nodes.
const Systems = preload("res://addons/simcade_destruction/mechanical_damage.gd")
const Geo = preload("res://addons/simcade_destruction/shapes.gd")
const CLOUDS := 72
const STAINS := 72
const SPARKS := 88
enum Kind { SMOKE, STEAM, OIL, COOLANT, SPARK }
class Fleck:
	var pos: Vector3
	var v: Vector3
	var life: float
	var age := 0.0
	var seed: float
	var strength: float
	var type: Kind
	var grounded := false

var clouds: Array[Fleck] = []
var drops: Array[Fleck] = []
var sparks: Array[Fleck] = []
var _smoke: MultiMesh
var _liquid: MultiMesh
var _hot: MultiMesh
var _rng := RandomNumberGenerator.new()
var _elapsed := PackedFloat32Array([0,0,0,0,0,0,0,0,0,0])
var _wall_pos := Vector3.ZERO
var _rub := 0.0
var _density := 1.0

func rubbing(point: Vector3, slip: float) -> void:
	_wall_pos = point
	_rub = smoothstep(3.0,18.0,slip)

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	_rng.randomize()
	var gas := ShaderMaterial.new()
	gas.shader = load("res://addons/simcade_dirt/fx/mech_plume.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	_smoke = _batch(quad,gas,CLOUDS,true)
	var fluid := Geo.finish(Color.WHITE,0.21,0.16)
	fluid.vertex_color_use_as_albedo = true
	fluid.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var disk := CylinderMesh.new()
	disk.radial_segments = 9
	disk.rings = 0
	disk.top_radius = 0.5
	disk.bottom_radius = 0.5
	disk.height = 1
	_liquid = _batch(disk,fluid,STAINS)
	var metal := Geo.finish(Color.WHITE)
	metal.vertex_color_use_as_albedo = true
	metal.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	metal.emission_enabled = true
	metal.emission = Color(1.0,0.21,0.01)
	metal.emission_energy_multiplier = 3.2
	_hot = _batch(BoxMesh.new(),metal,SPARKS)

func _batch(mesh: Mesh, mat: Material, limit: int, custom := false) -> MultiMesh:
	var node := MultiMeshInstance3D.new()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	mesh.material = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = custom
	batch.mesh = mesh
	batch.instance_count = limit
	batch.visible_instance_count = 0
	node.multimesh = batch
	return batch

func clear() -> void:
	clouds.clear()
	drops.clear()
	sparks.clear()
	_elapsed.fill(0)
	_rub = 0.0
	for batch: MultiMesh in [_smoke,_liquid,_hot]:
		batch.visible_instance_count = 0

func _emit(index: int, kind: Kind, dt: float, rate: float, pos: Vector3, speed: Vector3, level: float) -> void:
	if level<=0:
		return
	_elapsed[index] += dt*rate*level*_density
	while _elapsed[index]>=1.0:
		_elapsed[index] -= 1.0
		var p := Fleck.new()
		p.pos = pos
		p.seed = _rng.randf()
		p.strength = level
		p.type = kind
		var drift := Vector3(_rng.randf_range(-1,1),0,_rng.randf_range(-1,1))
		match kind:
			Kind.SMOKE,Kind.STEAM:
				if clouds.size()>=CLOUDS:
					continue
				var steam := kind==Kind.STEAM
				p.life = (0.93 if steam else 1.64)*(0.78+0.45*p.seed)
				p.v = speed*0.42+drift*0.39+Vector3.UP*(1.62 if steam else 1.07)
				clouds.append(p)
			Kind.SPARK:
				if sparks.size()>=SPARKS:
					continue
				p.life = _rng.randf_range(0.13,0.49)
				p.v = speed*_rng.randf_range(0.19,0.62)+drift*2.34+Vector3.UP*_rng.randf_range(0.56,2.78)
				sparks.append(p)
			_:
				if drops.size()>=STAINS:
					drops.pop_front()
				p.life = 6.1+1.8*p.seed
				p.v = speed*0.77+Vector3.DOWN*0.77+drift*0.37
				drops.append(p)

func step(car, dt: float) -> void:
	var damage: Systems = car.body.systems
	var velocity: Vector3 = car.body.linear_velocity
	var speed := velocity.length()
	var moving := smoothstep(1.6,11.0,speed)
	_density = damage.settings.fx_density*(0.35 if car.lod==1 else 1.0)
	if _rub>0:
		_emit(9,Kind.SPARK,dt,110,_wall_pos,velocity,_rub)
		_rub = maxf(0,_rub-7*dt)
	var firebox: Vector3 = car.model.to_global(damage.engine_site)
	var cooler: Vector3 = car.model.to_global(damage.cooler_site)
	var heat := smoothstep(96.0,121.0,damage.temperature)
	var smoke := smoothstep(0.15,0.97,1.0-damage.engine)
	var steam := maxf(heat*0.98,smoothstep(0.28,1.0,1.0-damage.cooling())*0.38)
	_emit(2,Kind.OIL,dt,3.2+moving*4,firebox-Vector3.UP*0.52,velocity,smoke)
	_emit(3,Kind.COOLANT,dt,4.6+moving*4,cooler-Vector3.UP*0.39,velocity,
		smoothstep(0.1,0.87,1.0-damage.cooling())*minf(damage.coolant*3,1))
	var grind := maxf(smoothstep(0.0,0.5,damage.scrape_time),moving*smoothstep(0.71,1.0,1.0-minf(damage.gearbox,damage.engine))*0.51)
	if grind>0:
		var from := damage.strike_site if damage.scrape_time>0 else Vector3(0,0.08,-0.82)
		var pos: Vector3 = car.model.to_global(from)
		if pos.y<0.88:
			_emit(4,Kind.SPARK,dt,68,pos,velocity,grind)
	for i in 4:
		if car.wheels.corners[i].loose:
			var foot: Vector3 = car.body.to_global(car._hubs[i]-Vector3.UP*0.215)
			if foot.y<0.16:
				foot.y = 0.036
				_emit(5+i,Kind.SPARK,dt,92,foot,velocity,moving)
				if damage.settings.sounds and moving>0:
					damage.settings.sounds.slide(car.body,foot,speed,car.body.mass)
	_draw(clouds,_smoke,dt)
	_draw(drops,_liquid,dt)
	_draw(sparks,_hot,dt)

func _draw(group: Array[Fleck], batch: MultiMesh, dt: float) -> void:
	if group.is_empty():
		return
	# Swap expired particles with the tail, keeping visible instances dense.
	var i := 0
	while i<group.size():
		var p := group[i]
		p.age += dt
		if p.age>=p.life:
			group[i] = group.back()
			group.pop_back()
			continue
		var t := p.age/p.life
		var tint: Color
		var axis := Basis.IDENTITY
		if batch==_smoke:
			p.pos += p.v*dt
			p.v = p.v.lerp(Vector3(0.16,1.19,0.03),1.0-exp(-3.0*dt))
			var size := (0.18+1.31*sqrt(t))*(0.7+0.45*p.seed)
			axis = axis.scaled(Vector3(size,size*1.1,1))
			tint = Color(0.84,0.92,0.99) if p.type==Kind.STEAM else Color(0.39,0.40,0.42).lerp(Color(0.035,0.042,0.054),p.strength)
			tint.a = (0.42+0.49*p.strength)*smoothstep(0.0,0.09,t)*(1.0-smoothstep(0.1,0.97,t))
			batch.set_instance_custom_data(i,Color(p.seed,t,0,0))
		else:
			if not p.grounded:
				p.v.y -= dt*9.81
				p.pos += p.v*dt
				if p.pos.y<=0.014:
					p.pos.y = 0.014
					if batch==_hot:
						p.v *= Vector3(0.75,-0.33,0.75)
					else:
						p.grounded = true
			if batch==_hot:
				var length := clampf(p.v.length()*0.012,0.036,0.26)
				axis = Basis.looking_at(p.v.normalized(),Vector3.UP).scaled_local(Vector3(0.010,0.010,length)*(1.0-t))
				tint = Color(1,0.84*(1-t),0.23)
			else:
				tint = Color(0.023,0.018,0.028,0.88) if p.type==Kind.OIL else Color(0.021,0.48,0.38,0.71)
				tint.a *= 1.0-smoothstep(0.56,1,t)
				var width := (0.086+0.15*p.seed)*smoothstep(0.0,0.36,p.age)
				axis = axis.scaled(Vector3(width,0.003,width*0.79) if p.grounded else Vector3(0.021,0.067,0.021))
		batch.set_instance_transform(i,Transform3D(axis,p.pos))
		batch.set_instance_color(i,tint)
		i += 1
	batch.visible_instance_count = group.size()
