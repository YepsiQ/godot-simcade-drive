class_name ProvingGroundWorld
extends Node3D
## Self-contained SimcadeDrive Complete Vehicle Framework proving ground.
##
## Combines all 6 vehicle technologies in one drivable arena with zero external or city dependencies:
##   - Zone 1: Handling & Suspension Strip (curbs, single bump, washboards, crest jump)
##   - Zone 2: Real GPU Deformable Dirt & Mud Track (DirtLab heightfield, ruts, sink, wheel spray, dynamic mud coat)
##   - Zone 3: Drift & Skidpad Apron (wide S-bends, 16m drift circle, slalom gates)
##   - Zone 4: 2.4 km High-Speed Acceleration & Braking Straight
##   - Zone 5: Crash Yard — Parked Target Car (DestructionLab car-to-car collision)
##   - Zone 6: Crash Yard — Oncoming Head-On Target Car
##   - Zone 7: Breakable Props Gauntlet (crates, pallets, fences, benches, bins, signs, rails, poles, concrete)

const Vehicle = preload("res://demo/framework_vehicle.gd")
const Fleet = preload("res://demo/framework_fleet.gd")
const Car = preload("res://addons/simcade_destruction/car.gd")
const FleetRuntime = preload("res://addons/simcade_destruction/runtime08/fleet_runtime.gd")
const BreakCourse = preload("res://addons/simcade_destruction/break_course.gd")
const PropCone = preload("res://addons/simcade_destruction/prop.gd")
const CollisionSound = preload("res://addons/simcade_destruction/collision_sound.gd")
const DirtRuntime = preload("res://addons/simcade_dirt/runtime/dirt_runtime.gd")
const StripRegion = preload("res://addons/simcade_dirt/strip_region.gd")
const Ground = preload("res://addons/simcade_dirt/ground.gd")
const FxSources = preload("res://addons/simcade_dirt/fx/sources.gd")
const FxProfiles = preload("res://addons/simcade_dirt/fx/profiles.gd")

const ASPHALT_DIR := "res://addons/simcade_dirt/textures/asphalt_02/"
const DIRT_DIR := "res://addons/simcade_dirt/textures/dry_mud_field_001/"

const TRACK_WIDTH := 12.0
const STRAIGHT_X := -68.0
const STRAIGHT_BRAKE := 2050.0
const STRAIGHT_END := 2400.0
const PAD_X := 62.0
const DRIFT_X := 120.0
const CRASH_PARK_X := -220.0
const CRASH_HEADON_X := -211.0
const CRASH_PROPS_X := BreakCourse.LANE # -202.0

const ZONES := [
	{"name": "Handling & Suspension", "pos": Vector3(0.0, 0.0, -4.0), "yaw": 0.0, "yard_lane": -1},
	{"name": "Deformable Dirt & Mud", "pos": Vector3(0.0, 0.0, -156.0), "yaw": 0.0, "yard_lane": -1},
	{"name": "Drift & Skidpad Apron", "pos": Vector3(DRIFT_X, 0.0, -10.0), "yaw": 0.0, "yard_lane": -1},
	{"name": "2.4 km High-Speed Straight", "pos": Vector3(STRAIGHT_X, 0.0, -6.0), "yaw": 0.0, "yard_lane": -1},
	{"name": "Crash Yard: Parked Target", "pos": Vector3(CRASH_PARK_X, 0.0, 148.0), "yaw": 0.0, "yard_lane": 0},
	{"name": "Crash Yard: Head-On Target", "pos": Vector3(CRASH_HEADON_X, 0.0, 148.0), "yaw": 0.0, "yard_lane": 1},
	{"name": "Breakable Props Gauntlet", "pos": Vector3(CRASH_PROPS_X, 0.0, 148.0), "yaw": 0.0, "yard_lane": 2},
]

