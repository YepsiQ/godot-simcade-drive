extends StaticBody3D

const Geometry = preload("geometry.gd")
const Target = preload("impact_target.gd")
const PAD := Color("72777b")
const LANE := Color("484f56")
const STRIPE := Color("f1f3ef")
const ACCENT := Color("ff8210")
const RAMP_START := 72.0
const RAMP_LENGTH := 15.0
const DRIFT_SPAWN := Vector3(122, 0.34, 65)
const LANES := ["15°", "45°", "90°", "Hedef", "Takla"]
const ANGLES := [15, 45, 90]
var targets: Array[Target] = []
const IMPACT_Z := -56.0
const WIDTHS := [-350.0, -3.85, -3.62, -3.50, -0.23, 0.23, 3.50, 3.62, 3.85, 350.0]

static func barrier_spawn(lane: int) -> Vector3:
	var x := -180.0 + 60.0 * lane if lane < 3 else -240.0 - 60.0 * (lane - 3)
	return Vector3(x, 0.34, 64.0)

func _ready() -> void:
	# Her kesit (mesafe, sol yükseklik, sağ yükseklik). Aynı köşeleri
	# paylaşan şeritlerde görsel zemin ve çarpışma yüzeyi bire bir aynı.
	var rows: Array[Vector3] = [Vector3(-350, 0, 0), Vector3(-25, 0, 0)]
	_bump(rows, 24.0, 0.055, 0.055)
	_bump(rows, 39.0, 0.07, 0.0)
	_bump(rows, 49.0, 0.0, 0.06)
	var top := RAMP_LENGTH * 0.12
	rows.append(Vector3(RAMP_START, 0, 0))
	rows.append(Vector3(RAMP_START + RAMP_LENGTH, top, top))
	rows.append(Vector3(RAMP_START + RAMP_LENGTH + 0.12, 0, 0))
	rows.append(Vector3(205, 0, 0))
	rows.append(Vector3(350, 0, 0))
	var road := Geometry.new()
	for i: int in range(1, rows.size()):
		var a := rows[i - 1]
		var b := rows[i]
		var raised := maxf(a.y + a.z, b.y + b.z) > 0.0
		for j: int in range(WIDTHS.size() - 1):
			var x: float = WIDTHS[j]
			var end: float = WIDTHS[j + 1]
			var color := PAD
			if a.x >= -25.0 and a.x < 205.0:
				if j in [3, 4, 5]:
					var lift := maxf(_height(a, x), _height(b, x))
					color = Color("30373e") if lift > 0.0 else LANE
				elif j in [2, 6]:
					color = ACCENT if raised else STRIPE
			road.quad(_point(a, x), _point(a, end), _point(b, end), _point(b, x), color)
	var surface := road.finish(self, "Surface")
	var collision := CollisionShape3D.new()
	collision.shape = surface.mesh.create_trimesh_shape()
	add_child(collision)
	_markings()
	_wall(Vector3(-7, 0.60, -17), 12.0, 0.0)
	_wall(Vector3(8, 0.60, -44), 12.0, -0.24)
	_wall(Vector3(0, 0.60, -182), 13.0, PI * 0.5)
	_impact_lanes()

func _impact_lanes() -> void:
	var paint := Geometry.new()
	for lane: int in LANES.size():
		var start := barrier_spawn(lane)
		var center := Vector3(start.x, 0.60, IMPACT_Z)
		if lane < ANGLES.size():
			_wall(center, [68.0, 34.0, 18.0][lane], deg_to_rad(ANGLES[lane]))
		elif lane == 3:
			for i: int in 3:
				var at := Vector3(start.x + 3.6 * (i - 1), 0.55, IMPACT_Z - 4 * absi(i - 1))
				var target := Target.new(at, 1200.0 + 150.0 * i)
				targets.append(target)
				add_child(target)
		else:
			_trip_ramp(start.x + 0.87)
		var label := Label3D.new()
		label.text = LANES[lane]
		label.position = center + Vector3.UP * 1.85
		label.font_size = 128
		label.pixel_size = 0.013
		label.outline_size = 20
		label.modulate = STRIPE
		label.outline_modulate = Color("212d38")
		add_child(label)
		for side: float in [-1.0, 1.0]:
			var a := Vector3(start.x + side * 2.6, 0.008, start.z + 5.0)
			var b := a + Vector3.RIGHT * 0.12
			var line := Vector3.FORWARD * (a.z - IMPACT_Z - 12.0)
			paint.quad(a, b, b + line, a + line, STRIPE)
			for z: int in range(60, -47, -10):
				var tip := Vector3(start.x, 0.009, z)
				var end := tip + Vector3(side * 1.25, 0.0, 0.72)
				var stripe := Vector3.FORWARD * 0.28
				paint.quad(tip, end, end + stripe, tip + stripe, ACCENT if z < 0 else STRIPE, side < 0)
	paint.finish(self, "Approaches").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func reset_targets() -> void:
	for target: Target in targets:
		target.reset()

