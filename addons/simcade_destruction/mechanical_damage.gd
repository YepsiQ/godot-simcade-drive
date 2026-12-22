extends RefCounted

# All health fields are independent normalized values. Only local adapters
# consume them. No references to an audio player or to a shared tune.
const Telemetry = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
const Tire = preload("res://addons/simcade_drive/tire_model.gd")
const MAIN := [&"engine",&"radiator",&"circuit",&"gearbox",&"differential",&"rack"]
const CUTOFF := 132.0
const RESTART := 114.0
const STEP := 0.20

var engine := 1.0
var radiator := 1.0
var circuit := 1.0
var gearbox := 1.0
var differential := 1.0
var rack := 1.0
var brakes := PackedFloat32Array([1,1,1,1])
var coolant := 1.0
var temperature := 87.0
var misfire := 0.0
var stalled := false
var torque := 1.0
var efficiency := 1.0
var shift_time := 0.0
var shift_total := 0.0
var gear_limit := 6
var top_gear := 6
var diff_side := -1.0
var skew := -1.0
var rig := {}
var engine_site := Vector3(-0.18,0.78,-1.46)
var cooler_site := Vector3(0.13,0.57,-1.93)
var strike_site := Vector3.ZERO
var scrape_time := 0.0
var settings
var _rng := RandomNumberGenerator.new()
var _next_skip := 0.0
var _skip_left := 0.0
var _pulse := 0.0

func _init(config) -> void:
	settings = config
	_rng.randomize()

func cooling() -> float:
	return radiator*circuit*coolant

func snapshot() -> Dictionary:
	return {
		"EngineHealth":engine, "CoolingHealth":cooling(),
		"TransmissionHealth":gearbox, "EngineTemperature":temperature,
		"MisfireIntensity":misfire, "EngineStalled":stalled,
		"DrivetrainEfficiency":efficiency
	}

func reset() -> void:
	for part in MAIN:
		set(part,1.0)
	brakes.fill(1.0)
	temperature = 87.0
	coolant = 1.0
	skew = -1.0
	diff_side = -1.0
	stalled = false
	engine_site = Vector3(-0.18,0.78,-1.46)
	cooler_site = Vector3(0.13,0.57,-1.93)
	if not rig.is_empty():
		var adapter = preload("res://addons/simcade_destruction/fleet_adapter.gd")
		engine_site = adapter.vec(rig.mechanics.engine)
		cooler_site = adapter.vec(rig.mechanics.cooler)
	shift_time = 0.0
	shift_total = 0.0
	scrape_time = 0.0
	_clear_skip()
	refresh()

func restart() -> bool:
	if not stalled:
		return true
	if engine<=0.065 or temperature>=RESTART:
		return false
	stalled = false
	_clear_skip()
	refresh()
	return true

func _clear_skip() -> void:
	_next_skip = 0.19
	_skip_left = 0.0
	misfire = 0.0

func _lose(part: StringName, amount: float, manual := false) -> void:
	if amount<=0:
		return
	var prev: float = get(part)
	var health := maxf(0,prev-amount)
	set(part,0.0 if health<0.0001 else health)
	# An impact stall at low compression gets a restart window. A seized
	# engine or a thermally tripped one cannot be restarted immediately.
	var cutoff := 0.13 if settings.collision_lab and not manual else 0.21
	if part==&"engine" and ((prev>cutoff and engine<=cutoff) or engine<=0.065):
		stalled = true
		_clear_skip()

func adjust(part: StringName, i: int, restore: bool) -> void:
	if part==&"brake":
		brakes[i] = 1.0 if restore else maxf(0.0,snappedf(brakes[i]-STEP,0.01))
	elif part in MAIN:
		if restore:
			set(part,1.0)
			if part==&"engine":
				_clear_skip()
				stalled = temperature>=CUTOFF
			if part in [&"radiator",&"circuit"]:
				coolant = 1.0
			if part==&"gearbox":
				shift_time = 0.0
		else:
			if part==&"rack":
				skew = -1.0 if i%2==0 else 1.0
			if part==&"differential":
				diff_side = -1.0 if i%2==0 else 1.0
			_lose(part,STEP,true)
	refresh()

