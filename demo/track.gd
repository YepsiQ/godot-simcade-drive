extends StaticBody3D
## Standalone SimcadeDrive Proving Ground environment.
##
## Features five integrated zones sharing one welded ground collider:
##   0. Handling Circuit (flowing corners, S-bends, hairpin, curbs, gantries)
##   1. Multi-Surface Strip (Dry Asphalt -> Wet -> Gravel/Dirt -> Deep Mud -> Ice)
##   2. Suspension Proving Strip (left curb, speed bump, washboard, staggered bumps, 12% ramp)
##   3. Drift Arena (open asphalt pad, concentric drift rings, clipping cones, slalom)
##   4. CollisionGuard Park (15 deg, 45 deg, 90 deg barriers, movable targets, rollover ramp)

const Geometry = preload("geometry.gd")
const Target = preload("impact_target.gd")
const Surface = preload("res://addons/simcade_drive/surface/simcade_surface.gd")
const SurfaceSampler = preload("res://addons/simcade_drive/surface/simcade_surface_sampler.gd")

const ZONE_NAMES := [
	"Handling Circuit",
	"Multi-Surface Strip",
	"Suspension Course",
	"Drift Arena",
	"CollisionGuard Park",
]
const IMPACT_LANES := ["15° Scrape", "45° Oblique", "90° Frontal", "Movable Targets", "Rollover Ramp"]
const IMPACT_ANGLES := [15, 45, 90]

const SUSP_X := -140.0
const SURFACE_X := -76.0
const DRIFT_CENTER := Vector3(278.0, 0.0, -60.0)
const IMPACT_Z := -56.0
const RAMP_START := 132.0
const RAMP_LENGTH := 15.0

const STRIPE := Color("f2f4f7")
const ACCENT := Color("ff7a18")
const CURB_RED := Color("d9322c")
const GUARD_STEEL := Color("4c5661")

var surface_sampler := SurfaceSampler.new()
var targets: Array[Target] = []
var circuit_points: PackedVector3Array = PackedVector3Array()


static func zone_spawn(zone: int, ride_height: float = 0.34, impact_lane: int = 0) -> Transform3D:
	match zone:
		0:
			return Transform3D(Basis.IDENTITY, Vector3(0.0, ride_height, 8.0))
		1:
			return Transform3D(Basis.IDENTITY, Vector3(SURFACE_X, ride_height, 30.0))
		2:
			return Transform3D(Basis.IDENTITY, Vector3(SUSP_X, ride_height, 10.0))
		3:
			return Transform3D(Basis.IDENTITY, Vector3(DRIFT_CENTER.x - 32.0, ride_height, DRIFT_CENTER.z + 44.0))
		_:
			return Transform3D(Basis.IDENTITY, impact_spawn(impact_lane, ride_height))


static func impact_spawn(lane: int, ride_height: float = 0.34) -> Vector3:
	var idx := clampi(lane, 0, IMPACT_LANES.size() - 1)
	return Vector3(-210.0 - 40.0 * idx, ride_height, 64.0)


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	_build_welded_ground()
	_build_handling_circuit()
	_build_multi_surface_strip()
	_build_suspension_visuals()
	_build_drift_arena()
	_build_collision_park()
	_build_environment_landmarks()


func reset_targets() -> void:
	for target: Target in targets:
		target.reset()


