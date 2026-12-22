extends Node3D

const Cloud = preload("res://addons/simcade_dirt/fx/cloud.gd")
const Legacy = preload("res://addons/simcade_dirt/fx/wheel_fx.gd")
var cloud := Cloud.new()
var ground := Legacy.new()
var heat := Vector4.ZERO
var state := "Ready"
var slip_power := 0.0
var oil := 0.0
var engine_site: Vector3
var cooler_site: Vector3
var atlas: Texture2D
var source := -1

func _ready() -> void:
	add_child(cloud)
	add_child(ground)
	atlas = preload("res://addons/simcade_dirt/fx/splash_atlas.gd").new().build(true)
	ground.setup(0,true,atlas)
	cloud.select(true)

# Car-local sockets relative to the model floor. Rear engines use the
# same provider with positive engine Z, independent of radiator position.
func sockets(engine: Vector3, cooler: Vector3) -> void:
	engine_site = engine
	cooler_site = cooler

func clear() -> void:
	heat = Vector4.ZERO
	cloud.credit.clear()
	cloud.pool.restart()
	cloud.pool.emitting = false
	ground.clear_cloud()

# The airborne six-way field and ballistic clods/drops share one wheel sample.
func sample(car, dt: float, o: Dictionary, region) -> void:
	var t = car.body.telemetry
	var f = car.frame
	cloud.begin(f.chassis.origin,car.camera,o)
	source = -1
	for i in 4:
		var p: Vector3 = f.wheels[i].point
		var xz := Vector2(p.x,p.z)
		var dirt: bool = region.cells.has_point(Vector2i(floori(xz.x/12.),floori(xz.y/12.)))
		var wet: float = region.wetness(xz) if dirt else maxf(region.weather.y,region.weather.z)
		var kind := -1
		if dirt:
			wet = maxf(wet,region.weights(xz).x)
			kind = 4 if region.weather.z*region.weights(xz).y>.55 else 2 if wet>.78 else 1 if wet>.25 else 0
		elif wet > .045:
			kind = 3 if region.weather.z>.45 else 5
		ground.kind[i] = kind
		ground.moisture[i] = wet
		ground.gain[i] = lerpf(o.dust,o.water,wet) if dirt else o.water*wet
		if f.usable(i) and kind >= 0 and (source < 0 or dirt):
			source = kind
	ground.emit_motion(f.chassis,f.velocity,f.angular_velocity,t,Vector4.ZERO,f.radii)
	slip_power = 0.0
	state = "Rolling"
	var peak := 0.0
	for i in 4:
		heat[i] = maxf(0,heat[i]-dt*0.11)
		if not f.usable(i):
			continue
		var w = t.wheels[i]
		var forward: Vector3 = (-f.chassis.basis.z).rotated(f.chassis.basis.y,w.steer_rad).slide(w.normal).normalized()
		var right := forward.cross(w.normal)
		var v: Vector3 = f.velocity+f.angular_velocity.cross(w.point-f.chassis.origin)
		var along := v.dot(forward)
		var across := v.dot(right)
		var tread: float = -w.spin_rate*f.radii[i]
		var slide := absf(tread-along)
		var locked := absf(along)>3 and absf(tread)<0.24*absf(along)
		var spin: bool = t.burnout and absf(w.drive_n)>1.0 and slide>1.0
		var friction := absf(w.force_n.x)*slide+absf(w.force_n.y*across)
		var watts := maxf(friction,0.13*w.load_n*(slide+absf(across)))
		slip_power += watts*0.001
		var slip := maxf(smoothstep(1.1,8,slide),smoothstep(0.9,6.5,absf(across)))
		var dose := slip*smoothstep(350,11000,watts)*clampf(w.load_n/2450.,0.16,1.2)
		if spin:
			dose = maxf(dose,smoothstep(1250,4200,t.rpm))
		if dose>peak and dose>0.01:
			peak = dose
			state = "Burnout" if spin else "Lockup" if locked else "Drift" if absf(across)>1.65 else "Wheelspin"
		heat[i] = minf(1,heat[i]+dt*dose*0.92)
		var dir := signf(tread) if absf(tread)>0.8 else signf(along)
		var contact: Vector3 = w.point+w.normal*0.115-forward*0.12*dir
		var side := -1.0 if i%2==0 else 1.0
		var speed := maxf(absf(tread),v.length())
		var wake := v*0.19-forward*dir*minf(speed*0.1,2.8)
		var kind: int = ground.kind[i]
		var wet: float = ground.moisture[i]
		var corner = car.damage.wheels.corners[i]
		if corner.flat and not corner.loose:
			dose = maxf(dose,0.34*smoothstep(4.,21.,speed))
		if kind < 0 or kind in [3,5]:
			var smoking: float = dose*o.smoke*(1.-wet)*lerpf(0.64,1.33,heat[i]*o.heat)
			if smoking>0.005:
				var color: Color = o.rubber.srgb_to_linear()
				color.a = clampf(0.26+0.26*smoking,0,0.66)
				var jet := wake+right*(side*0.48+across*0.25)+Vector3.UP*(0.34 if locked else 0.52)
				cloud.puff(i,dt,smoking*(48 if spin else 39),contact,jet,color,0.65*o.size,o.life*(0.67 if locked else 1.),3.9*o.grow,1.13*o.curl)
		else:
			var pace := maxf(smoothstep(1.8,16.0,v.length()),slip)
			var dust: float = pace*pow(1.0-wet,2)*o.dust
			if dust>0.003:
				var earth: Color = o.earth.srgb_to_linear()
				earth.a = 0.41
				var stream := wake+right*(side*0.63+across*0.24)
				cloud.puff(i,dt,dust*23,contact,stream+Vector3.UP*(0.88-0.31*o.settle),earth,0.85*o.grain,o.hang,5.2,1.37)
				earth.a = 0.58
				cloud.puff(i+4,dt,dust*16,contact,stream+Vector3.UP*(0.42-0.25*o.settle),earth,0.48*o.grain,1.15,1.55,0.62)
		if kind >= 0:
			var spray: float = wet*o.water*smoothstep(1,23,speed*o.speed)
			if spray>0.002:
				var mist := Color(0.59,0.68,0.78,0.27) if kind in [3,5] else Color(0.25,0.17,0.09,0.28)
				cloud.puff(i+8,dt,spray*33,contact,wake+right*side*o.spread+Vector3.UP*0.67,mist,0.41*o.drop,1.46,2.25*o.spread,0.82)
	motor(car,dt,o,0)

