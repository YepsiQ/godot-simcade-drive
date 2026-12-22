extends RefCounted

const Geo = preload("res://addons/simcade_destruction/shapes.gd")
const Object04 = preload("res://addons/simcade_destruction/breakable_object.gd")
const K = Object04.Kind
var wood := Geo.finish(Color("ac663a"))
var pine := Geo.finish(Color("e6b372"))
var oak := Geo.finish(Color("cb8348"))
var zinc := Geo.finish(Color("bac8ce"),0.57,0.32)
var steel := Geo.finish(Color("344755"),0.62,0.42)
var iron := Geo.finish(Color("202c35"),0.42,0.57)
var teal := Geo.finish(Color("128779"),0.12,0.48)
var amber := Geo.finish(Color("ffae27"))
var red := Geo.finish(Color("e24a28"))
var ivory := Geo.finish(Color("ebe8d5"))
var blue := Geo.finish(Color("1864ae"),0.22,0.39)
var cement := Geo.finish(Color("a4a69f"),0.0,0.94)
var yellow := Geo.finish(Color("f9c348"),0.11,0.45)

# Joint impulse at nominal strength (N s), friction and base socket.
const JOINTS := [[230.0,0.63,true],[1310.0,0.51,true],[294.0,0.55,true],
	[1070.0,0.56,true],[815.0,0.31,false],[114.0,0.58,false],
	[218.0,0.62,false],[21900.0,0.96,false],[456.0,0.71,false]]

func build(cell: Node3D, kind: K, x: float, z: float, angle: float) -> Object04:
	var obj := Object04.new()
	obj.cell = cell
	var spec: Array = JOINTS[kind]
	obj.configure(kind,Transform3D(Basis(Vector3.UP,angle),Vector3(x,0.012,z)),spec[0],spec[1],spec[2])
	match kind:
		K.FENCE: _fence(obj)
		K.GUARD: _rail(obj)
		K.SIGN,K.LIGHT: _post(obj,kind==K.LIGHT)
		K.BIN: _bin(obj)
		K.CRATE: _crate(obj)
		K.PALLET: _pallet(obj)
		K.CONCRETE: _concrete(obj)
		K.BENCH: _bench(obj)
	cell.add_child(obj)
	obj.reset()
	return obj

func _bar(o: Object04, kg: float, size: Vector3, pos: Vector3, mat: Material) -> Node3D:
	var group := o.section(kg,size,pos)
	Geo.box(group,size,Vector3.ZERO,mat)
	return group

func _rivets(group: Node3D, dx: float, y: float, z: float) -> void:
	for side in [-1.0,1.0]:
		var bolt := Geo.cylinder(group,0.021,0.021,0.016,Vector3(dx*side,y,z),steel)
		bolt.rotation.x = PI/2

func _fence(o: Object04) -> void:
	for i in range(-3,4):
		var h := 1.18+0.048*(i%2)
		var slat := _bar(o,3.4,Vector3(0.275,h,0.065),Vector3(0.322*i,h*0.5,0.051),oak if (i&1) else pine)
		Geo.box(slat,Vector3(0.162,0.162,0.062),Vector3.UP*(h*0.5-0.026),oak if (i&1) else pine).rotation.z = PI*0.25
		for y in [0.26,0.89]:
			Geo.box(slat,Vector3(0.02,0.024,0.011),Vector3(0,y-h*0.5,0.037),iron)
	for y in [0.26,0.89]:
		_bar(o,5.2,Vector3(2.30,0.117,0.094),Vector3(0,y,-0.035),wood)

func _crate(o: Object04) -> void:
	for side: float in [-1,1]:
		var face := o.section(3.2,Vector3(0.865,0.74,0.068),Vector3(0,0.427,side*0.408))
		for row in 4:
			Geo.box(face,Vector3(0.86,0.177,0.061),Vector3(0,(row-1.5)*0.186,0),wood if row%2==0 else oak)
		for x in [-0.368,0.368]:
			Geo.box(face,Vector3(0.085,0.75,0.04),Vector3(x,0,side*0.048),pine)
		Geo.box(face,Vector3(0.935,0.075,0.035),Vector3(0,0,side*0.049),pine).rotation.z = side*0.80
		_bar(o,2.3,Vector3(0.067,0.74,0.74),Vector3(side*0.391,0.427,0),oak)
		_bar(o,2.0,Vector3(0.86,0.051,0.86),Vector3(0,0.427+side*0.396,0),pine)

func _pallet(o: Object04) -> void:
	# A pallet on edge exposes its three skids to lateral hits.
	for i in 3:
		_bar(o,3.5,Vector3(0.11,1.04,0.132),Vector3(0.53*(i-1),0.53,-0.055),wood)
	for i in 5:
		var board := _bar(o,2.16,Vector3(1.21,0.156,0.035),Vector3(0,0.10+0.21*i,0.033),pine if i%2 else oak)
		_rivets(board,0.53,0,0.018)