const LIGHTING_PRESETS := [
	{
		"name": "Clear Day",
		"sun_pitch": -40.0, "sun_yaw": 38.0, "sun_energy": 2.1, "sun_color": Color("fff6e8"),
		"sky_top": Color("2566bd"), "sky_horizon": Color("9cc4e8"), "ground_bottom": Color("3b3834"),
		"ambient": 0.40, "exposure": 1.0, "fog": 0.00028, "fog_color": Color("a9c8e2"), "night": false,
	},
	{
		"name": "Golden Hour",
		"sun_pitch": -17.0, "sun_yaw": 54.0, "sun_energy": 2.35, "sun_color": Color("ffb878"),
		"sky_top": Color("1f4280"), "sky_horizon": Color("e89658"), "ground_bottom": Color("2e2620"),
		"ambient": 0.36, "exposure": 1.0, "fog": 0.00025, "fog_color": Color("d99a6c"), "night": false,
	},
	{
		"name": "Overcast Track",
		"sun_pitch": -56.0, "sun_yaw": 18.0, "sun_energy": 1.15, "sun_color": Color("d7e0eb"),
		"sky_top": Color("677688"), "sky_horizon": Color("aab6c2"), "ground_bottom": Color("373a3d"),
		"ambient": 0.48, "exposure": 0.96, "fog": 0.0009, "fog_color": Color("9eabb8"), "night": false,
	},
	{
		"name": "Night Proving Ground",
		"sun_pitch": -34.0, "sun_yaw": -42.0, "sun_energy": 0.65, "sun_color": Color("96baf0"),
		"sky_top": Color("0b1529"), "sky_horizon": Color("223860"), "ground_bottom": Color("0e141f"),
		"ambient": 0.36, "exposure": 1.10, "fog": 0.00045, "fog_color": Color("1a2a47"), "night": true,
	},
]

const SOIL_NAMES := ["Dry Dirt", "Damp Soil", "Deep Mud"]

var world_env: WorldEnvironment = WorldEnvironment.new()
var sun: DirectionalLight3D = DirectionalLight3D.new()
var lighting_index: int = 0

var ground: Ground = Ground.new()
var dirt: DirtRuntime = DirtRuntime.new()
var strip: StripRegion
var soil_frame: DirtRuntime.Frame = DirtRuntime.Frame.new()
var fx: FxSources = FxSources.new()
var fx_options: FxProfiles = FxProfiles.new()
var soil_mode: int = 2 # Default Deep Mud for unmistakable ruts & coating
var mud_coat_enabled: bool = true

var destruction_runtime: FleetRuntime = FleetRuntime.new()
var destruction_settings: Car.Settings = Car.Settings.new()
var break_course: BreakCourse = BreakCourse.new()
var cones: Array[PropCone] = []
var targets: Array[Vehicle] = []
var player: Vehicle

var active_zone: int = 0
var oncoming_running: bool = false
var oncoming_stopped: bool = false
var saved_packets: Dictionary = {}
var saving_snapshot: bool = false
var status_toast: String = ""
var _toast_timer: float = 0.0

var _asphalt_mat: StandardMaterial3D
var _dirt_shoulder_mat: StandardMaterial3D


