extends Node3D

const Geo = preload("res://addons/simcade_destruction/shapes.gd")
const Factory = preload("res://addons/simcade_destruction/street_furniture.gd")
const Object04 = preload("res://addons/simcade_destruction/breakable_object.gd")
const Debris = preload("res://addons/simcade_destruction/debris.gd")
const K = Object04.Kind
const LANE := -202.0
var settings
var items: Array[Object04] = []
var night := false
var impacts := 0
var broken := 0
var chains := 0
var active := 0
var capacity := 0
var _spares: Array[Debris] = []
var _puffs: Array[CPUParticles3D] = []
var _dust: Array[CPUParticles3D] = []
var _cursor := 0
var _library := Factory.new()
var _start: Label3D

func _place(kind: K, x: float, z: float, angle := 0.0) -> void:
	var obj := _library.build(self,kind,x,z,angle)
	items.append(obj)
	capacity += obj.sections.size()

func build(config) -> void:
	settings = config
	# First bin and trailing boards form a physical chain down the lane.
	_place(K.BIN,LANE,119)
	_place(K.CRATE,LANE-0.34,116.95)
	_place(K.CRATE,LANE+0.61,116.89)
	_place(K.PALLET,LANE-0.12,115.70,0.12)
	_place(K.SIGN,LANE-1.76,118.28)
	_place(K.LIGHT,LANE+2.28,116)
	_place(K.FENCE,LANE,98)
	_place(K.BENCH,LANE+0.22,94,-0.10)
	_place(K.GUARD,LANE-0.46,72,-0.21)
	_place(K.SIGN,LANE+1.65,71.21)
	_place(K.LIGHT,LANE-1.23,54,PI)
	_place(K.BIN,LANE+0.57,53,-0.18)
	_place(K.PALLET,LANE,36,0.13)
	_place(K.CRATE,LANE-0.35,34.5)
	_place(K.LIGHT,LANE+2.33,20)
	_place(K.CONCRETE,LANE+0.34,6)
	# Separate side prop for an isolated contact without a chain.
	_place(K.SIGN,LANE+6.,98.)
	_marks()
	for i in 6:
		var fx := CPUParticles3D.new()
		fx.emitting = false
		fx.one_shot = true
		fx.explosiveness = 0.98
		fx.amount = 18
		fx.lifetime = 0.62
		fx.spread = 57
		fx.initial_velocity_min = 1.4
		fx.initial_velocity_max = 6.3
		fx.gravity = Vector3.DOWN*12
		fx.angular_velocity_max = 475
		fx.angular_velocity_min = -475
		fx.scale_amount_min = 0.36
		fx.scale_amount_max = 1.2
		fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var chip := BoxMesh.new()
		chip.size = Vector3(0.022,0.015,0.078)
		fx.mesh = chip
		add_child(fx)
		_puffs.append(fx)
		if settings.collision_lab:
			var dust := CPUParticles3D.new()
			dust.emitting = false
			dust.one_shot = true
			dust.explosiveness = 0.94
			dust.lifetime = 0.84
			dust.spread = 68
			dust.initial_velocity_min = 0.48
			dust.initial_velocity_max = 2.4
			dust.gravity = Vector3.DOWN*1.8
			dust.scale_amount_min = 0.30
			dust.scale_amount_max = 0.78
			dust.color_ramp = Gradient.new()
			dust.color_ramp.colors = PackedColorArray([Color(1,1,1,0.68),Color(1,1,1,0)])
			var mat := ShaderMaterial.new()
			mat.shader = load("res://addons/simcade_dirt/fx/mech_plume.gdshader")
			dust.mesh = QuadMesh.new()
			dust.mesh.material = mat
			dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(dust)
			_dust.append(dust)

