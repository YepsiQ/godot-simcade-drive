extends Node3D

const Body = preload("res://addons/simcade_drive/simcade_body.gd")
const Data = preload("res://addons/simcade_drive/vehicle_telemetry.gd")
const LAUNCH = preload("res://addons/simcade_dirt/fx/launch.gdshader")
const PLUME = preload("res://addons/simcade_dirt/fx/plume.gdshader")
const FRAGMENTS = preload("res://addons/simcade_dirt/fx/fragments.gdshader")
const DROPS = preload("res://addons/simcade_dirt/fx/water_drop.gdshader")

# Fixed per-wheel pools. Changes in output never resize these buffers.
const POOL := [112, 192, 896, 88]
const LIFE := [2.85, 1.65, 1.24, 0.42]
const LAYERS := ["Dust", "Clods", "GritDrops", "Splash"]
const MIX := [
	Vector4(1.00, 0.48, 0.31, 0.00),
	Vector4(0.19, 1.04, 0.67, 0.44),
	Vector4(0.00, 1.14, 1.12, 0.96),
	# Clean water, muddy water and fine road mist use the same fixed pools.
	Vector4(0.18, 0.00, 0.94, 0.43),
	Vector4(0.16, 0.00, 1.00, 0.62),
	Vector4(0.45, 0.00, 0.61, 0.085),
]

var intensity := 100
var spray_gain := 1.0
var _dynamic_dust := false
var _extended := false
var _drop_material: ShaderMaterial
# Per-wheel source data before the display-only particle budget is applied.
# X: flux, Y: signed throw, Z: lateral throw, W: powered slip.
var jets := PackedVector4Array([Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO])
var wheel_angles := Vector4.ZERO
var _sources: Array[GPUParticles3D] = []
var _materials: Array[ShaderMaterial] = []
var _last := PackedVector3Array([Vector3.INF, Vector3.INF, Vector3.INF, Vector3.INF])
var kind := PackedInt32Array([-1,-1,-1,-1])
var gain := Vector4.ONE
var moisture := Vector4.ZERO
var previous_kind := PackedInt32Array([-2,-2,-2,-2])

func setup(soil: int, dynamic_dust: bool = false, atlas: Texture2D = null) -> void:
	_dynamic_dust = dynamic_dust
	_extended = atlas != null and atlas.get_height() > 512
	if _extended:
		_drop_material = ShaderMaterial.new()
		_drop_material.shader = DROPS
	if _dynamic_dust:
		intensity = 150
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var noise := FastNoiseLite.new()
	noise.seed = 3781
	noise.frequency = 0.021
	noise.fractal_octaves = 5
	var grain := NoiseTexture2D.new()
	grain.width = 256
	grain.height = 256
	grain.seamless = true
	grain.noise = noise
	var material := ShaderMaterial.new()
	material.shader = FRAGMENTS
	var shapes: Array[Mesh] = [null, _piece(material, false),
			_piece(material, true), _quad(grain, true, atlas)]
	for i in 4:
		# No layer 0 allocation: airborne dust belongs exclusively to cloud.gd.
		for layer in range(1,4):
			var kernel := ShaderMaterial.new()
			kernel.shader = LAUNCH
			kernel.set_shader_parameter(&"layer", layer)
			kernel.set_shader_parameter(&"organic", atlas != null)
			kernel.set_shader_parameter(&"drive", Vector4.ZERO)
			var source := GPUParticles3D.new()
			source.name = "%s%d" % [LAYERS[layer], i]
			source.emitting = false
			source.amount = POOL[layer]
			source.lifetime = LIFE[layer]
			source.local_coords = false
			source.fixed_fps = 0
			source.fract_delta = true
			source.visibility_aabb = AABB(Vector3(-52, -4, -52), Vector3(104, 19, 104))
			source.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if layer == 1 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if layer == 3:
				source.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
			source.draw_pass_1 = shapes[layer]
			source.process_material = kernel
			add_child(source)
			_sources.append(source)
			_materials.append(kernel)
			source.emitting = true

func _quad(grain: Texture2D, sheet: bool, atlas: Texture2D = null) -> QuadMesh:
	var mat := ShaderMaterial.new()
	mat.shader = PLUME
	mat.set_shader_parameter(&"grain", grain)
	mat.set_shader_parameter(&"sheet", sheet)
	if atlas:
		mat.set_shader_parameter(&"splash_atlas", atlas)
		mat.set_shader_parameter(&"organic", true)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = mat
	return quad