func _build_welded_ground() -> void:
	# Single welded StaticBody3D trimesh guarantees zero seam spikes across
	# the entire proving ground and the raised suspension strip.
	var widths := [
		-440.0,
		SUSP_X - 4.25,
		SUSP_X - 4.0,
		SUSP_X - 0.22,
		SUSP_X + 0.22,
		SUSP_X + 4.0,
		SUSP_X + 4.25,
		400.0,
	]
	var rows: Array[Vector3] = [Vector3(-130.0, 0.0, 0.0), Vector3(-20.0, 0.0, 0.0)]
	# 6 cm single-side left curb
	_bump(rows, 22.0, 0.06, 0.0)
	# 7 cm full-width speed bump
	_bump(rows, 42.0, 0.07, 0.07)
	# 5 consecutive washboard undulations
	for k: int in 5:
		_bump(rows, 60.0 + k * 5.0, 0.052, 0.052)
	# Alternating left / right asymmetric bumps
	_bump(rows, 100.0, 0.068, 0.0)
	_bump(rows, 110.0, 0.0, 0.068)
	# 12% launch ramp (15 m -> 1.80 m crest)
	var top := RAMP_LENGTH * 0.12
	rows.append(Vector3(RAMP_START, 0.0, 0.0))
	rows.append(Vector3(RAMP_START + RAMP_LENGTH, top, top))
	rows.append(Vector3(RAMP_START + RAMP_LENGTH + 0.18, 0.0, 0.0))
	rows.append(Vector3(245.0, 0.0, 0.0))
	rows.append(Vector3(360.0, 0.0, 0.0))

	var apron_mat := Geometry.procedural_surface_material(Color("6c7379"), 0.045, 0.88, 0.07, 17, true, 0.14)
	var ground := Geometry.new()
	var strip_overlay := Geometry.new()
	for i: int in range(1, rows.size()):
		var a := rows[i - 1]
		var b := rows[i]
		for j: int in range(widths.size() - 1):
			var x0: float = widths[j]
			var x1: float = widths[j + 1]
			var p0 := _ground_point(a, x0)
			var p1 := _ground_point(a, x1)
			var p2 := _ground_point(b, x1)
			var p3 := _ground_point(b, x0)
			ground.uv_quad(p0, p1, p2, p3, 0.14)
			if j >= 2 and j <= 4 and a.x >= -18.0 and b.x <= 220.0:
				var lift := maxf(maxf(p0.y, p1.y), maxf(p2.y, p3.y))
				var col := Color("ff8218") if lift > 0.025 and lift < 0.20 else (Color("2d343b") if lift >= 0.20 else Color("343b42"))
				var up := Vector3.UP * 0.011
				strip_overlay.quad(p0 + up, p1 + up, p2 + up, p3 + up, col)
	var surface_mesh := ground.finish(self, "ProvingGroundApron", apron_mat)
	strip_overlay.finish(self, "SuspensionStripOverlay").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var collider := CollisionShape3D.new()
	collider.name = "WeldedGroundCollider"
	collider.shape = surface_mesh.mesh.create_trimesh_shape()
	add_child(collider)


func _bump(rows: Array[Vector3], start: float, left: float, right: float) -> void:
	for t: int in 9:
		var lift := 0.5 - 0.5 * cos(TAU * t / 8.0)
		rows.append(Vector3(start + t * 0.34, left * lift, right * lift))


func _ground_height(row: Vector3, x: float) -> float:
	if x < SUSP_X - 4.01 or x > SUSP_X + 4.01:
		return 0.0
	return row.y if x < SUSP_X else row.z


func _ground_point(row: Vector3, x: float) -> Vector3:
	return Vector3(x, _ground_height(row, x), -row.x)