func _near(p: Vector3, span: Vector3, q: Vector3) -> Vector3:
	return p+span*clampf((q-p).dot(span)/maxf(span.length_squared(),0.0001),-1,1)

func strike(car, p: Vector3, normal: Vector3, span: Vector3, kj: float) -> void:
	var load: float = maxf(kj-5.0,0.0)*settings.system_gain
	if load<=0:
		return
	var site := _near(p,span,Vector3(0,0.51,-1.81))
	var middle := 1.0-smoothstep(0.19,1.12,absf(site.x))
	var low := 1.0-smoothstep(0.77,1.22,p.y)
	var front := smoothstep(0.80,1.79,-p.z)*low
	var rear := smoothstep(0.87,1.87,p.z)*low
	if not rig.is_empty():
		front = smoothstep(-float(rig.zones.front[1]),-float(rig.zones.front[0])*0.86,-p.z)*low
		rear = smoothstep(float(rig.zones.rear[0]),float(rig.zones.rear[1])*0.86,p.z)*low
		middle = 1.0-smoothstep(0.19,float(rig.sizes.width)*0.62,absf(site.x))
	var longitudinal := 0.31+0.69*absf(normal.z)
	# Read accumulated XPBD compression on the loaded pair of rails.
	var rails: PackedVector4Array = car.structure.cage.rails
	var left := site.x<0.0
	var outer := rails[0 if left else 3].z
	var inner := rails[1 if left else 2].z
	var crush := clampf(lerpf(outer,inner,middle),0.0,0.51)
	var breach := smoothstep(0.058,0.32,crush)
	var nose := front*longitudinal*(0.41+0.59*middle)
	if front>0:
		if rig.is_empty():
			engine_site = Vector3(clampf(site.x,-0.45,0.45),0.78,-1.56+0.61*crush)
			cooler_site = Vector3(clampf(site.x,-0.57,0.57),0.62,-1.97+crush)
		else:
			cooler_site.z = rig.mechanics.cooler[2]+crush
			if not rig.mechanics.mid:
				engine_site.z = rig.mechanics.engine[2]+0.61*crush
		_lose(&"radiator",load*nose*(0.55+0.57*breach)/149.0)
		_lose(&"circuit",load*front*(0.24+0.67*(1.0-middle)+0.32*breach)/242.0)
	var back_frame: PackedVector4Array = car.kit.rear_rails
	var behind := back_frame[1 if left else 2].z
	if not rig.is_empty() and rig.mechanics.mid:
		nose = rear*longitudinal*(0.41+0.59*middle)
		breach = smoothstep(0.058,0.32,behind)
		engine_site.z = rig.mechanics.engine[2]-0.61*behind
	_lose(&"engine",load*nose*(0.18+0.92*breach)/239.0)
	var tunnel := (1.0-smoothstep(0.28,1.25,absf(p.z+0.39)))*low
	if not rig.is_empty():
		tunnel = (1.0-smoothstep(0.28,rig.sizes.wheelbase*0.49,absf(p.z-rig.mechanics.gearbox[2])))*low
	_lose(&"gearbox",load*(0.49*nose*breach+0.34*tunnel+0.11*rear)/226.0)
	var forward_axle: bool = not rig.is_empty() and rig.mechanics.differential[2]<0
	var axle_load := front if forward_axle else rear
	if axle_load>0.0:
		var crush_back := crush if forward_axle else behind
		diff_side = -1 if p.x<0 else 1
		_lose(&"differential",load*axle_load*(0.29+0.53*smoothstep(0.04,0.27,crush_back))/229.0)
	var bias := 0.0
	var total := 0.0
	for i in 4:
		var hub: Vector3 = car._hubs[i]+Vector3.UP*0.34
		var gap := (_near(p,span,hub)-hub).abs()
		var weight := (1.0-smoothstep(0.26,0.84,gap.x))*(1.0-smoothstep(0.23,1.02,gap.z))
		weight *= 1.0-smoothstep(0.27,0.81,gap.y)
		var dose := load*weight*(0.42+0.58*absf(normal.x))/246.0
		brakes[i] = maxf(0,brakes[i]-dose)
		if i<2:
			bias += dose*signf(hub.x)
			total += dose
	if absf(bias)>0.003:
		skew = signf(bias)
	_lose(&"rack",total*0.6+absf(bias)*0.15)
	if load>90:
		strike_site = p
		scrape_time = minf(1.05,load/215.0)
	refresh()