func setup(temporary_cache: bool = false) -> bool:
	_setup_lighting()
	_asphalt_mat = _load_pbr_material(ASPHALT_DIR, 0.84, 0.72, 0.25)
	_asphalt_mat.uv1_triplanar = true
	_dirt_shoulder_mat = _load_pbr_material(DIRT_DIR, 0.92, 0.80, 0.30)
	_dirt_shoulder_mat.uv1_triplanar = true

	_build_handling_course()
	_build_drift_pad()
	_build_high_speed_straight()
	_build_crash_yard_floor()

	# Real DirtLab 08A GPU deformable soil strip at Z in [-240, -168]
	add_child(ground)
	if not ground.build(true, true, 480.0, true):
		push_error("ProvingGroundWorld: DirtLab ground failed to initialize")
		return false
	strip = StripRegion.new(ground, temporary_cache)
	if dirt.start(strip, DirtRuntime.Settings.new()) != OK:
		push_error("ProvingGroundWorld: DirtRuntime failed to start")
		return false
	dirt.terrain.follow_base = true
	set_soil_mode(soil_mode)
	add_child(fx)

	# Real DestructionLab 08B runtime, CC0 collision audio, breakable props, and 2 CarFab crash targets
	destruction_runtime.interior = FleetRuntime.Block.new()
	add_child(destruction_runtime)
	for flag: String in ["final_lab", "full_fleet", "fleet_lab", "collision_lab", "mechanical", "advanced", "materials", "full", "modern"]:
		destruction_settings.set(flag, true)
	destruction_settings.duel = 0.0
	destruction_settings.sounds = CollisionSound.new()
	add_child(destruction_settings.sounds)
	if not destruction_settings.sounds.setup(destruction_settings):
		push_error("ProvingGroundWorld: CC0 collision sound bank failed to load")
		return false

	add_child(break_course)
	break_course.build(destruction_settings)
	_build_crash_yard_markers()

	# Spawn 2 CarFab crash targets: CF_08 (Parked Lane 0) and CF_J01 (Oncoming Lane 1)
	for target_cfg: Array in [[1, false, 4], [2, false, 5]]:
		var target := Vehicle.new()
		add_child(target)
		if not target.setup(destruction_runtime, destruction_settings, int(target_cfg[0]), false, bool(target_cfg[1]), int(target_cfg[2])):
			push_error("ProvingGroundWorld: failed to spawn target vehicle")
			return false
		targets.append(target)

	reset_targets(false)
	apply_lighting(0)
	return true


func attach_player(vehicle: Vehicle) -> void:
	if is_instance_valid(player):
		release_player(player)
	player = vehicle
	dirt.bind_simcade(player.body)
	player.damage.wheels._previous = player.body.terrain_contact
	dirt.attach_coat(player._car, player._wheels, player.frame.radii, fx.atlas)
	if not mud_coat_enabled and dirt.coat:
		dirt.coat.toggle()
	fx.sockets(player.body.systems.engine_site, player.body.systems.cooler_site)
	player.set_headlights(bool(LIGHTING_PRESETS[lighting_index].night))


func release_player(vehicle: Vehicle) -> void:
	if not is_instance_valid(vehicle):
		return
	dirt.detach_vehicle()
	dirt.unbind_simcade()
	destruction_runtime.pool.release_car(vehicle.damage)
	destruction_settings.sounds.release_source(vehicle.body)
	if vehicle.damage.ready_fields():
		vehicle.damage.repair()


func ready_all() -> bool:
	if not is_instance_valid(player) or not player.damage.ready_fields():
		return false
	for t: Vehicle in targets:
		if not t.damage.ready_fields():
			return false
	return dirt.is_ready()


func failed_any() -> bool:
	if is_instance_valid(player) and player.damage.failed_fields():
		return true
	for t: Vehicle in targets:
		if t.damage.failed_fields():
			return true
	return dirt.field.failed


func set_soil_mode(mode: int) -> void:
	soil_mode = posmod(mode, 3)
	dirt.set_surface(soil_mode)
	var wet: float = [0.05, 0.52, 0.92][soil_mode]
	# Keep global asphalt dry unless rain film is enabled; moisten only the DirtLab soil strip.
	var rain_w := player.materials.rain_intensity if is_instance_valid(player) and player.materials.rain_enabled else 0.0
	dirt.set_weather(rain_w, rain_w * 0.85, rain_w * 0.55)
	strip.moisten(wet)
	show_toast("DirtLab Soil: %s" % SOIL_NAMES[soil_mode])


func wash_vehicle() -> void:
	if dirt.coat:
		dirt.coat.clean()
	show_toast("Vehicle Washed (DirtLab Mud Coat Cleared)")


func toggle_mud_coat() -> bool:
	mud_coat_enabled = not mud_coat_enabled
	if dirt.coat:
		dirt.coat.toggle()
	show_toast("Dynamic Mud Coat: %s" % ("ON" if mud_coat_enabled else "OFF"))
	return mud_coat_enabled