func _build_handling_circuit() -> void:
	var ctrl := [
		Vector3(0.0, 0.0, 22.0),
		Vector3(0.0, 0.0, -35.0),
		Vector3(0.0, 0.0, -105.0),
		Vector3(0.0, 0.0, -160.0),
		Vector3(24.0, 0.0, -205.0),
		Vector3(82.0, 0.0, -212.0),
		Vector3(136.0, 0.0, -186.0),
		Vector3(164.0, 0.0, -134.0),
		Vector3(138.0, 0.0, -86.0),
		Vector3(162.0, 0.0, -32.0),
		Vector3(128.0, 0.0, 16.0),
		Vector3(64.0, 0.0, 28.0),
		Vector3(16.0, 0.0, 34.0),
	]
	circuit_points.clear()
	var n := ctrl.size()
	var samples_per_seg := 14
	for i: int in n:
		var p0: Vector3 = ctrl[(i - 1 + n) % n]
		var p1: Vector3 = ctrl[i]
		var p2: Vector3 = ctrl[(i + 1) % n]
		var p3: Vector3 = ctrl[(i + 2) % n]
		for s: int in samples_per_seg:
			var t := float(s) / float(samples_per_seg)
			circuit_points.append(_catmull_rom(p0, p1, p2, p3, t))

	var asphalt_mat := Geometry.procedural_surface_material(Color("2e3338"), 0.055, 0.78, 0.14, 31, true, 0.25)
	var road := Geometry.new()
	var paint := Geometry.new()
	var half_w := 6.8
	var total := circuit_points.size()

	for i: int in total:
		var curr := circuit_points[i]
		var next := circuit_points[(i + 1) % total]
		var prev := circuit_points[(i - 1 + total) % total]
		var fwd_a := (next - prev).normalized()
		var fwd_b := (circuit_points[(i + 2) % total] - curr).normalized()
		var right_a := Vector3(-fwd_a.z, 0.0, fwd_a.x)
		var right_b := Vector3(-fwd_b.z, 0.0, fwd_b.x)

		var a_l := curr - right_a * half_w + Vector3.UP * 0.008
		var a_r := curr + right_a * half_w + Vector3.UP * 0.008
		var b_l := next - right_b * half_w + Vector3.UP * 0.008
		var b_r := next + right_b * half_w + Vector3.UP * 0.008
		road.uv_quad(a_l, a_r, b_r, b_l, 0.25)

		# White edge lines
		for side: float in [-1.0, 1.0]:
			var inner := half_w - 0.35
			var outer := half_w - 0.12
			var p_in_a := curr + right_a * (side * inner) + Vector3.UP * 0.013
			var p_out_a := curr + right_a * (side * outer) + Vector3.UP * 0.013
			var p_in_b := next + right_b * (side * inner) + Vector3.UP * 0.013
			var p_out_b := next + right_b * (side * outer) + Vector3.UP * 0.013
			paint.quad(p_in_a, p_out_a, p_out_b, p_in_b, STRIPE, side < 0.0)

		# Center dashed line
		if i % 2 == 0:
			var c_l_a := curr - right_a * 0.09 + Vector3.UP * 0.013
			var c_r_a := curr + right_a * 0.09 + Vector3.UP * 0.013
			var c_l_b := next - right_b * 0.09 + Vector3.UP * 0.013
			var c_r_b := next + right_b * 0.09 + Vector3.UP * 0.013
			paint.quad(c_l_a, c_r_a, c_r_b, c_l_b, Color("e8edf2"))

		# Red/white apex curbs wherever the track curves sharply
		var turn := fwd_a.cross(fwd_b).y
		if absf(turn) > 0.032:
			var curb_side := -1.0 if turn > 0.0 else 1.0
			var c_col := CURB_RED if i % 2 == 0 else STRIPE
			var c0 := curr + right_a * (curb_side * (half_w - 0.05)) + Vector3.UP * 0.015
			var c1 := curr + right_a * (curb_side * (half_w + 0.85)) + Vector3.UP * 0.015
			var c2 := next + right_b * (curb_side * (half_w + 0.85)) + Vector3.UP * 0.015
			var c3 := next + right_b * (curb_side * (half_w - 0.05)) + Vector3.UP * 0.015
			paint.quad(c0, c1, c2, c3, c_col, curb_side < 0.0)

	road.finish(self, "HandlingCircuitAsphalt", asphalt_mat).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	paint.finish(self, "HandlingCircuitPaint").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Start/Finish gantry + braking distance boards for Turn 1
	_gantry(Vector3(0.0, 0.0, -14.0), 15.6, "SIMCADEDRIVE PROVING GROUND", ACCENT)
	for dist: int in [150, 100, 50]:
		var z_pos := -165.0 + float(dist) * 0.72
		_distance_board(Vector3(-8.4, 0.0, z_pos), "%d m" % dist)