# An asymmetric fractured lump and a lighter, tapered grain. The GPU varies
# their proportions, spin and orientation along each ballistic trajectory.
func _piece(mat: Material, drop: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	var count := 5 if drop else 8
	var lower := PackedVector3Array()
	var upper := PackedVector3Array()
	for j in count:
		var theta := TAU * float(j) / count
		var width := 0.40 + 0.086 * sin(3.0 * theta + 0.9)
		var rise := 0.078 * sin(theta * 2.0 + 0.43)
		var bottom := 0.19 if drop else width
		lower.append(Vector3(cos(theta) * bottom, -0.22 + rise, sin(theta) * bottom))
		upper.append(Vector3(cos(theta + 0.32) * width, 0.15 - rise, sin(theta + 0.32) * width))
	for j in count:
		var k := (j + 1) % count
		_face(st, Vector3(-0.08, -0.52, 0.04), lower[j], lower[k], drop)
		_face(st, lower[j], upper[j], lower[k], drop)
		_face(st, lower[k], upper[j], upper[k], drop)
		_face(st, Vector3(0.11, 0.47, -0.05), upper[k], upper[j], drop)
	return st.commit()

func _face(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, drop: bool) -> void:
	var normal := (c - a).cross(b - a).normalized()
	if normal.dot(a + b + c) < 0.0:
		normal = -normal
		var swap := b
		b = c
		c = swap
	for v: Vector3 in [a, b, c]:
		st.set_normal(normal.lerp(v.normalized(), 0.86 if drop else 0.25).normalized())
		st.add_vertex(v)

func adjust(step: int) -> void:
	intensity = clampi(intensity + step, 0, 150)
	if intensity == 0:
		clear_cloud()

func clear_cloud() -> void:
	_last.fill(Vector3.INF)
	jets.fill(Vector4.ZERO)
	for i in _sources.size():
		_materials[i].set_shader_parameter(&"drive", Vector4.ZERO)
		_sources[i].restart()

func _pause(i: int) -> void:
	jets[i] = Vector4.ZERO
	if _last[i] != Vector3.INF:
		for layer in 3:
			_materials[i * 3 + layer].set_shader_parameter(&"drive", Vector4.ZERO)
		_last[i] = Vector3.INF

func emit_frame(body: Body, data: Data, offsets: Vector4) -> void:
	emit_motion(body.global_transform, body.linear_velocity, body.angular_velocity, data, offsets,
			Vector4.ONE * Body.Suspension.RADIUS)

func emit_motion(xf: Transform3D, linear: Vector3, angular: Vector3, data: Data,
		offsets: Vector4, radii: Vector4) -> void:
	if intensity == 0 and not _dynamic_dust:
		return
	for i in 4:
		var soil := kind[i]
		if soil < 0:
			_pause(i)
			continue
		if previous_kind[i] != soil:
			_sources[i*3+1].material_override = _drop_material if soil >= 3 else null
			for layer in range(1,4):
				_materials[i*3+layer-1].set_shader_parameter(&"soil",soil)
			previous_kind[i] = soil
		var mix_rates: Vector4 = MIX[soil]
		var w := data.wheels[i]
		if not w.grounded or w.load_n < 40.0:
			_pause(i)
			continue
		var fwd := (-xf.basis.z).rotated(xf.basis.y, w.steer_rad).slide(w.normal).normalized()
		var right := fwd.cross(w.normal).normalized()
		var velocity := linear + angular.cross(w.point - xf.origin)
		var along := velocity.dot(fwd)
		var across := velocity.dot(right)
		var tread := -w.spin_rate * radii[i]
		var motion := maxf(absf(tread), velocity.slide(w.normal).length())
		if motion < 0.32:
			_pause(i)
			continue
		var direction := signf(tread) if absf(tread) > 0.24 else signf(along)
		if direction == 0.0:
			direction = 1.0
		var pace := 1.0 - exp(-motion / 10.8)
		var skid := smoothstep(0.8, 6.2, absf(tread - along))
		var ratio := smoothstep(0.035, 0.112, absf(w.slip_ratio))
		var bite := maxf(skid, ratio) * (1.0 if w.drive_n * w.slip_ratio > 0.0 else 0.52)
		var drift := maxf(smoothstep(0.65, 6.0, absf(across)), smoothstep(0.065, 0.46, absf(w.slip_angle)))
		var lateral := drift * (signf(across) if absf(across) > 0.2 else -signf(w.slip_angle))
		var load_scale := clampf(sqrt(w.load_n / 2670.0), 0.16, 1.24)
		var pulse := 0.97 + 0.14 * sin(w.spin_rad * 5.0 + i * 2.3) + 0.085 * sin(w.point.x * 8.0 + w.point.z * 3.1)
		var energy := clampf(0.09 + 0.77 * pace + 0.28 * bite + 0.23 * drift, 0.0, 1.18)
		var activity := smoothstep(0.32, 1.85, motion) * energy * load_scale * pulse
		var dust_gain := 1.0
		if _dynamic_dust:
			var powered := bite if w.drive_n * w.slip_ratio > 0.0 else 0.0
			if soil == 0:
				# Road speed controls suspended dust only. A spinning tyre can
				# still make a full plume even when the chassis isn't moving.
				var cruising := smoothstep(0.6, 8.33, absf(data.speed_kmh) / 3.6)
				dust_gain = lerpf(0.10, 1.0, maxf(cruising, maxf(powered, drift)))
			var sideways := lateral + direction * sin(w.steer_rad) * 0.75
			var throw_speed := direction * energy
			if _extended:
				# Signed tyre surface speed in m/s, including a sliding locked wheel.
				throw_speed = direction * maxf(absf(tread), 0.60 * absf(along))
			jets[i] = Vector4(activity * dust_gain, throw_speed, clampf(sideways, -1.0, 1.0), powered)
			wheel_angles[i] = w.spin_rad
		activity *= (0.76 if i < 2 else 1.09) * intensity * 0.01 * spray_gain * gain[i]
		var point := w.point + w.normal * (maxf(-0.052, offsets[i]) + 0.017)
		var span := Vector3.ZERO if _last[i] == Vector3.INF else (point - _last[i]).limit_length(1.6)
		_last[i] = point
		var launch := Transform3D(Basis(right, w.normal, -fwd), point)
		var wheel := Vector4(direction, -1.0 if i % 2 == 0 else 1.0, pulse, pace)
		for layer in range(1,4):
			var index := i * 3 + layer - 1
			var rate := minf(1.0, activity * mix_rates[layer])
			_sources[index].global_transform = launch
			var mat := _materials[index]
			mat.set_shader_parameter(&"drive", Vector4(rate, energy, lateral, bite))
			mat.set_shader_parameter(&"wheel", wheel)
			mat.set_shader_parameter(&"sweep", span)
