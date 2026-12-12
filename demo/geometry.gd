extends RefCounted

# Basit düz yüzeyleri tek bir renkli ağda topla. Köşeler sağ el kuralına göre.
var _surface := SurfaceTool.new()

func _init() -> void:
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)

func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		color: Color, flip: bool = false, shade: float = 0.0) -> void:
	_surface.set_normal((b - a).cross(c - a).normalized() * (-1.0 if flip else 1.0))
	var corners: Array = [a, b, c, a, c, d] if flip else [a, c, b, a, d, c]
	for point: Vector3 in corners:
		_surface.set_color(color.darkened(shade) if point == a or point == d else color)
		_surface.add_vertex(point)

func finish(parent: Node3D, label: String) -> MeshInstance3D:
	_surface.index()
	var instance := MeshInstance3D.new()
	instance.name = label
	instance.mesh = _surface.commit()
	var paint := material(Color.WHITE)
	paint.vertex_color_use_as_albedo = true
	paint.vertex_color_is_srgb = true
	instance.material_override = paint
	parent.add_child(instance)
	return instance

static func material(color: Color) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	paint.roughness = 0.55
	return paint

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
