extends Node

# Only the 06 scene owns this bus. All spatial paths feed the same destination
# so a future world/room router can replace its send without touching physics.
const BUS := &"DL06 Contacts"
var BANK := ProjectSettings.globalize_path("res://addons/simcade_destruction/audio/").trim_suffix("/") + "/"
const Object04 = preload("res://addons/simcade_destruction/breakable_object.gd")
const K = Object04.Kind
const KEYS := ["body","crush","plastic","glass","wood","rail","stone","drop","drag","rim"]
const VOICES := 16
const LOOPS := 4

class Voice:
	var node := AudioStreamPlayer3D.new()
	var key := ""
	var base_db := -60.0
	var follow: Node3D
	var offset := Vector3.ZERO
	var stamp := -10.0
	var start := -10.0
	var target := 0.0
	var envelope := 0.0
	var priority := 0.0

var config
var bank: Dictionary
var samples := {}
var enabled := {}
var heard := {}
var last_title := "Awaiting contact"
var raw_title := ""
var raw_key := ""
var active := 0
var dragging := 0
var last_energy := 0.0
var _voices: Array[Voice] = []
var _loops: Array[Voice] = []
var _solo := AudioStreamPlayer.new()
var _solo_end := 0.0
var _clock := 0.0
var _rng := RandomNumberGenerator.new()
var _last := {}
var _gates := {}
var _cursor := {}
var _drag_index := 0
var _pending: Array[Dictionary] = []

func setup(settings) -> bool:
	config = settings
	_rng.randomize()
	bank = JSON.parse_string(FileAccess.get_file_as_string(BANK+"bank.json"))
	if bank.get("schema")!="dl06_cc0_v1":
		return false
	AudioServer.add_bus()
	var idx := AudioServer.bus_count-1
	AudioServer.set_bus_name(idx,BUS)
	AudioServer.set_bus_send(idx,&"Master")
	var safety := AudioEffectHardLimiter.new()
	safety.ceiling_db = -1.8
	AudioServer.add_bus_effect(idx,safety)
	var total := 0
	for key in KEYS:
		enabled[key] = true
		heard[key] = 0
		_cursor[key] = 0
		var clips: Array[AudioStreamWAV] = []
		for item in bank.families[key].clips:
			var clip := AudioStreamWAV.load_from_file(BANK+item.file)
			if not clip or clip.get_length()<0.05:
				return false
			if key=="drag":
				clip.loop_begin = 0
				clip.loop_end = clip.data.size()>>1
				clip.loop_mode = AudioStreamWAV.LOOP_FORWARD
			clips.append(clip)
			total += 1
		samples[key] = clips
	for i in VOICES+LOOPS:
		var v := Voice.new()
		v.node.bus = BUS
		v.node.unit_size = 7.0
		v.node.max_distance = 90.0
		v.node.max_db = -1.75
		v.node.panning_strength = 2.65
		v.node.attenuation_filter_cutoff_hz = 8600
		v.node.attenuation_filter_db = -12
		v.node.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(v.node)
		if i<VOICES:
			_voices.append(v)
		else:
			_loops.append(v)
	_solo.bus = BUS
	add_child(_solo)
	print("06 sound | ",total," clips | ",KEYS.size()," families | ",AudioServer.get_driver_name()," | ",AudioServer.output_device)
	return true

func _exit_tree() -> void:
	var idx := AudioServer.get_bus_index(BUS)
	if idx>0:
		AudioServer.remove_bus(idx)

func mix_level(key: String) -> float:
	if not enabled.get(key,false):
		return 0
	var group := 1.0
	match key:
		"crush": group = config.crush_volume
		"glass": group = config.glass_volume
		"drop","drag","rim": group = config.debris_volume
		"rail","wood","stone": group = config.environment_volume
	return group*config.crash_volume

func toggle(key: String) -> void:
	enabled[key] = not enabled[key]
	if not enabled[key]:
		for v: Voice in _voices+_loops:
			if v.key==key:
				v.node.stop()
				v.follow = null
		if raw_key==key:
			stop_preview()

func stop_preview() -> void:
	_solo.stop()
	_solo.stream = null
	raw_key = ""
	raw_title = ""