func _catmull_rom(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


func _build_multi_surface_strip() -> void:
	var half_w := 11.0
	var sections := [
		{"z0": 45.0, "z1": -30.0, "surf": Surface.asphalt(), "color": Color("31373d"), "rough": 0.78, "var": 0.05, "coat": 0.0, "seed": 41, "sign": "DRY ASPHALT · 1.00x GRIP"},
		{"z0": -30.0, "z1": -95.0, "surf": Surface.wet_asphalt(), "color": Color("1d2630"), "rough": 0.14, "var": 0.04, "coat": 0.92, "seed": 42, "sign": "WET ASPHALT · 0.76x GRIP"},
		{"z0": -95.0, "z1": -165.0, "surf": Surface.gravel(), "color": Color("8e6d4a"), "rough": 0.94, "var": 0.09, "coat": 0.0, "seed": 43, "sign": "GRAVEL / DIRT · 0.72x GRIP"},
		{"z0": -165.0, "z1": -230.0, "surf": Surface.mud(), "color": Color("473120"), "rough": 0.48, "var": 0.08, "coat": 0.45, "seed": 44, "sign": "DEEP MUD · 0.54x GRIP"},
		{"z0": -230.0, "z1": -305.0, "surf": Surface.ice(), "color": Color("a7d7ec"), "rough": 0.11, "var": 0.05, "coat": 0.96, "seed": 45, "sign": "LOW-GRIP ICE · 0.36x GRIP"},
	]
	for idx: int in sections.size():
		var sec: Dictionary = sections[idx]
		var z0: float = sec.z0
		var z1: float = sec.z1
		var surf: Surface = sec.surf
		surface_sampler.add_zone(Rect2(SURFACE_X - half_w, z1, half_w * 2.0, z0 - z1), surf, 10)

		var mat := Geometry.procedural_surface_material(sec.color, sec.var, sec.rough, 0.13, sec.seed, true, 0.24, sec.coat)
		var g := Geometry.new()
		g.uv_quad(
			Vector3(SURFACE_X - half_w, 0.010, z0),
			Vector3(SURFACE_X + half_w, 0.010, z0),
			Vector3(SURFACE_X + half_w, 0.010, z1),
			Vector3(SURFACE_X - half_w, 0.010, z1),
			0.24,
		)
		g.finish(self, "SurfaceZone_%d" % idx, mat).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_gantry(Vector3(SURFACE_X, 0.0, z0 if idx > 0 else 10.0), half_w * 2.0 + 1.6, sec.sign, surf.accent_color)

	# Painted lane edges along the Multi-Surface Strip
	var paint := Geometry.new()
	for side: float in [-1.0, 1.0]:
		var x := SURFACE_X + side * (half_w - 0.2)
		paint.quad(
			Vector3(x - 0.12, 0.014, 45.0),
			Vector3(x + 0.12, 0.014, 45.0),
			Vector3(x + 0.12, 0.014, -305.0),
			Vector3(x - 0.12, 0.014, -305.0),
			STRIPE,
		)
	paint.finish(self, "MultiSurfaceLines").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _build_suspension_visuals() -> void:
	_gantry(Vector3(SUSP_X, 0.0, -4.0), 10.2, "SUSPENSION PROVING STRIP", ACCENT)
	var paint := Geometry.new()
	# Highlighted dark runway edges and bright orange markers over every bump/ramp zone
	for i: int in range(-10, 215, 5):
		var z := -float(i)
		var raised := (i >= 20 and i <= 26) or (i >= 40 and i <= 46) or (i >= 58 and i <= 88) or (i >= 98 and i <= 116) or (i >= 130 and i <= 150)
		var col := ACCENT if raised else STRIPE
		for side: float in [-1.0, 1.0]:
			var x := SUSP_X + side * 4.35
			paint.quad(
				Vector3(x - 0.22, 0.014, z),
				Vector3(x + 0.22, 0.014, z),
				Vector3(x + 0.22, 0.014, z - 3.6),
				Vector3(x - 0.22, 0.014, z - 3.6),
				col,
			)
	# Approach chevrons before the 12% ramp
	for dist: float in [124.0, 127.5]:
		for side: float in [-1.0, 1.0]:
			var a := Vector3(SUSP_X, 0.015, -dist)
			var b := a + Vector3(1.8 * side, 0.0, 1.1)
			var c := Vector3.FORWARD * 0.35
			paint.quad(a, b, b + c, a + c, ACCENT, side < 0.0)
	paint.finish(self, "SuspensionMarkers").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Side distance signs along the suspension strip
	_distance_board(Vector3(SUSP_X - 5.4, 0.0, -22.0), "CURB 6cm")
	_distance_board(Vector3(SUSP_X - 5.4, 0.0, -42.0), "BUMP 7cm")
	_distance_board(Vector3(SUSP_X - 5.4, 0.0, -64.0), "WASHBOARD")
	_distance_board(Vector3(SUSP_X - 5.4, 0.0, -104.0), "STAGGERED")
	_distance_board(Vector3(SUSP_X - 5.4, 0.0, -132.0), "12% RAMP")


func _build_drift_arena() -> void:
	var pad_mat := Geometry.procedural_surface_material(Color("2c3238"), 0.05, 0.76, 0.14, 71, true, 0.22)
	var pad := Geometry.new()
	var half := 62.0
	pad.uv_quad(
		Vector3(DRIFT_CENTER.x - half, 0.009, DRIFT_CENTER.z + half),
		Vector3(DRIFT_CENTER.x + half, 0.009, DRIFT_CENTER.z + half),
		Vector3(DRIFT_CENTER.x + half, 0.009, DRIFT_CENTER.z - half),
		Vector3(DRIFT_CENTER.x - half, 0.009, DRIFT_CENTER.z - half),
		0.22,
	)
	pad.finish(self, "DriftArenaPad", pad_mat).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var paint := Geometry.new()
	for i: int in 96:
		var a := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 96.0)
		var b := Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / 96.0)
		for radius: float in [18.0, 26.0, 34.0]:
			if radius == 26.0 and i % 2 == 0:
				continue
			var col := ACCENT if radius == 26.0 else STRIPE
			paint.quad(
				DRIFT_CENTER + Vector3.UP * 0.015 + a * radius,
				DRIFT_CENTER + Vector3.UP * 0.015 + a * (radius + 0.32),
				DRIFT_CENTER + Vector3.UP * 0.015 + b * (radius + 0.32),
				DRIFT_CENTER + Vector3.UP * 0.015 + b * radius,
				col,
			)
	paint.finish(self, "DriftArenaRings").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Decorative non-colliding drift apex cones around inner ring
	var cone_orange := Geometry.material(ACCENT, 0.42)
	var cone_white := Geometry.material(STRIPE, 0.42)
	for i: int in 12:
		var ang := i * TAU / 12.0
		var pos := DRIFT_CENTER + Vector3(cos(ang) * 16.5, 0.0, sin(ang) * 16.5)
		_drift_cone(pos, cone_orange, cone_white)

	_gantry(Vector3(DRIFT_CENTER.x - 32.0, 0.0, DRIFT_CENTER.z + 28.0), 14.0, "DRIFT ARENA · 18m / 26m / 34m", ACCENT)