func _trip_ramp(x: float) -> void:
	# Yalnızca sağ tekerlerin izine giren, üst yüzeyi zeminden başlayan eğik plaka.
	var run := 1.80
	var rise := 0.76
	var plate := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.96, 0.20, Vector2(run, rise).length())
	plate.shape = shape
	plate.rotation.x = atan2(rise, run)
	plate.position = Vector3(x, rise * 0.5, IMPACT_Z) - plate.basis.y * 0.10
	add_child(plate)
	Geometry.box(plate, Vector3.ZERO, shape.size, Geometry.material(ACCENT))
	var dark := Geometry.material(Color("262f39"))
	for i: int in 4:
		Geometry.box(plate, Vector3(0, 0.102, -0.75 + i * 0.5), Vector3(0.97, 0.007, 0.17), dark)

func _bump(rows: Array[Vector3], start: float, left: float, right: float) -> void:
	for t: int in 9:
		var lift := 0.5 - 0.5 * cos(TAU * t / 8.0)
		rows.append(Vector3(start + t * 0.27, left * lift, right * lift))

func _height(row: Vector3, x: float) -> float:
	if absf(x) >= 3.85:
		return 0.0
	return row.y if x < 0.0 else row.z

func _point(row: Vector3, x: float) -> Vector3:
	return Vector3(x, _height(row, x), -row.x)

func _markings() -> void:
	var paint := Geometry.new()
	for i: int in range(-20, 181, 5):
		if i in [25, 40, 50, 75, 80, 85]:
			continue
		for side: float in [-1.0, 1.0]:
			var a := Vector3(3.48 * side, 0.006, -i)
			var b := a - Vector3.RIGHT * side * (0.60 if i % 10 == 0 else 0.28)
			var offset := Vector3.FORWARD * 0.10
			paint.quad(a, b, b + offset, a + offset, STRIPE, side > 0.0)
	for distance: float in [67.0, 69.0]:
		for side: float in [-1.0, 1.0]:
			var a := Vector3(0, 0.006, -distance)
			var b := a + Vector3(1.45 * side, 0, 0.78)
			var c := Vector3.FORWARD * 0.25
			paint.quad(a, b, b + c, a + c, ACCENT, side < 0.0)
	# Boş alanda yalnızca boyalı referans çizgileri. Fizik yüzeyi değişmez.
	var center := Vector3(DRIFT_SPAWN.x + 34.0, 0.007, 8.0)
	for i: int in 120:
		var a := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 120.0)
		var b := Vector3.RIGHT.rotated(Vector3.UP, (i + 1) * TAU / 120.0)
		for radius: float in [30.0, 34.0, 38.0]:
			if radius == 34.0 and i % 2 == 0:
				continue
			paint.quad(center + a * radius, center + a * (radius + 0.27),
				center + b * (radius + 0.27), center + b * radius, ACCENT if radius == 34.0 else STRIPE)
	for i: int in range(-280, 155, 10):
		var tick := Vector3(DRIFT_SPAWN.x - 5.0, 0.006, i)
		paint.quad(tick, tick + Vector3.RIGHT, tick + Vector3(1, 0, -0.15), tick + Vector3(0, 0, -0.15), STRIPE)
		if i >= 20 and i <= 70:
			tick.x += 9.0
			paint.quad(tick, tick + Vector3.RIGHT, tick + Vector3(1, 0, -0.15), tick + Vector3(0, 0, -0.15), STRIPE)
	paint.finish(self, "Markings").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _wall(at: Vector3, length: float, yaw: float) -> void:
	var barrier := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.60, 1.20, length)
	barrier.shape = box
	barrier.position = at
	barrier.rotation.y = yaw
	add_child(barrier)
	Geometry.box(barrier, Vector3.ZERO, box.size, Geometry.material(Color("535c65")))
	Geometry.box(barrier, Vector3(0, 0.35, 0), Vector3(0.61, 0.11, length + 0.01), Geometry.material(STRIPE))
	for side: float in [-1.0, 1.0]:
		Geometry.box(barrier, Vector3(0, 0, side * (length * 0.5 - 0.18)),
			Vector3(0.62, 1.21, 0.38), Geometry.material(ACCENT))