func _rail(o: Object04) -> void:
	for side in [-1,1]:
		var x: float = side*0.89
		_bar(o,26,Vector3(0.104,0.95,0.133),Vector3(x,0.48,-0.117),steel)
		var beam := o.section(33,Vector3(1.57,0.38,0.08),Vector3(0.79*side,0.663,0))
		Geo.box(beam,Vector3(1.57,0.37,0.03),Vector3.ZERO,zinc)
		for y in [-0.111,0.111]:
			Geo.box(beam,Vector3(1.57,0.095,0.070),Vector3(0,y,0.031),zinc).rotation.x = y*2.8
		_rivets(beam,0.68,0,0.02)
		Geo.box(beam,Vector3(0.195,0.09,0.022),Vector3(0.52*side,0,0.037),red)

func _post(o: Object04, light: bool) -> void:
	var base := o.section(14 if light else 6,Vector3(0.196,0.425,0.196),Vector3.UP*0.215)
	Geo.cylinder(base,0.130,0.078,0.423,Vector3.ZERO,steel)
	Geo.box(base,Vector3(0.32,0.054,0.32),Vector3.DOWN*0.185,iron)
	var height := 4.33 if light else 1.98
	var shaft := o.section(52 if light else 13,Vector3(0.128,height,0.128),Vector3.UP*(0.43+height*0.5))
	Geo.cylinder(shaft,0.077 if light else 0.052,0.044,height,Vector3.ZERO,zinc)
	for i in 3:
		Geo.cylinder(shaft,0.080,0.080,0.12,Vector3.UP*(0.17+0.176*i-height*0.5),amber if i%2==0 else iron)
	if light:
		var head := o.section(16,Vector3(1.42,0.16,0.318),Vector3(-0.67,4.84,0))
		Geo.box(head,Vector3(1.42,0.09,0.092),Vector3.ZERO,steel)
		Geo.box(head,Vector3(0.86,0.138,0.422),Vector3(-0.34,0,0),iron)
		o.bulb = Geo.finish(Color("ffedc3"))
		o.bulb.emission = Color("ffdb95")
		o.bulb.emission_energy_multiplier = 3.2
		Geo.box(head,Vector3(0.75,0.05,0.327),Vector3(-0.34,-0.087,0),o.bulb)
		o.lamp = OmniLight3D.new()
		o.lamp.light_color = Color("ffda99")
		o.lamp.light_energy = 6.4
		o.lamp.omni_range = 12.0
		o.lamp.position = Vector3(-0.34,-0.28,0)
		head.add_child(o.lamp)
	else:
		var signboard := _bar(o,6.2,Vector3(1.22,0.72,0.052),Vector3(0,2.046,0.095),ivory)
		Geo.box(signboard,Vector3(1.158,0.651,0.024),Vector3(0,0,0.03),blue)
		for i in 2:
			for side in [-1,1]:
				Geo.box(signboard,Vector3(0.358,0.113,0.014),Vector3(-0.23+i*0.42,0.104*side,0.049),ivory).rotation.z = 0.72*side

func _bin(o: Object04) -> void:
	var bin := _bar(o,69,Vector3(1.35,0.93,0.873),Vector3(0,0.584,0),teal)
	for side in [-1,1]:
		for x in [-0.52,0.52]:
			Geo.cylinder(bin,0.097,0.097,0.072,Vector3(x,-0.481,side*0.326),iron).rotation.z = PI/2
			Geo.box(bin,Vector3(0.22,0.094,0.016),Vector3(x,0.21,side*0.442),ivory)
			Geo.box(bin,Vector3(0.093,0.094,0.017),Vector3(x,0.21,side*0.443),red)
		for x in [-0.26,0.0,0.26]:
			Geo.box(bin,Vector3(0.061,0.676,0.05),Vector3(x,-0.025,0.43*side),teal)
	var cover := _bar(o,9,Vector3(1.44,0.092,0.98),Vector3(0,1.101,0),iron)
	for i in 6:
		Geo.box(cover,Vector3(0.084,0.047,0.74),Vector3(-0.52+0.208*i,0.06,0),steel)

func _concrete(o: Object04) -> void:
	for side in [-1,1]:
		var block := o.section(796,Vector3(1.39,0.889,0.563),Vector3(side*0.7,0.45,0))
		Geo.box(block,Vector3(1.39,0.25,0.70),Vector3(0,-0.32,0),cement)
		Geo.box(block,Vector3(1.39,0.69,0.356),Vector3(0,0.103,0),cement)
		for z in [-1,1]:
			Geo.box(block,Vector3(1.39,0.405,0.146),Vector3(0,-0.048,z*0.212),cement).rotation.x = -z*0.47
			Geo.box(block,Vector3(1.373,0.244,0.025),Vector3(0,0.299,0.18*z),yellow)
			for i in 4:
				Geo.box(block,Vector3(0.153,0.247,0.028),Vector3(-0.52+0.338*i,0.299,0.186*z),iron).rotation.z = -0.46

func _bench(o: Object04) -> void:
	for x in [-0.689,0.689]:
		var leg := _bar(o,12,Vector3(0.085,0.421,0.498),Vector3(x,0.213,0),steel)
		Geo.box(leg,Vector3(0.093,0.554,0.074),Vector3(0,0.506,-0.356),steel).rotation.x = -0.11
	for i in 3:
		_bar(o,4.8,Vector3(1.943,0.063,0.159),Vector3(0,0.46,(i-1)*0.187),oak)
	for i in 2:
		var plank := _bar(o,5.6,Vector3(1.94,0.157,0.056),Vector3(0,0.68+0.19*i,-0.29),pine)
		_rivets(plank,0.689,0,0.032)
