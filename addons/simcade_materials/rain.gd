extends RefCounted

# Units: kilometres/hour at the lab boundary, metres and seconds inside.
# Both glass passes and all body materials sample the same stored water.
var surfaces: Array[ShaderMaterial] = []
var speed := 0.0
var film := 0.86
var beads := 0.84
var supply := 0.8
var arrivals := 0.0
var inertia := 0.0
var phase := 0.25
var travel := [Vector3(0.025,0,0),Vector3(0.075,0,0)]
var natural := true
var release := preload("res://addons/simcade_materials/release.gd").new()

func attach(shell: Node3D, c: Dictionary) -> void:
	var adapter := preload("res://addons/simcade_materials/rain_surfaces.gd").new()
	surfaces = adapter.bind(shell,c)
	for m in surfaces:
		m.set_shader_parameter("slide_table",release.texture)
	configure(c)
	film = 0.
	beads = 0.
	supply = 0.

func configure(c: Dictionary) -> void:
	for m in surfaces:
		m.set_shader_parameter("water_shape",Vector4(c.density,c.radius,c.depth,c.reflection))
		m.set_shader_parameter("water_mix",Vector4(c.small,c.adhesion,c.trail,c.merge))
		m.set_shader_parameter("water_glass",Vector2(c.pane_count,c.pane_motion))

var _release_task := -1

func finish_release() -> void:
	if _release_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_release_task)
		_release_task = -1
		release.upload()

func advance(dt: float,c: Dictionary, parallel := false) -> void:
	dt = minf(dt,0.08)
	var rain: float = c.rain
	var prior := speed
	speed = c.speed
	var accel := (speed-prior)/maxf(0.001,dt*50.0)
	inertia = lerpf(inertia,accel,1.0-exp(-dt*4.4))
	var wind := speed/155.0
	var air: float = (1.85*wind*wind/(0.76+wind*wind) + inertia*0.46)*c.wind
	var drying: float = dt*c.drying*(1.0+0.64*wind)/(0.62+c.adhesion*0.56)
	supply = move_toward(supply,rain,dt*1.3)
	beads = move_toward(beads,sqrt(rain),dt*(0.22+rain*0.48) if beads<sqrt(rain) else drying*0.051)
	film = move_toward(film,pow(rain,0.55),dt*0.23 if film<pow(rain,0.55) else drying*0.027)
	arrivals += dt*supply
	# Two independent integrals. Each resets ONLY when its blend weight is zero.
	# No time * current speed UV jump on acceleration, braking or tunnel entry.
	var step: float = dt*c.flow/(0.46+0.58*c.adhesion)
	var stride := step*(0.47+0.71*absf(air))
	for i in 2:
		var age := fposmod(phase+0.5*i,1.0)
		var part := step
		if age+stride >= 1.0:
			travel[i] = Vector3.ZERO
			part *= (age+stride-1.0)/stride
		travel[i] += Vector3(c.gravity*0.092,air*0.216,0.0)*part
	phase = fposmod(phase+stride,1.0)
	# Independent of the legacy A phase. Relative pressure at 100 km/h = 1.
	var pressure: float = pow(speed/100.,2.)*c.wind*c.release_air
	var load_air: float = pressure/(1.+.060*pressure)+inertia*.46*c.wind*c.release_air
	# Dry panels cannot sample slide_table. Keep film, airflow and drying live.
	if beads>0. or supply>0.:
		if parallel:
			# A separate history, image and settings snapshot per vehicle.
			var step_table := release.advance.bind(dt,c.duplicate(),load_air,pressure,supply,beads)
			_release_task = WorkerThreadPool.add_task(step_table)
		else:
			release.advance(dt,c,load_air,pressure,supply,beads)
			release.upload()
	var state := Vector4(film*c.wetness,beads,arrivals,supply)
	var motion := Vector4(c.gravity,air,wind,phase)
	var offsets := Vector4(travel[0].x,travel[0].y,travel[1].x,travel[1].y)
	for m in surfaces:
		m.set_shader_parameter("use_release",natural)
		m.set_shader_parameter("air_pressure",pressure)
		m.set_shader_parameter("water_state",state)
		m.set_shader_parameter("water_motion",motion)
		m.set_shader_parameter("water_offsets",offsets)