func apply_lighting(idx: int) -> void:
	lighting_index = posmod(idx, LIGHTING_PRESETS.size())
	var cfg: Dictionary = LIGHTING_PRESETS[lighting_index]
	sun.rotation_degrees = Vector3(float(cfg.sun_pitch), float(cfg.sun_yaw), 0.0)
	sun.light_energy = float(cfg.sun_energy)
	sun.light_color = cfg.sun_color

	var sky_mat := world_env.environment.sky.sky_material as ProceduralSkyMaterial
	sky_mat.sky_top_color = cfg.sky_top
	sky_mat.sky_horizon_color = cfg.sky_horizon
	sky_mat.ground_bottom_color = cfg.ground_bottom
	sky_mat.ground_horizon_color = cfg.sky_horizon.lerp(cfg.ground_bottom, 0.55)

	var env := world_env.environment
	env.ambient_light_energy = float(cfg.ambient)
	env.tonemap_exposure = float(cfg.exposure)
	env.fog_density = float(cfg.fog)
	env.fog_light_color = cfg.fog_color

	var night := bool(cfg.night)
	break_course.lighting(night)
	if is_instance_valid(player):
		player.set_headlights(night)
	for t: Vehicle in targets:
		t.set_headlights(night)


func jump_to_zone(zone_idx: int, drop: float = 0.0) -> void:
	active_zone = posmod(zone_idx, ZONES.size())
	var z: Dictionary = ZONES[active_zone]
	if int(z.yard_lane) >= 0:
		reset_targets(true)
		if int(z.yard_lane) == 2:
			reset_props()
	if is_instance_valid(player):
		player.place(z.pos, float(z.yaw), drop)
		dirt.teleport(player.body.global_position)
		fx.clear()
	show_toast("Zone %d: %s" % [active_zone + 1, z.name])


func repair_player() -> void:
	if not is_instance_valid(player) or not ready_all() or saving_snapshot:
		return
	player.damage.repair()
	fx.clear()
	show_toast("Vehicle Repaired (Dent Field, Panels & Mechanics Restored)")


func reset_targets(do_repair: bool = true) -> void:
	if do_repair and not ready_all():
		return
	oncoming_running = false
	oncoming_stopped = false
	for i: int in targets.size():
		var t := targets[i]
		if do_repair:
			t.damage.repair()
		var lane_x := CRASH_PARK_X if i == 0 else CRASH_HEADON_X
		var lane_z := 79.0 if i == 0 else 34.0
		var yaw := 0.0 if i == 0 else PI
		t.place(Vector3(lane_x, 0.0, lane_z), yaw)
		t.body.controls.throttle = 0.0
		t.body.controls.brake = 1.0


func reset_props() -> void:
	break_course.reset()
	for cone: PropCone in cones:
		cone.restore()
	show_toast("Crash Yard Targets & Breakable Props Reset")


func save_damage_snapshot() -> void:
	if saving_snapshot or not ready_all():
		return
	saving_snapshot = true
	var key := "%s_%s" % [player.spec.id, "kit" if player.fit_kit else "stock"]
	var state := FleetRuntime.State.new()
	show_toast("Saving 3D Damage Snapshot...")
	get_tree().paused = true
	var packet := await state.export_damage(player.damage)
	get_tree().paused = false
	if packet.size() > 0:
		saved_packets[key] = packet
		show_toast("Saved Damage Snapshot (%.1f KiB)" % (packet.size() / 1024.0))
	else:
		show_toast("Damage Snapshot Save Failed")
	saving_snapshot = false


func load_damage_snapshot() -> void:
	if saving_snapshot or not ready_all():
		return
	var key := "%s_%s" % [player.spec.id, "kit" if player.fit_kit else "stock"]
	if not saved_packets.has(key):
		show_toast("No Saved Snapshot for %s" % player.spec.label)
		return
	var data := FleetRuntime.State.unpack(saved_packets[key])
	if FleetRuntime.State.restore_damage(player.damage, data, destruction_settings):
		show_toast("Restored 3D Damage Snapshot")
	else:
		show_toast("Snapshot Restore Mismatch")


func show_toast(msg: String) -> void:
	status_toast = msg
	_toast_timer = 3.2