func _drift_cone(at: Vector3, orange: Material, white: Material) -> void:
	Geometry.box(self, at + Vector3(0.0, 0.03, 0.0), Vector3(0.38, 0.06, 0.38), orange)
	var cone := CylinderMesh.new()
	cone.top_radius = 0.045
	cone.bottom_radius = 0.16
	cone.height = 0.56
	cone.radial_segments = 14
	Geometry.part(self, cone, at + Vector3(0.0, 0.31, 0.0), orange)
	var band := CylinderMesh.new()
	band.top_radius = 0.088
	band.bottom_radius = 0.118
	band.height = 0.14
	band.radial_segments = 14
	Geometry.part(self, band, at + Vector3(0.0, 0.36, 0.0), white)


func _build_collision_park() -> void:
	var paint := Geometry.new()
	for lane: int in IMPACT_LANES.size():
		var start := impact_spawn(lane)
		var center := Vector3(start.x, 0.60, IMPACT_Z)
		if lane < IMPACT_ANGLES.size():
			_wall(center, [64.0, 32.0, 18.0][lane], deg_to_rad(IMPACT_ANGLES[lane]))
		elif lane == 3:
			for i: int in 3:
				var at := Vector3(start.x + 3.6 * (i - 1), 0.55, IMPACT_Z - 4.0 * absi(i - 1))
				var target := Target.new(at, 1200.0 + 150.0 * i)
				targets.append(target)
				add_child(target)
		else:
			_trip_ramp(start.x + 0.87)

		var label := Label3D.new()
		label.text = IMPACT_LANES[lane]
		label.position = center + Vector3.UP * 2.15
		label.font_size = 112
		label.pixel_size = 0.012
		label.outline_size = 18
		label.modulate = STRIPE
		label.outline_modulate = Color("18222c")
		add_child(label)

		for side: float in [-1.0, 1.0]:
			var a := Vector3(start.x + side * 2.7, 0.012, start.z + 5.0)
			var b := a + Vector3.RIGHT * 0.14
			var line := Vector3.FORWARD * (a.z - IMPACT_Z - 10.0)
			paint.quad(a, b, b + line, a + line, STRIPE)
			for z: int in range(60, -47, -10):
				var tip := Vector3(start.x, 0.013, float(z))
				var end := tip + Vector3(side * 1.25, 0.0, 0.72)
				var stripe := Vector3.FORWARD * 0.28
				paint.quad(tip, end, end + stripe, tip + stripe, ACCENT if z < 0 else STRIPE, side < 0.0)
	paint.finish(self, "CollisionParkApproaches").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _wall(at: Vector3, length: float, yaw: float) -> void:
	var barrier := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.65, 1.20, length)
	barrier.shape = box
	barrier.position = at
	barrier.rotation.y = yaw
	add_child(barrier)
	Geometry.box(barrier, Vector3.ZERO, box.size, Geometry.material(GUARD_STEEL, 0.55, 0.15))
	Geometry.box(barrier, Vector3(0.0, 0.35, 0.0), Vector3(0.67, 0.12, length + 0.01), Geometry.material(STRIPE, 0.45))
	for side: float in [-1.0, 1.0]:
		Geometry.box(
			barrier,
			Vector3(0.0, 0.0, side * (length * 0.5 - 0.20)),
			Vector3(0.68, 1.22, 0.40),
			Geometry.material(ACCENT, 0.40),
		)


