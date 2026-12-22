extends RefCounted

# A single windshield, window or complete multicolour light cluster.
enum Type { LAMINATE, TEMPERED, LENS }
var kind: Type
var key: String
var node: MeshInstance3D
var bind: Transform3D
var bounds: AABB
var center: Vector3
var axis_u := Vector3.RIGHT
var axis_v := Vector3.UP
var extent: Vector2
var damage := 0.0
var events := 0
var power := 1.0
var lamp: Light3D
var strength := 1.0
var last_site: Vector3
var _seed: int
var _rng := RandomNumberGenerator.new()
var _surfaces: Array[ShaderMaterial] = []
var _emitters: Array[Dictionary] = []
var _map: Image
var _texture: ImageTexture
var _dims: Vector2i
var _focus := Vector2.ZERO
var _light_energy := 0.0
var stage := 0
var dropouts := 0
var _circuit
var _home_aim := Vector3.ZERO
var _misalignment := Vector3.ZERO
var _night := false
var _visible := true
var _fault_rng := RandomNumberGenerator.new()
var _off := false
var _delay := 0.0

func _init(mesh: MeshInstance3D, rest: Transform3D, type: Type, id: String, seed_value: int) -> void:
	kind = type
	key = id
	node = mesh
	bind = rest
	_seed = seed_value
	_rng.seed = _seed
	var box := mesh.get_aabb()
	bounds = bind*box
	center = box.get_center()
	_dims = Vector2i(896,512)
	if kind == Type.LENS:
		_dims = Vector2i(448,160)
	elif id.contains("Door") or id.contains("Quarter"):
		axis_u = Vector3.BACK
		_dims = Vector2i(576,304)
	else:
		axis_v = Vector3(0,box.size.y,box.size.z*(1.0 if kind==Type.LAMINATE else -1.0)).normalized()
	extent = Vector2(box.size.dot(axis_u.abs()),box.size.dot(axis_v.abs())).max(Vector2(0.01,0.01))

func bind_surface(i: int, source: StandardMaterial3D, shader: Shader) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.resource_name = source.resource_name
	mat.set_meta("damage_surface",true)
	mat.set_meta("fracture",true)
	mat.set_shader_parameter("glass_type",kind)
	mat.set_shader_parameter("glass_color",source.albedo_color)
	mat.set_shader_parameter("axis_u",axis_u)
	mat.set_shader_parameter("axis_v",axis_v)
	mat.set_shader_parameter("extent",extent)
	mat.set_shader_parameter("center",center)
	mat.set_shader_parameter("variation",float(_seed%1373)*0.073)
	node.set_surface_override_material(i,mat)
	_surfaces.append(mat)

func bind_emitter(mat: ShaderMaterial, name: String, front: bool) -> void:
	var energy := 3.1 if front else 2.4
	if name.contains("Amber"):
		energy = 0.25
	_emitters.append({"mat":mat, "tint":mat.get_shader_parameter("tint"), "energy":energy})

func attach_light(front: bool) -> void:
	var spot := SpotLight3D.new()
	spot.spot_angle = 31.0 if front else 54.0
	spot.spot_range = 10.0 if front else 2.4
	spot.shadow_enabled = false
	spot.light_color = Color("ffefd3") if front else Color("ff2415")
	spot.position = center+Vector3(0,-0.015,(-0.17 if front else 0.18))
	spot.rotation = Vector3(-0.115,0.0 if front else PI,0)
	node.add_child(spot)
	lamp = spot
	_home_aim = spot.rotation
	_light_energy = 6.5 if front else 1.2
	show_layer(true)

func show_layer(on: bool) -> void:
	var level := damage if on else 0.0
	for m in _surfaces:
		m.set_shader_parameter("damage",level)
		m.set_shader_parameter("origin",_focus)
	if lamp:
		_visible = on
		if _circuit:
			update_light(0.0,true)
		else:
			_supply(1.0-smoothstep(0.12,0.96,level))

func _supply(fraction: float) -> void:
	power = fraction
	lamp.light_energy = _light_energy*power
	for e in _emitters:
		var material: ShaderMaterial = e.mat
		material.set_shader_parameter("glow",e.energy*power)
		var color: Color = e.tint
		material.set_shader_parameter("tint",color.darkened((1.0-power)*0.72))

func connect_circuit(config) -> void:
	_circuit = config
	_fault_rng.seed = _seed ^ 0x25bd
	var front := key.begins_with("Headlight")
	var spot := lamp as SpotLight3D
	spot.spot_angle = 24 if front else 52
	spot.spot_range = 29 if front else 4.6
	apply_time(false)

func apply_time(night: bool) -> void:
	if not _circuit:
		return
	_night = night
	_light_energy = (51.0 if night else 6.5) if key.begins_with("Headlight") else (3.3 if night else 1.2)
	update_light(0.0,true)