func preview(key: String) -> void:
	# A/B the actual CC0 file before mono fold-down, fades, EQ, variable
	# pitch and impact layering. Keep a project-only fallback for portability.
	stop_preview()
	var items: Array = bank.families[key].clips
	var index: int = _cursor[key]%items.size()
	_cursor[key] = index+1
	var item: Dictionary = items[index]
	var src: Dictionary = bank.sources[item.id]
	var orig := String(bank.get("originals", ""))
	var path := orig.path_join(item.id+".ogg") if not orig.is_empty() else ""
	var original := AudioStreamOggVorbis.load_from_file(path) if FileAccess.file_exists(path) else null
	var offset: float = item.start if original else 0.0
	_solo.stream = original if original else samples[key][index]
	_solo_end = offset+float(item.end)-float(item.start)
	raw_key = key
	raw_title = ("Raw" if original else "WAV")+" · "+str(src.author)+" · "+str(item.id)
	_solo.volume_db = -5.5+linear_to_db(maxf(0.00001,config.crash_volume))
	_solo.play(offset)

func _gain(v: Voice) -> float:
	var level := mix_level(v.key)
	if raw_key!="":
		level *= 0.06
	return v.base_db+linear_to_db(maxf(level,0.00001))

func _process(_dt: float) -> void:
	if raw_key!="":
		_solo.volume_db = -5.5+linear_to_db(maxf(0.00001,config.crash_volume))
		if not _solo.playing or _solo.get_playback_position()>=_solo_end:
			stop_preview()

func reset() -> void:
	for v: Voice in _voices+_loops:
		v.node.stop()
		v.follow = null
		v.envelope = 0
	_pending.clear()
	_gates.clear()
	stop_preview()

# A pooled body can be reassigned before a sound finishes fading.
func release_source(actor: Node3D) -> void:
	for v: Voice in _voices+_loops:
		if v.follow==actor:
			v.follow = null

func tick(dt: float) -> void:
	_clock += dt
	for i in range(_pending.size()-1,-1,-1):
		var e := _pending[i]
		if _clock>=e.time:
			_shot(e.key,e.pos,e.db,e.pitch)
			_pending.remove_at(i)
	active = 0
	dragging = 0
	for v in _voices:
		if v.node.playing:
			active += 1
			if is_instance_valid(v.follow) and v.follow.is_inside_tree():
				v.node.global_position = v.follow.to_global(v.offset)
			v.node.volume_db = _gain(v)
		else:
			v.follow = null
	for v in _loops:
		if v.key=="":
			continue
		var live := _clock-v.stamp<0.155 and is_instance_valid(v.follow)
		var aim := 1.0 if live else 0.0
		v.envelope = move_toward(v.envelope,aim,dt*(16.0 if live else 5.5))
		if v.envelope<=0:
			v.node.stop()
			v.key = ""
			v.follow = null
			continue
		if live:
			v.node.global_position = v.follow.to_global(v.offset)
		v.node.pitch_scale = lerpf(v.node.pitch_scale,v.target,1.0-exp(-dt*13))
		v.node.volume_db = _gain(v)+linear_to_db(v.envelope)
		dragging += 1

func _pick(key: String, count: int) -> int:
	var index := _rng.randi_range(0,count-1)
	if count>1 and index==_last.get(key,-1):
		index = (index+_rng.randi_range(1,count-1))%count
	_last[key] = index
	return index

func _shot(key: String, pos: Vector3, db: float, pitch := 1.0, follow: Node3D = null, bass := false) -> void:
	if mix_level(key)<0.001:
		return
	var camera := get_viewport().get_camera_3d()
	var distance := pos.distance_to(camera.global_position) if camera else 0.0
	if distance>90.0:
		return
	var priority := db-20*log(maxf(1.0,distance/7.0))/log(10.0)
	var tag := "chassis" if bass else key
	var wait := 0.115 if key in ["drop","glass","plastic","wood","rim"] else 0.073
	if _gates.has(tag):
		var prev: Vector2 = _gates[tag]
		if _clock-prev.x<wait and priority<prev.y+5.5:
			return
	var selection: Voice
	var weakest := INF
	var same := 0
	for candidate in _voices:
		if not candidate.node.playing and _clock-candidate.start>0.025:
			selection = candidate
			weakest = -INF
		else:
			if candidate.key==key:
				same += 1
			var remaining := candidate.priority-16*(_clock-candidate.start)
			if remaining<weakest:
				weakest = remaining
				selection = candidate
	if not selection or weakest>=priority or (same>=3 and db< -6):
		return
	var v := selection
	_gates[tag] = Vector2(_clock,priority)
	var count: int = samples[key].size()-(1 if key=="crush" else 0)
	var index := count if bass else _pick(key,count)
	v.node.stop()
	v.key = key
	v.start = _clock
	v.priority = priority
	v.follow = follow
	if follow:
		v.offset = follow.to_local(pos)
	v.base_db = db-0.64*minf(9,active)+_rng.randf_range(-1,0.4)
	v.node.global_position = pos
	v.node.stream = samples[key][index]
	v.node.pitch_scale = clampf(pitch*_rng.randf_range(0.91,1.075),0.50,1.42)
	v.node.volume_db = _gain(v)
	v.node.play()
	active += 1
	heard[key] += 1
	last_title = bank.families[key].title

