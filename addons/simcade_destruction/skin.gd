extends RefCounted

const Field = preload("res://addons/simcade_destruction/dent_field.gd")
enum Response { METAL, PLASTIC, CARBON }

const PAINT = preload("res://addons/simcade_materials/enamel.gdshader")
var opaque := Shader.new()
var lens := Shader.new()

func _init() -> void:
	opaque.code = FileAccess.get_file_as_string("res://addons/simcade_destruction/skin.gdshader")
	lens.code = opaque.code.replace("// LENS_ALPHA", "ALPHA = base.a;")

# Bind once in the car's design space, before any hinge moves. All surfaces get
# their own parameters, while the two cars still share mesh and PBR resources.
func bind_mesh(mesh: MeshInstance3D, rest: Transform3D, field: Field,
		paint: Color, plastic: bool) -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	mesh.extra_cull_margin = 0.65
	for i in mesh.mesh.get_surface_count():
		var source := mesh.get_active_material(i) as StandardMaterial3D
		if not source:
			continue
		var name := source.resource_name
		var painted := name.begins_with("M_Paint_") and name not in ["M_Paint_Vermilion","M_Paint_Graphite"]
		var mode := Response.PLASTIC if plastic else Response.METAL
		if name.contains("Carbon"):
			mode = Response.CARBON
		var m := ShaderMaterial.new()
		m.shader = PAINT if painted or "Metallic" in name else (lens if source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED else opaque)
		m.resource_name = name
		m.set_meta("damage_surface",true)
		m.set_shader_parameter("dents", field.textures[Field.LIVE])
		m.set_shader_parameter("bind_pose", rest)
		m.set_shader_parameter("low", field.low)
		m.set_shader_parameter("span", field.span)
		if not field.rig.is_empty():
			var z: Dictionary = field.rig.zones
			m.set_shader_parameter("sheet_bounds",Vector4(z.hood[1],z.hood[0],z.lid[0],z.lid[1]))
			m.set_shader_parameter("frame_dims",Vector4(field.rig.cage.x[3],field.rig.cage.y[2],z.side[1],z.rear[1]))
			m.set_shader_parameter("axles",Vector2(field.rig.wheels.FL.hub[2],field.rig.wheels.RL.hub[2]))
			m.set_shader_parameter("pillar_z",field.rig.mounts[field.rig.doors[0]].box[1][2])
		m.set_shader_parameter("response", mode)
		m.set_shader_parameter("tint", paint if painted else source.albedo_color)
		m.set_shader_parameter("metal", 0.52 if painted else source.metallic)
		m.set_shader_parameter("rough", 0.26 if painted else source.roughness)
		m.set_shader_parameter("clear_coat", 0.88 if painted else 0.0)
		var glow := 1.9 if name in ["M_Emit_TailRed", "M_Emit_DRL"] else 0.0
		m.set_shader_parameter("glow", glow)
		if source.albedo_texture:
			m.set_shader_parameter("albedo_map", source.albedo_texture)
		if source.normal_enabled and source.normal_texture:
			m.set_shader_parameter("normal_map", source.normal_texture)
			m.set_shader_parameter("normal_strength", source.normal_scale)
		mesh.set_surface_override_material(i, m)
		result.append(m)
	return result