func update_light(dt: float, refresh := false) -> void:
	if not _circuit:
		return
	var severity: float = minf(1.0,damage*_circuit.fault_gain) if _visible else 0.0
	var next := 4 if severity>=0.96 else 3 if severity>=0.57 else 2 if severity>=0.21 else 1 if severity>0 else 0
	if stage!=next:
		stage = next
		_off = false
		_delay = _fault_rng.randf_range(0.12,0.51)
		refresh = true
	if refresh:
		lamp.rotation = _home_aim+_misalignment*minf(1.0,2.6*severity)
	var intermittent: float = _circuit.contact_fault if stage==3 else 0.0
	if intermittent>0.0:
		_delay -= dt
		if _delay<=0:
			_off = not _off
			if _off:
				dropouts += 1
				_delay = _fault_rng.randf_range(0.086,0.38)*clampf(intermittent,0.65,2.1)
			else:
				var wait := _fault_rng.randf_range(0.46,1.90)
				if _fault_rng.randf()<0.23:
					wait += _fault_rng.randf_range(0.82,2.65)
				_delay = maxf(0.42,wait/maxf(0.18,intermittent+severity-0.74))
			refresh = true
	elif _off:
		_off = false
		refresh = true
	if refresh:
		var loss: float = 0.82*smoothstep(0.18,1.0,severity)*_circuit.light_loss
		var base := 0.0 if stage==4 else maxf(0.07,1.0-loss)
		_supply(base*(maxf(0.0,1.0-intermittent) if _off else 1.0))

func reset() -> void:
	damage = 0.0
	_misalignment = Vector3.ZERO
	_off = false
	_delay = 0.0
	dropouts = 0
	events = 0
	_rng.seed = _seed
	_map = null
	_texture = null
	for m in _surfaces:
		m.set_shader_parameter("cracks",null)
	show_layer(true)

# Rasterise only new crack segments into the persistent local fracture map.
func _segment(a: Vector2,b: Vector2,value: float) -> void:
	var scale := Vector2(_dims)/extent
	var start := (a+extent*0.5)*scale
	var diff := (b-a)*scale
	var steps := maxi(1,ceili(maxf(absf(diff.x),absf(diff.y))))
	var ink := Color(value,0,0)
	for i in steps+1:
		var q := Vector2i(start+diff*(float(i)/steps))
		if q.x>=0 and q.y>=0 and q.x<_dims.x and q.y<_dims.y:
			if _map.get_pixelv(q).r<value:
				_map.set_pixelv(q,ink)

func _branch(a: Vector2, angle: float, radius: float, tone: float) -> void:
	var prev := a
	for i in 4:
		angle += _rng.randf_range(-0.34,0.34)
		var tip := prev + Vector2.from_angle(angle)*radius*0.25
		_segment(prev,tip,tone)
		prev = tip

func strike(world_in_car: Vector3, amount: float) -> float:
	if amount<0.014 or (damage>=1.0 and kind!=Type.LAMINATE):
		return 0.0
	var incoming := bind.affine_inverse()*world_in_car-center
	var at := Vector2(incoming.dot(axis_u),incoming.dot(axis_v))
	var margin := extent*0.39
	at = at.clamp(-margin,margin)
	# A rim strike originates just inside the frame, away from the opaque frit.
	at += Vector2(_rng.randf_range(-0.014,0.014),_rng.randf_range(-0.014,0.014))
	# A subsequent blow can enlarge a breach but cannot refill its first hole.
	if damage<=0.50:
		_focus = at
	last_site = center+axis_u*at.x+axis_v*at.y
	var old := damage
	damage = minf(1.0,damage+amount)
	events += 1
	if _circuit:
		# A slightly unseated reflector tilts within the rigid cage mount.
		var side := -1.0 if key.ends_with("_L") else 1.0
		_misalignment.x = clampf(_misalignment.x+at.y*0.68-0.039,-0.18,0.105)
		_misalignment.y = clampf(_misalignment.y+side*0.148-at.x*0.53,-0.31,0.31)
	if not _map:
		_map = Image.create(_dims.x,_dims.y,false,Image.FORMAT_R8)
	var radius := minf(1.0,0.055+sqrt(amount)*0.53)
	if kind==Type.LENS:
		radius *= 0.42
	var count := clampi(5+int(damage*11),6,16)
	var start := _rng.randf_range(-PI,PI)
	var rays: Array[PackedVector2Array] = []
	for i in count:
		var path := PackedVector2Array([at])
		var angle := start+TAU*(i+_rng.randf_range(-0.32,0.32))/count
		var ray_length := radius*_rng.randf_range(0.48,1.35)
		var pos := at
		for j in 10:
			angle += _rng.randf_range(-0.245,0.245)
			var next := pos+Vector2.from_angle(angle)*ray_length*_rng.randf_range(0.067,0.134)
			_segment(pos,next,1.0-0.034*j)
			path.append(next)
			if _rng.randf()<0.27:
				_branch(next,angle+_rng.randf_range(0.31,1.0)*(-1 if _rng.randf()<0.5 else 1),ray_length*_rng.randf_range(0.085,0.36),0.51)
			pos = next
		rays.append(path)
	for i in count:
		for ring in [1,2,4,7]:
			if _rng.randf()<0.81-0.073*ring:
				var a := rays[i][ring]
				var b := rays[(i+1)%count][ring]
				var mid := at.lerp(a.lerp(b,0.45),_rng.randf_range(0.82,1.03))
				_segment(a,mid,0.7)
				_segment(mid,b,0.64)
	publish_map()
	show_layer(true)
	return damage-old

func publish_map() -> void:
	var mip := _map.duplicate() as Image
	mip.generate_mipmaps()
	if not _texture:
		_texture = ImageTexture.create_from_image(mip)
		for m in _surfaces:
			m.set_shader_parameter("cracks",_texture)
	else:
		_texture.update(mip)