func refresh() -> void:
	var box_loss: float = (1.0-gearbox)*settings.drive_loss
	var axle_loss: float = (1.0-differential)*settings.drive_loss
	efficiency = clampf((1.0-minf(0.86,0.47*box_loss))*(1.0-minf(0.89,0.58*axle_loss)),0.0,1.0)
	if settings.collision_lab:
		gear_limit = 3 if gearbox<0.08 else 4 if gearbox<0.22 else top_gear
	else:
		gear_limit = 3 if gearbox<0.14 else 4 if gearbox<0.33 else top_gear
	var loss := 1.0-engine
	var compression: float = (0.088*loss+0.75*smoothstep(0.12,1.0,loss))*settings.engine_loss
	var hot := 0.57*smoothstep(103.0,CUTOFF,temperature)
	torque = 0.0 if stalled else maxf(0.085,1.0-compression)*(1.0-hot)*(1.0-misfire)

func step(dt: float, throttle: float, rpm_ratio: float, speed: float) -> void:
	scrape_time = maxf(0.0,scrape_time-dt)
	shift_time = maxf(0.0,shift_time-dt)
	var demand := clampf(throttle*(0.53+0.47*rpm_ratio),0.0,1.0)
	var air := smoothstep(0.0,32.0,absf(speed))
	var thermal_dt: float = dt*settings.heat_rate
	if stalled:
		temperature = maxf(82.0,temperature-thermal_dt*(0.72+air+cooling()))
	else:
		var leak := (1.0-circuit)*0.006+maxf(0,0.72-radiator)*0.0045
		coolant = maxf(0.0,coolant-leak*thermal_dt*(0.36+demand))
		var intact := cooling()
		var heat := (0.71+3.94*demand)*(1.0-intact)
		var rejection := (temperature-(87.0+4.0*demand))*((0.112+0.11*air)*intact+0.006)
		temperature = clampf(temperature+(heat-rejection)*thermal_dt,82.0,138.0)
		if temperature>113.0:
			_lose(&"engine",0.023*thermal_dt*smoothstep(113.0,CUTOFF,temperature))
		if temperature>=CUTOFF:
			stalled = true
	if engine<0.46 and not stalled:
		_next_skip -= dt
		_skip_left -= dt
		var fault := 1.0-smoothstep(0.05,0.46,engine)
		if _next_skip<=0:
			_skip_left = _rng.randf_range(0.055,0.185)
			_next_skip = _skip_left+_rng.randf_range(0.12,0.85)*(1.28-0.54*demand)
			_pulse = _rng.randf_range(0.50,0.95)
		misfire = minf(0.92,_pulse*(0.32+0.68*fault)*settings.engine_loss) if _skip_left>0 else 0.0
	else:
		misfire = 0.0
	refresh()

func apply_brakes(state: PhysicsDirectBodyState3D, data: Telemetry, pedal: float) -> void:
	if pedal<=0.0:
		return
	var up := state.transform.basis.y
	for i in 4:
		var w := data.wheels[i]
		if not w.grounded or brakes[i]>=1.0 or w.load_n<=1.0:
			continue
		var fwd := (-state.transform.basis.z).rotated(up,w.steer_rad).slide(w.normal).normalized()
		var offset := w.point-state.transform.origin+up*Tire.ROLL_CENTER
		var along := state.get_velocity_at_local_position(offset).dot(fwd)
		if along*w.force_n.x>=0.0:
			continue
		# Undo only the service brake's longitudinal share, at this patch.
		# Keep rolling/flat resistance and lateral capacity from the 04 pilot.
		var braking := maxf(0.0,absf(w.force_n.x)-w.resistance_n)
		var lost := clampf((1.0-brakes[i])*settings.brake_loss,0.0,1.0)
		var delta := -signf(w.force_n.x)*braking*lost
		state.apply_force(fwd*delta,offset)
		w.force_n.x += delta