func _trip_ramp(x: float) -> void:
	var run := 1.80
	var rise := 0.76
	var plate := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.96, 0.20, Vector2(run, rise).length())
	plate.shape = shape
	plate.rotation.x = atan2(rise, run)
	plate.position = Vector3(x, rise * 0.5, IMPACT_Z) - plate.basis.y * 0.10
	add_child(plate)
	Geometry.box(plate, Vector3.ZERO, shape.size, Geometry.material(ACCENT, 0.45))
	var dark := Geometry.material(Color("222b35"), 0.55)
	for i: int in 4:
		Geometry.box(plate, Vector3(0.0, 0.102, -0.75 + i * 0.5), Vector3(0.97, 0.008, 0.17), dark)


func _gantry(at: Vector3, span: float, title: String, accent: Color) -> void:
	var steel := Geometry.material(Color("27303a"), 0.45, 0.40)
	var board := Geometry.material(Color("171f27"), 0.50)
	var strip := Geometry.material(accent, 0.35)
	var h := 5.6
	for side: float in [-1.0, 1.0]:
		Geometry.box(self, at + Vector3(side * span * 0.5, h * 0.5, 0.0), Vector3(0.42, h, 0.42), steel)
	Geometry.box(self, at + Vector3(0.0, h, 0.0), Vector3(span + 0.6, 1.15, 0.36), board)
	Geometry.box(self, at + Vector3(0.0, h - 0.62, 0.0), Vector3(span + 0.62, 0.14, 0.38), strip)
	for face_z: float in [0.20, -0.20]:
		var lbl := Label3D.new()
		lbl.text = title
		lbl.position = at + Vector3(0.0, h + 0.02, face_z)
		if face_z < 0.0:
			lbl.rotation.y = PI
		lbl.font_size = 76
		lbl.pixel_size = 0.0088
		lbl.outline_size = 14
		lbl.modulate = STRIPE
		lbl.outline_modulate = Color("0e141a")
		add_child(lbl)


func _distance_board(at: Vector3, text: String) -> void:
	var post := Geometry.material(Color("323c47"), 0.5, 0.3)
	var face := Geometry.material(Color("f5f7fa"), 0.45)
	Geometry.box(self, at + Vector3(0.0, 0.85, -0.07), Vector3(0.10, 1.70, 0.10), post)
	Geometry.box(self, at + Vector3(0.0, 1.45, 0.0), Vector3(1.56, 0.72, 0.08), face)
	var lbl := Label3D.new()
	lbl.text = text
	lbl.position = at + Vector3(0.0, 1.45, 0.055)
	lbl.font_size = 72
	lbl.pixel_size = 0.0055
	lbl.modulate = Color("161d24")
	add_child(lbl)