func step_physics(dt: float, skip_dirt: bool = false) -> void:
	if _toast_timer > 0.0:
		_toast_timer = maxf(0.0, _toast_timer - dt)
		if _toast_timer <= 0.0:
			status_toast = ""

	destruction_settings.sounds.tick(dt)
	var eye := player.body.global_position
	player.damage.detail(0, false)
	player.damage.tick(dt, destruction_settings)
	destruction_runtime.pool.step(dt, eye, destruction_runtime.far_m + destruction_runtime.margin)

	# Trigger oncoming target car when player accelerates down Lane 1
	var yard_lane := int(ZONES[active_zone].yard_lane)
	if yard_lane == 1 and eye.z < 140.0 and not oncoming_stopped:
		oncoming_running = true

	for i: int in targets.size():
		var t := targets[i]
		var p := t.body.global_position
		var d := t.damage
		d.detail(destruction_runtime.level(eye.distance_to(p), d.lod), false)
		d.tick(dt, destruction_settings)
		if i == 1 and oncoming_running and (d.hit_age < 0.15 or d.body._contacts.has(player.body.get_instance_id()) or p.z > 146.0 or yard_lane != 1):
			oncoming_running = false
			oncoming_stopped = true
		var drive_oncoming := (i == 1 and oncoming_running)
		t.body.controls.shift_request = 1
		t.body.controls.throttle = 0.42 if drive_oncoming else 0.0
		t.body.controls.brake = 0.0 if (drive_oncoming or d.hit_age < 1.2) else 1.0
		t.step_visuals(dt, false)
		if d.lod < 2:
			fx.motor(t, dt, fx_options.values, i + 1)
		if p.y < -3.0:
			t.place(Vector3(CRASH_PARK_X if i == 0 else CRASH_HEADON_X, 0.0, 79.0 if i == 0 else 34.0), 0.0 if i == 0 else PI)

	player.frame.from_simcade(player.body, player.body.telemetry)
	if not skip_dirt:
		ground.shape_map.advance_relief(dt, ground.material)
		soil_frame.radii = player.frame.radii
		soil_frame.from_simcade(player.body, player.body.telemetry)
		dirt.step(dt, soil_frame)
		fx.sample(player, dt, fx_options.values, strip)
		dirt.render(dt, fx.ground.jets, fx.ground.wheel_angles, fx.source)


func step_frame(dt: float) -> void:
	if not is_instance_valid(player):
		return
	for t: Vehicle in targets:
		if t.damage.lod < 2:
			t.step_materials(dt, true)
	player.step_materials(dt, false)
	for t: Vehicle in targets:
		t.materials.finish_async()
	if dirt.is_ready():
		dirt.field.refresh()


func _setup_lighting() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sun_angle_max = 18.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = true
	env.ssao_radius = 1.15
	env.ssao_intensity = 1.1
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_bloom = 0.08
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	world_env.environment = env
	add_child(world_env)

	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 180.0
	sun.shadow_bias = 0.025
	sun.shadow_normal_bias = 1.2
	add_child(sun)


