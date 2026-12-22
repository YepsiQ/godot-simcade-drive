extends RefCounted

const Tile = preload("res://addons/simcade_dirt/stream/tile.gd")
const Ground = preload("res://addons/simcade_dirt/ground.gd")
const REACH := 11
const FINE := 256
var _ground: Ground
var _meshes: Array[Mesh] = []
var _visible := {}
var _unused: Array[MeshInstance3D] = []

func _init(ground: Ground) -> void:
	_ground = ground
	_ground.material.set_shader_parameter(&"width_m", Tile.SPAN)
	var high := PlaneMesh.new()
	high.size = Vector2.ONE * Tile.SIDE
	high.subdivide_width = FINE - 1
	high.subdivide_depth = FINE - 1
	_meshes = [high, _coarse(64), _coarse(16)]


# Coarser interiors retain the complete 256-interval outer edge. Adjacent
# resolution levels displace the same world-space vertices, with no T-joints.
func _coarse(n: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var stride := n + 1
	for z in stride:
		for x in stride:
			vertices.append(Vector3(float(x) / n - 0.5, 0, float(z) / n - 0.5) * Tile.SIDE)
	var segments := FINE / n
	for z in n:
		for x in n:
			var a := z * stride + x
			if z > 0 and x > 0 and z < n - 1 and x < n - 1:
				indices.append_array(PackedInt32Array([a, a+1, a+stride, a+1, a+stride+1, a+stride]))
				continue
			var center := vertices.size()
			vertices.append((vertices[a] + vertices[a + stride + 1]) * 0.5)
			var ends := [a, a + 1, a + stride + 1, a + stride, a]
			var border := [z == 0, x == n - 1, z == n - 1, x == 0]
			for j in 4:
				var count: int = segments if border[j] else 1
				var start: int = ends[j]
				var finish: int = ends[j+1]
				var previous := start
				for k in range(1, count + 1):
					var current := finish
					if k != count:
						current = vertices.size()
						vertices.append(vertices[start].lerp(vertices[finish], float(k) / count))
					indices.append_array(PackedInt32Array([center, previous, current]))
					previous = current
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return mesh

func move(focus: Vector2i) -> void:
	for k: Vector2i in _visible.keys():
		if Tile.distance(k, focus) > REACH:
			var node: MeshInstance3D = _visible[k]
			node.visible = false
			node.material_override = _ground.material
			_unused.append(node)
			_visible.erase(k)
	for z in range(focus.y - REACH, focus.y + REACH + 1):
		for x in range(focus.x - REACH, focus.x + REACH + 1):
			var k := Vector2i(x, z)
			if not cells.has_point(k):
				continue
			var d := Tile.distance(k, focus)
			var level := 0 if d <= Tile.RADIUS else (1 if d <= 4 else 2)
			var patch: MeshInstance3D = _visible.get(k)
			if not patch:
				if _unused.is_empty():
					patch = MeshInstance3D.new()
					patch.extra_cull_margin = 0.26 + (Ground.ShapeMap.MAX_RELIEF_M if _ground.shape_map.natural_relief else 0.0)
					patch.material_override = _ground.material
					_ground.add_child(patch)
				else:
					patch = _unused.pop_back()
				patch.position = Vector3(x + 0.5, 0, z + 0.5) * Tile.SIDE
				_visible[k] = patch
				patch.visible = true
			if patch.mesh != _meshes[level]:
				patch.mesh = _meshes[level]
				patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if level == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func set_surface(k: Vector2i, mat: ShaderMaterial) -> void:
	if _visible.has(k):
		_visible[k].material_override = mat if mat else _ground.material

var cells: Rect2i