func _marks() -> void:
	for side in [-1,1]:
		for i in 18:
			var x: float = LANE+side*3.08
			var line := Geo.box(self,Vector3(0.095,0.004,5.48),Vector3(x,0.005,144-i*8),_library.yellow)
			line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_start = Geo.lettering(self,Vector3(LANE,0.016,139.0),"08",1.72,Color("ffcf51"))
	_start.rotation.x = -PI/2
	for z: float in [134,131,105,81,60,44,26,15]:
		for sign_x in [-1,1]:
			var chevron := Geo.box(self,Vector3(1.22,0.005,0.165),Vector3(LANE+sign_x*0.52,0.008,z),_library.ivory)
			chevron.rotation.y = -sign_x*0.46
			chevron.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func lighting(on: bool) -> void:
	night = on
	for obj in items:
		obj.lighting(on)

func flecks(point: Vector3, direction: Vector3, kind: K, speed := 10.0) -> void:
	if settings.collision_lab and settings.fx_density<=0:
		return
	var fx := _puffs[_cursor]
	_cursor = (_cursor+1)%_puffs.size()
	var wood := kind in [K.BENCH,K.CRATE,K.FENCE,K.PALLET]
	fx.mesh.material = _library.pine if wood else _library.cement if kind==K.CONCRETE else _library.amber
	if settings.collision_lab:
		var load := clampf(speed/15.0,0.22,1.55)
		fx.amount = clampi(roundi(18*settings.fx_density*load),1,36)
		fx.initial_velocity_max = 3.4+2.55*load
		fx.gravity = Vector3.DOWN*(12.0 if wood else 16.0)
		if wood or kind==K.CONCRETE:
			var dust := _dust[_cursor]
			dust.amount = clampi(roundi(11*settings.fx_density*load),2,25)
			dust.global_position = point
			dust.color = Color("d3a475" if wood else "b9b7b1")
			dust.direction = (direction*0.54+Vector3.UP).normalized()
			dust.restart()
			dust.emitting = true
		if kind==K.BIN:
			fx.mesh.material = _library.teal
		elif not wood and kind!=K.CONCRETE:
			fx.mesh.material = _library.zinc
	fx.global_position = point
	fx.direction = (direction+Vector3.UP*0.66).normalized()
	fx.restart()
	fx.emitting = true

# Each section checks out at most one body until the cell is reset.
# Sleeping pieces stay collidable and can be woken by another vehicle.
func borrow(shape: Shape3D, pose: Transform3D, kg: float, finish: PhysicsMaterial) -> Debris:
	var r: Debris
	assert(active<capacity)
	if _spares.is_empty():
		r = Debris.new()
		r.add_child(CollisionShape3D.new())
		r.continuous_cd = true
		r.angular_damp = 0.56
		r.linear_damp = 0.13
		r.can_sleep = true
		add_child(r)
	else:
		r = _spares.pop_back()
	var hull := r.get_child(0) as CollisionShape3D
	hull.shape = shape
	r.mass = kg
	r.speed_limit = 8.5 if kg>300 else 28.0
	r.spin_limit = 3.6 if kg>300 else 14.0
	r.lift_limit = 1.0 if kg>300 else 5.5
	r.physics_material_override = finish
	r.global_transform = pose
	r.collision_layer = 16
	# No shard/shard contacts inside the split. Both cars, whole assemblies
	# and other fallen street furniture remain physical targets.
	r.collision_mask = 1|2|8
	r.freeze = false
	r.sleeping = false
	r.reset_physics_interpolation()
	active += 1
	return r

func recycle(r: Debris) -> void:
	r.unlisten()
	r.collision_layer = 0
	r.collision_mask = 0
	r.seed_motion(Vector3.ZERO,Vector3.ZERO)
	r.freeze = true
	r.sleeping = true
	_spares.append(r)
	active -= 1

func reset() -> void:
	for obj in items:
		obj.reset()
	for fx in _puffs+_dust:
		fx.emitting = false
		fx.restart(false)
		fx.emitting = false
	impacts = 0
	chains = 0
	broken = 0