func motor(car, dt: float, o: Dictionary, slot: int) -> void:
	var data: Dictionary = car.get_motor_audio_telemetry()
	sockets(car.body.systems.engine_site,car.body.systems.cooler_site)
	oil = smoothstep(.35,.92,1.-float(data.EngineHealth))
	engine(car._car.global_transform,car.body.linear_velocity,data,dt,o,slot)

func engine(xf: Transform3D, velocity: Vector3, data: Dictionary, dt: float, o: Dictionary, slot: int) -> void:
	var loss := 1.0-float(data.EngineHealth)
	var heat_level := smoothstep(96,121,data.EngineTemperature)
	var vapour := maxf(heat_level,smoothstep(0.28,1,1.0-data.CoolingHealth)*0.38)
	var speed := velocity.length()
	var air: Vector3 = velocity*0.23-velocity.limit_length(8)*o.wake*0.45
	var up: float = o.rise/(1.+speed*0.046)
	if loss>0.16:
		var c: Color = o.exhaust.srgb_to_linear().lerp(Color(0.019,0.022,0.029),oil)
		c.a = 0.19+0.42*loss
		var pos := xf*(engine_site+Vector3(0.31,0.20,0.04))
		cloud.puff(16+2*slot,dt,o.engine*(7+loss*31),pos,air+Vector3.UP*up*(0.86+0.57*loss-0.33*oil),c,0.42,1.45+loss*1.8+oil,1.1+loss*1.6,0.57)
	if vapour>0:
		var site := xf*(cooler_site+Vector3(-0.22,0.18,0.04))
		cloud.puff(17+2*slot,dt,vapour*46*o.engine,site,air+Vector3.UP*up*1.94*o.steam,Color(0.82,0.88,0.95,0.51),0.34,1.54,1.84*o.steam,0.85)
