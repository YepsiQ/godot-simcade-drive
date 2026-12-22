extends RefCounted
## Procedural mesh and PBR-like material helpers for the standalone SimcadeDrive demo.
## 100% self-contained MIT code; requires no external textures or models.

var _surface := SurfaceTool.new()


func _init() -> void:
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)


func quad(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	color: Color,
	flip: bool = false,
	shade: float = 0.0,
) -> void:
	_surface.set_normal((b - a).cross(c - a).normalized() * (-1.0 if flip else 1.0))
	var corners: Array = [a, b, c, a, c, d] if flip else [a, c, b, a, d, c]
	for point: Vector3 in corners:
		_surface.set_color(color.darkened(shade) if point == a or point == d else color)
		_surface.add_vertex(point)


func uv_quad(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	uv_scale: float = 0.25,
	color: Color = Color.WHITE,
	flip: bool = false,
) -> void:
	_surface.set_normal((b - a).cross(c - a).normalized() * (-1.0 if flip else 1.0))
	var corners: Array = [a, b, c, a, c, d] if flip else [a, c, b, a, d, c]
	for point: Vector3 in corners:
		_surface.set_color(color)
		_surface.set_uv(Vector2(point.x, point.z) * uv_scale)
		_surface.add_vertex(point)


func finish(parent: Node3D, label: String, custom_material: Material = null) -> MeshInstance3D:
	_surface.index()
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = _surface.commit()
	if custom_material != null:
		instance.material_override = custom_material
	else:
		var paint := material(Color.WHITE)
		paint.vertex_color_use_as_albedo = true
		paint.vertex_color_is_srgb = true
		instance.material_override = paint
	parent.add_child(instance)
	return instance


static func material(color: Color, roughness: float = 0.55, metallic: float = 0.0) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = roughness
	paint.metallic = metallic
	return paint


static func car_paint(color: Color) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.metallic = 0.32
	paint.roughness = 0.24
	paint.clearcoat_enabled = true
	paint.clearcoat = 0.85
	paint.clearcoat_roughness = 0.12
	return paint


static func glass_material() -> StandardMaterial3D:
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color("1f2c38")
	glass.metallic = 0.15
	glass.roughness = 0.08
	glass.clearcoat_enabled = true
	glass.clearcoat = 1.0
	glass.clearcoat_roughness = 0.05
	return glass


static func procedural_surface_material(
	base_color: Color,
	variation: float,
	roughness: float,
	noise_freq: float = 0.09,
	seed_val: int = 11,
	uv_triplanar: bool = true,
	uv_scale: float = 0.22,
	clearcoat: float = 0.0,
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.roughness = roughness
	mat.uv1_triplanar = uv_triplanar
	mat.uv1_world_triplanar = uv_triplanar
	mat.uv1_scale = Vector3.ONE * uv_scale
	if clearcoat > 0.0:
		mat.clearcoat_enabled = true
		mat.clearcoat = clearcoat
		mat.clearcoat_roughness = 0.08

	if DisplayServer.get_name() == "headless":
		mat.albedo_color = base_color
		return mat

	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = noise_freq
	noise.fractal_octaves = 4
	noise.fractal_lacunarity = 2.1
	noise.fractal_gain = 0.52

	var size := 192
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var bump := Image.create(size, size, false, Image.FORMAT_L8)
	for y: int in size:
		for x: int in size:
			var n := noise.get_noise_2d(float(x), float(y))
			var grain := fmod(sin(float(x) * 12.9898 + float(y) * 78.233 + float(seed_val)) * 43758.5453, 1.0)
			var delta := n * variation + (grain - 0.5) * variation * 0.45
			var c := Color(
				clampf(base_color.r + delta, 0.0, 1.0),
				clampf(base_color.g + delta, 0.0, 1.0),
				clampf(base_color.b + delta, 0.0, 1.0),
			)
			img.set_pixel(x, y, c)
			var h := clampf(0.5 + n * 0.4 + (grain - 0.5) * 0.18, 0.0, 1.0)
			bump.set_pixel(x, y, Color(h, h, h))
	img.generate_mipmaps()
	bump.bump_map_to_normal_map(1.6)
	bump.generate_mipmaps()
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.normal_enabled = true
	mat.normal_texture = ImageTexture.create_from_image(bump)
	mat.normal_scale = 0.45
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat


static func part(parent: Node3D, mesh: Mesh, at: Vector3, paint: Material) -> MeshInstance3D:
	var part_mesh := MeshInstance3D.new()
	part_mesh.mesh = mesh
	part_mesh.position = at
	part_mesh.material_override = paint
	parent.add_child(part_mesh)
	return part_mesh


static func box(parent: Node3D, at: Vector3, size: Vector3, paint: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return part(parent, mesh, at, paint)


static func cylinder(
	parent: Node3D,
	at: Vector3,
	radius: float,
	height: float,
	paint: Material,
	segments: int = 20,
) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = segments
	return part(parent, mesh, at, paint)