func _build_environment_landmarks() -> void:
	# Clean architectural proving-ground buildings, light towers, and stylized pines
	# outside driving zones to provide crisp depth and high-speed parallax.
	var concrete := Geometry.material(Color("d6dce2"), 0.78)
	var glass := Geometry.material(Color("314b63"), 0.16, 0.25)
	var roof := Geometry.material(Color("242d37"), 0.55, 0.2)
	var accent := Geometry.material(ACCENT, 0.42)
	var trunk := Geometry.material(Color("5d432c"), 0.90)
	var foliage := Geometry.material(Color("3a6b48"), 0.86)
	var foliage_alt := Geometry.material(Color("2e5a3d"), 0.86)

	# Control tower & paddock hangar near Handling Circuit start straight
	var paddock := Vector3(-26.0, 0.0, -34.0)
	Geometry.box(self, paddock + Vector3(0.0, 4.5, 0.0), Vector3(14.0, 9.0, 32.0), concrete)
	Geometry.box(self, paddock + Vector3(7.05, 6.2, 0.0), Vector3(0.20, 2.4, 28.0), glass)
	Geometry.box(self, paddock + Vector3(0.0, 9.25, 0.0), Vector3(15.2, 0.5, 33.4), roof)
	Geometry.box(self, paddock + Vector3(7.1, 8.7, 0.0), Vector3(0.25, 0.35, 32.2), accent)
	# Timing tower
	Geometry.box(self, paddock + Vector3(2.0, 11.0, -22.0), Vector3(6.8, 22.0, 6.8), concrete)
	Geometry.box(self, paddock + Vector3(2.0, 18.6, -22.0), Vector3(7.2, 3.6, 7.2), glass)
	Geometry.box(self, paddock + Vector3(2.0, 22.3, -22.0), Vector3(7.6, 0.6, 7.6), roof)

	# Stylized trackside light poles along Handling Circuit main straight & drift arena
	var pole_mat := Geometry.material(Color("3f4a56"), 0.40, 0.55)
	var lamp_mat := Geometry.material(Color("fff6e0"), 0.20)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color("fff0cc")
	lamp_mat.emission_energy_multiplier = 1.4
	for z_pole: float in [-32.0, -76.0, -120.0, -162.0]:
		Geometry.cylinder(self, Vector3(11.5, 5.5, z_pole), 0.14, 11.0, pole_mat, 10)
		Geometry.box(self, Vector3(10.6, 10.9, z_pole), Vector3(2.0, 0.18, 0.45), lamp_mat)

	# Perimeter stylized trees along northern & eastern skyline
	var tree_coords := [
		Vector3(38.0, 0.0, -238.0), Vector3(68.0, 0.0, -242.0), Vector3(112.0, 0.0, -232.0),
		Vector3(168.0, 0.0, -210.0), Vector3(192.0, 0.0, -155.0), Vector3(195.0, 0.0, -85.0),
		Vector3(190.0, 0.0, -12.0), Vector3(158.0, 0.0, 44.0), Vector3(95.0, 0.0, 52.0),
		Vector3(36.0, 0.0, 54.0), Vector3(-38.0, 0.0, -110.0), Vector3(-42.0, 0.0, -195.0),
		Vector3(-110.0, 0.0, -90.0), Vector3(-110.0, 0.0, -180.0), Vector3(346.0, 0.0, -95.0),
		Vector3(346.0, 0.0, -25.0), Vector3(278.0, 0.0, -134.0),
	]
	for i: int in tree_coords.size():
		var pos: Vector3 = tree_coords[i]
		var h_scale := 0.85 + fmod(float(i) * 0.37, 0.55)
		Geometry.cylinder(self, pos + Vector3(0.0, 1.6 * h_scale, 0.0), 0.32, 3.2 * h_scale, trunk, 8)
		var crown := CylinderMesh.new()
		crown.top_radius = 0.12
		crown.bottom_radius = 2.6 * h_scale
		crown.height = 6.2 * h_scale
		crown.radial_segments = 10
		Geometry.part(self, crown, pos + Vector3(0.0, 5.4 * h_scale, 0.0), foliage if i % 2 == 0 else foliage_alt)
