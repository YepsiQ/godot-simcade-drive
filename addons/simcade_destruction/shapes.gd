extends RefCounted

static func finish(color: Color, metallic := 0.0, roughness := 0.77) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.metallic = metallic
	mat.roughness = roughness
	return mat

static func display(parent: Node3D, shape: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = shape
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

static func box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return display(parent, mesh, pos, mat)

static func cylinder(parent: Node3D, bottom: float, top: float, height: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	mesh.radial_segments = 18
	mesh.rings = 1
	return display(parent, mesh, pos, mat)

static func hull(body: CollisionObject3D, size: Vector3, offset := Vector3.ZERO) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = offset
	body.add_child(collider)
	return collider

static func lettering(parent: Node3D, pos: Vector3, value: String, height: float, color: Color) -> Label3D:
	var label := Label3D.new()
	label.text = value
	label.font_size = 96
	label.pixel_size = height / 70.0
	label.outline_size = 0
	label.modulate = color
	label.position = pos
	label.shaded = true
	label.double_sided = false
	parent.add_child(label)
	return label