func _load_pbr_material(dir_res: String, roughness: float, normal_scale: float, uv_scale: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.roughness = roughness
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.uv1_scale = Vector3.ONE * uv_scale

	var alb_path := ProjectSettings.globalize_path(dir_res.path_join("albedo.jpg"))
	var alb := Image.load_from_file(alb_path)
	if alb and not alb.is_empty():
		alb.generate_mipmaps()
		mat.albedo_texture = ImageTexture.create_from_image(alb)

	var nor_path := ProjectSettings.globalize_path(dir_res.path_join("normal.jpg"))
	var nor := Image.load_from_file(nor_path)
	if nor and not nor.is_empty():
		nor.generate_mipmaps(true)
		mat.normal_enabled = true
		mat.normal_texture = ImageTexture.create_from_image(nor)
		mat.normal_scale = normal_scale
	return mat


func _track_height(s: float) -> float:
	if s >= 86.0 and s <= 89.0:
		return 0.035 * (1.0 - cos(TAU * (s - 86.0) / 3.0))
	if s >= 118.0 and s < 143.0:
		var u := minf(1.0, fmod(s - 118.0, 5.0) / 2.5)
		return 0.021 * (1.0 - cos(TAU * u))
	return 2.4 * (smoothstep(260.0, 286.0, s) - smoothstep(290.0, 316.0, s))


func _build_handling_course() -> void:
	var road := ArrayMesh.new()
	_add_road_strip(road, -45, 80, 1)
	_add_road_strip(road, 80, 144, 10)
	_add_road_strip(road, 144, 168, 1)
	_add_road_strip(road, 240, 405, 2)

	var body_node := StaticBody3D.new()
	body_node.collision_layer = 1 | 16
	add_child(body_node)
	var shape := CollisionShape3D.new()
	shape.shape = road.create_trimesh_shape()
	body_node.add_child(shape)

	# Deep chassis safety catch beneath the 12 m deformable DirtLab soil tiles
	var catch_shape := CollisionShape3D.new()
	var catch_box := BoxShape3D.new()
	catch_box.size = Vector3(24.0, 0.2, 72.0)
	catch_shape.shape = catch_box
	catch_shape.position = Vector3(0.0, -0.68, -204.0)
	body_node.add_child(catch_shape)

	# Asymmetric left-wheel curb for independent corner damping evaluation
	var curb_shape := CollisionShape3D.new()
	var curb_box := BoxShape3D.new()
	curb_box.size = Vector3(TRACK_WIDTH, 0.06, 3.2)
	curb_shape.shape = curb_box
	curb_shape.position = Vector3(-TRACK_WIDTH * 0.5, 0.03, -53.6)
	body_node.add_child(curb_shape)

	var road_mesh := MeshInstance3D.new()
	road_mesh.mesh = road
	road_mesh.layers = 2
	add_child(road_mesh)

	# Visual & solid drivable dirt shoulders flanking the Handling + DirtLab strip.
	# Top sits at y = -0.015 m (flush with the road and DirtLab edges) so wheels crossing |X| > 12 m
	# never fall into a void while DirtLab retains 100% ownership of [-12..+12, -240..-168].
	for side: float in [-1.0, 1.0]:
		var sh_center := Vector3(side * 36.0, -0.265, -180.0)
		var sh_size := Vector3(48.0, 0.5, 500.0)
		var sh_cs := CollisionShape3D.new()
		var sh_box := BoxShape3D.new()
		sh_box.size = sh_size
		sh_cs.shape = sh_box
		sh_cs.position = sh_center
		body_node.add_child(sh_cs)
		_add_box(sh_center, sh_size, _dirt_shoulder_mat)

	# Continuous safety ground apron around the entire proving ground outside the 24x72 m DirtLab strip
	# (four solid surrounding slabs forming a clean cutout strictly over X in [-12, +12], Z in [-240, -168]).
	var apron_slabs := [
		[Vector3(-196.0, -0.35, -1100.0), Vector3(368.0, 0.5, 2900.0)], # West of X = -12
		[Vector3(166.0, -0.35, -1100.0), Vector3(308.0, 0.5, 2900.0)],  # East of X = +12
		[Vector3(0.0, -0.35, 91.0), Vector3(24.0, 0.5, 518.0)],        # South of Z = -168 (beneath asphalt)
		[Vector3(0.0, -0.35, -1395.0), Vector3(24.0, 0.5, 2310.0)],    # North of Z = -240 (beneath crest/straight)
	]
	for slab: Array in apron_slabs:
		var a_cs := CollisionShape3D.new()
		var a_box := BoxShape3D.new()
		a_box.size = slab[1]
		a_cs.shape = a_box
		a_cs.position = slab[0]
		body_node.add_child(a_cs)

	var yellow := _solid_mat(Color("ffad39"))
	var white := _solid_mat(Color("f4efe0"))
	_add_box(curb_shape.position, curb_box.size, white)
	for n: int in 12:
		_add_box(curb_shape.position + Vector3(n - 5.75, 0.001, 0.0), Vector3(0.5, curb_box.size.y, curb_box.size.z + 0.003), yellow)
	for s in range(-20, 386, 8):
		var in_mud := s >= 166 and s <= 242
		var bollard_x := 11.2 if in_mud else 5.8
		for x: float in [-bollard_x, bollard_x]:
			var h := _track_height(float(s))
			_add_box(Vector3(x, h + 0.22, -float(s)), Vector3(0.12, 0.55, 0.12), white)
			_add_box(Vector3(x, h + 0.42, -float(s)), Vector3(0.13, 0.12, 0.13), yellow)

	var section_titles := [
		[52.0, "02   LEFT CURB"],
		[86.0, "03   SINGLE BUMP"],
		[118.0, "04   WASHBOARD"],
		[168.0, "05   DEFORMABLE MUD (DIRTLAB)"],
		[260.0, "06   CREST JUMP"],
		[360.0, "360 m   /   FINISH"],
	]
	for item: Array in section_titles:
		var lbl := Label3D.new()
		lbl.text = String(item[1])
		lbl.position = Vector3(11.6 if float(item[0]) == 168.0 else 6.4, 1.65, -float(item[0]))
		lbl.font_size = 64
		lbl.outline_size = 20
		lbl.pixel_size = 0.006
		lbl.modulate = Color("fff0bb")
		add_child(lbl)


func _add_road_strip(mesh: ArrayMesh, start_m: int, end_m: int, density: int) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in (end_m - start_m) * density + 1:
		var s := start_m + float(j) / float(density)
		for i in 2:
			var x := -TRACK_WIDTH if i == 0 else TRACK_WIDTH
			st.set_uv(Vector2(x, -s) / 4.0)
			st.add_vertex(Vector3(x, _track_height(s), -s))
			if i > 0 and j > 0:
				var k := j * 2 + i
				for idx: int in [k - 3, k - 1, k - 2, k - 2, k - 1, k]:
					st.add_index(idx)
	st.generate_normals()
	st.generate_tangents()
	st.set_material(_asphalt_mat)
	st.commit(mesh)


func _build_drift_pad() -> void:
	var body_node := StaticBody3D.new()
	body_node.collision_layer = 1 | 16
	add_child(body_node)
	var center := Vector3(120.0, -0.25, -100.0)
	var size := Vector3(164.0, 0.5, 260.0)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = center
	body_node.add_child(cs)
	_add_box(center, size, _asphalt_mat, true)

	var amber := _solid_mat(Color("ff842b"))
	var white := _solid_mat(Color("eef5ed"))
	var cyan := _solid_mat(Color("38bdf8"))
	# Slalom & constant-radius corner gates (west side of apron)
	for i: int in 5:
		var x := 0.0 if i == 4 else (2.8 if i % 2 == 0 else -2.8)
		for side: float in [-1.0, 1.0]:
			_add_box(Vector3(PAD_X + x + side * 2.4, 0.52, -44.0 - i * 23.0), Vector3(0.3, 1.04, 0.3), amber)
	# Painted flat tarmac skidpad drift ring (16 m inner + 26 m outer clipping lane, centered at (120, -90))
	var ring_center := Vector3(DRIFT_X, 0.008, -90.0)
	for i: int in 48:
		var ang := TAU * float(i) / 48.0
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		# Flat painted inner & outer dashed tarmac marks (never clip car bumpers!)
		var inner_mark := ring_center + dir * 14.0
		var outer_mark := ring_center + dir * 24.5
		var m_in := _add_box_rot(inner_mark, Vector3(0.55, 0.012, 1.35), amber if i % 2 == 0 else white, -ang)
		var m_out := _add_box_rot(outer_mark, Vector3(0.45, 0.012, 1.65), cyan if i % 4 == 0 else white, -ang)
		if m_in == null or m_out == null:
			pass
	# Center donut pylon marker (well inside the 14 m inner circle)
	_add_box(Vector3(DRIFT_X, 0.45, -90.0), Vector3(1.1, 0.9, 1.1), amber)
	_add_box(Vector3(DRIFT_X, 0.95, -90.0), Vector3(1.2, 0.16, 1.2), white)
	# Painted drift S-bend centerline guide strips north of the ring (Z in [-135, -210])
	for i: int in 24:
		var u := float(i) / 23.0
		var x := DRIFT_X + 14.0 * sin(TAU * u)
		var centerline := Vector3(x, 0.008, -135.0 - 75.0 * u)
		_add_box(centerline + Vector3(-6.5, 0.0, 0.0), Vector3(0.45, 0.012, 1.8), amber if i % 3 == 0 else white)
		_add_box(centerline + Vector3(6.5, 0.0, 0.0), Vector3(0.45, 0.012, 1.8), amber if i % 3 == 0 else white)


func _build_high_speed_straight() -> void:
	var body_node := StaticBody3D.new()
	body_node.collision_layer = 1 | 16
	add_child(body_node)
	var base := Vector3(STRAIGHT_X, -0.25, -1220.0)
	var size := Vector3(24.0, 0.5, 2560.0)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = base
	body_node.add_child(cs)
	_add_box(base, size, _asphalt_mat, true)

	var frame_mat := _solid_mat(Color("162c3b"))
	var cyan_mat := _solid_mat(Color("00bdad"))
	var orange_mat := _solid_mat(Color("ff762c"))
	for s: int in [60, 500, 1000, 1500, 1850, 2050, 2400]:
		var band := orange_mat if s >= 1850 else cyan_mat
		for side: float in [-1.0, 1.0]:
			_add_box(Vector3(STRAIGHT_X + 7.55 * side, 2.8, -float(s)), Vector3(0.34, 5.6, 0.44), frame_mat)
		_add_box(Vector3(STRAIGHT_X, 5.6, -float(s)), Vector3(15.44, 1.4, 0.44), frame_mat)
		_add_box(Vector3(STRAIGHT_X, 4.91, -float(s)), Vector3(15.44, 0.12, 0.48), band)
		var board := Label3D.new()
		var title := "%d m" % s
		if s == 60:
			title = "HIGH-SPEED STRAIGHT"
		elif s == 2050:
			title = "BRAKE ZONE"
		elif s == 2400:
			title = "FINISH"
		board.text = title
		board.font_size = 80
		board.pixel_size = 0.011
		board.position = Vector3(STRAIGHT_X, 5.62, -float(s) + 0.24)
		add_child(board)


func _build_crash_yard_floor() -> void:
	var base := StaticBody3D.new()
	base.collision_layer = 1 | 16
	var box := BoxShape3D.new()
	box.size = Vector3(44.0, 0.5, 224.0)
	var cs := CollisionShape3D.new()
	cs.shape = box
	cs.position = Vector3(-210.0, -0.25, 72.0)
	base.add_child(cs)
	add_child(base)
	_add_box(cs.position, box.size, _asphalt_mat, true)


func _build_crash_yard_markers() -> void:
	for x: float in [CRASH_PARK_X, CRASH_HEADON_X]:
		for sign_x: float in [-1.0, 1.0]:
			for z: float in [130.0, 98.0, 58.0, 16.0]:
				var cone := PropCone.new()
				cone.build(PropCone.Kind.CONE, Vector3(x + 3.1 * sign_x, 0.008, z), true)
				add_child(cone)
				cones.append(cone)
		var lbl := BreakCourse.Geo.lettering(
			self,
			Vector3(x, 0.016, 138.0),
			"PARKED CAR" if x == CRASH_PARK_X else "HEAD-ON",
			0.90,
			Color("ffcf51"),
		)
		lbl.rotation.x = -PI * 0.5


func _add_box(center: Vector3, size: Vector3, mat: Material, asphalt_layer: bool = false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	node.mesh = box
	node.material_override = mat
	if asphalt_layer:
		node.layers = 2
	node.position = center
	add_child(node)
	return node


func _add_box_rot(center: Vector3, size: Vector3, mat: Material, yaw: float) -> MeshInstance3D:
	var node := _add_box(center, size, mat, false)
	node.rotation.y = yaw
	return node


func _solid_mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.65
	return m


func _exit_tree() -> void:
	dirt.close()