func slide(owner: Node3D, pos: Vector3, speed: float, kg: float, rubber := false) -> void:
	if speed<1.35 or mix_level("drag")<=0.001:
		return
	var v: Voice
	for loop in _loops:
		if loop.follow==owner:
			v = loop
			break
		if not v and loop.key=="":
			v = loop
	if not v:
		return
	var pace := smoothstep(1.3,24.0,speed)
	if v.key=="":
		v.key = "drag"
		v.follow = owner
		v.envelope = 0
		var index := 2 if rubber else (_drag_index%2)
		if not rubber:
			_drag_index += 1
		v.node.stream = samples.drag[index]
		v.node.volume_db = -65
		v.node.pitch_scale = 0.80+0.31*pace
		v.node.global_position = pos
		v.node.play(_rng.randf_range(0.0,0.21))
		heard.drag += 1
		last_title = bank.families.drag.title
	v.stamp = _clock
	v.offset = owner.to_local(pos)
	v.base_db = -25.0+10.0*pace+minf(5.0,sqrt(kg)*0.37)
	v.target = 0.70+0.5*pace

func car_contact(body: RigidBody3D, hit, depth: float) -> void:
	if hit.other is Object04 or hit.other.has_method("struck"):
		return
	if hit.other.has_method("reset_history") and hit.other.get_instance_id()<body.get_instance_id():
		return
	var pos := body.to_global(hit.point)
	var kj: float = hit.energy_kj
	var speed: float = hit.closing
	var weight: float = hit.other.mass if hit.other is RigidBody3D else body.mass
	var strength := clampf(0.61*sqrt(kj/122.0)+0.21*speed/21.0+0.18*depth/0.23,0,1.12)
	last_energy = kj
	if weight<55:
		_shot("drop",pos,-23+minf(11,speed*0.57),0.96,hit.other)
		return
	var db := -21.0+strength*16.4
	var pitch := 1.12-0.23*strength
	_shot("body",pos,db,pitch)
	if hit.other is StaticBody3D:
		_shot("stone",pos,db-4.0,0.88-0.21*strength)
	if kj>=36.0 and depth>0.065:
		_shot("crush",pos,db-1.0,0.89-0.07*strength,null,true)
		if _pending.size()<5:
			_pending.append({"key":"crush","time":_clock+_rng.randf_range(0.034,0.086),
				"pos":pos,"db":db-1.6,"pitch":pitch*0.91})
	if absf(hit.point.x)>0.55 and absf(absf(hit.point.z)-1.27)<0.42 and hit.point.y<0.30:
		_shot("rim",pos,db-4.6,0.67)
	elif absf(hit.point.z)>1.67 and kj>9 and kj<72:
		_shot("plastic",pos,db-3.5,0.79)

func environment(kind: int, pos: Vector3, speed: float, kg: float, ratio: float) -> void:
	var strength := clampf(0.35*ratio+0.48*speed/20+minf(0.22,sqrt(kg)/54.0),0.04,1.0)
	var db := -21.0+strength*15.0
	var key := "rail"
	match kind:
		K.FENCE,K.CRATE,K.BENCH,K.PALLET: key = "wood"
		K.CONCRETE: key = "stone"
		K.BIN: key = "plastic"
	_shot(key,pos,db,clampf(1.0-sqrt(kg)*0.032,0.54,1.07))
	if kg>=60 and speed>5.0:
		_shot("body",pos,db-2.0,0.84)
	if kg>500 and speed>10.0:
		_shot("crush",pos,db-1.0,0.89,null,true)

func fracture(pos: Vector3, energy: float, lens: bool) -> void:
	_shot("glass",pos,-18.0+minf(9.0,energy*0.083),1.21 if lens else 0.95)

func release(body: RigidBody3D, family: String, kj: float) -> void:
	var db := -15.0+minf(6.5,kj/20)
	_shot(family,body.global_position,db,0.88,body)

func landing(body: RigidBody3D, family: String, pos: Vector3, closing: float, slip: float) -> void:
	if closing>1.24:
		var db := -28.0+minf(14.0,sqrt(body.mass)*1.22+closing*1.32)
		_shot("rim" if family=="rim" else "drop",pos,db,clampf(1.08-sqrt(body.mass)*0.061,0.57,1.12),body)
		if family in ["wood","plastic","stone"] and closing>2.7:
			_shot(family,pos,db-3,0.85,body)
	if slip>1.6 and body.mass>2.2:
		slide(body,pos,slip,body.mass,family in ["rim","plastic","wood"])
