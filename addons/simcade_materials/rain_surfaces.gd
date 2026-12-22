extends RefCounted
# Existing 00B shaders by GLTF material slot. No replacement meshes.
const ENAMEL = preload("res://addons/simcade_materials/enamel.gdshader")
const LAMINATE = preload("res://addons/simcade_materials/laminate.gdshader")
const LOOM = preload("res://addons/simcade_materials/loom.gdshader")
static var grain: ImageTexture

func grain_map() -> ImageTexture:
	if grain:
		return grain
	var rng := RandomNumberGenerator.new()
	rng.seed = 90173
	var pixels := PackedByteArray()
	pixels.resize(512*512*4)
	for i in range(0,pixels.size(),4):
		pixels.encode_u32(i,rng.randi())
	var data := Image.create_from_data(512,512,false,Image.FORMAT_RGBA8,pixels)
	data.generate_mipmaps()
	grain = ImageTexture.create_from_image(data)
	return grain

func bind(shell: Node3D, cfg: Dictionary) -> Array[ShaderMaterial]:
	var result: Array[ShaderMaterial] = []
	var cache := {}
	for part: MeshInstance3D in shell.find_children("*","MeshInstance3D",true,false):
		if not part.mesh:
			continue
		for i in part.mesh.get_surface_count():
			var bound := part.get_active_material(i) as ShaderMaterial
			if bound and bound.has_meta("damage_surface"):
				var name := part.name.to_lower()
				if bound.shader==ENAMEL:
					for key in ["primary","base_rough","coat","coat_rough","metal","flakes","grain_mm","sparkle","flop","micro","peel","sharpness","fresnel","optical_depth"]:
						bound.set_shader_parameter(key,cfg[key])
					var rn := bound.resource_name.to_lower()
					if rn.begins_with("m_paint_") and rn not in ["m_paint_vermilion", "m_paint_graphite"]:
						bound.set_meta("primary_paint", true)
					else:
						bound.set_shader_parameter("primary", bound.get_shader_parameter("tint"))
					bound.set_shader_parameter("grain",grain_map())
				elif bound.has_meta("fracture"):
					var zone := 4 if bound.get_shader_parameter("glass_type")==2 else 1 if "windshield" in name else 3 if "rear" in name else 2
					bound.set_shader_parameter("water_zone",zone)
					bound.set_shader_parameter("lens",zone==4)
					bound.set_shader_parameter("tint",Color("1b2534") if zone==4 else cfg.tint)
					bound.set_shader_parameter("transmission",lerpf(.62,.965,cfg.lens) if zone==4 else cfg.transmission)
					bound.set_shader_parameter("rough",lerpf(.21,.024,cfg.lens) if zone==4 else cfg.glass_rough)
					bound.set_shader_parameter("clarity",cfg.sharpness)
					bound.set_shader_parameter("f0_scale",cfg.fresnel)
					bound.set_shader_parameter("thickness",[0.,1.295,2.55,2.33,1.30][zone])
				else:
					continue
				result.append(bound)
				continue
			var old := part.get_active_material(i) as StandardMaterial3D
			if not old:
				continue
			var key := old.resource_name.to_lower()
			var pane := part.name.to_lower()
			var zone := 0
			if "glass_oem" in key or "tinted glass" in key or "bay glass" in key:
				zone = 1 if "front" in pane or "wind" in pane and "shield" in pane else 3 if "rear" in pane else 2
			elif "lensclear" in key or "lenstailclear" in key or "polycarbonate" in key:
				zone = 4
			elif not ("paint" in key or "metallic" in key or "carbon" in key):
				continue
			var tag := key + str(zone)
			if not cache.has(tag):
				var mat := ShaderMaterial.new()
				mat.resource_name = old.resource_name
				if zone == 0 and "carbon" in key:
					mat.shader = LOOM
					mat.set_shader_parameter("weave",cfg.weave)
				elif zone == 0:
					mat.shader = ENAMEL
					for k in ["primary","base_rough","coat","coat_rough","metal","flakes","grain_mm","sparkle","flop","micro","peel","sharpness","fresnel","optical_depth"]:
						mat.set_shader_parameter(k,cfg[k])
					if key.begins_with("m_paint_") and key not in ["m_paint_vermilion", "m_paint_graphite"]:
						mat.set_meta("primary_paint", true)
					else:
						mat.set_shader_parameter("primary", old.albedo_color)
					mat.set_shader_parameter("grain",grain_map())
				else:
					mat.shader = LAMINATE
					mat.render_priority = 3 if zone==4 else 2
					mat.set_shader_parameter("lens",zone==4)
					mat.set_shader_parameter("tint",Color("1b2534") if zone==4 else cfg.tint)
					mat.set_shader_parameter("transmission",lerpf(.62,.965,cfg.lens) if zone==4 else cfg.transmission)
					mat.set_shader_parameter("rough",lerpf(.21,.024,cfg.lens) if zone==4 else cfg.glass_rough)
					mat.set_shader_parameter("clarity",cfg.sharpness)
					mat.set_shader_parameter("f0_scale",cfg.fresnel)
					mat.set_shader_parameter("thickness",[0.,1.295,2.55,2.33,1.30][zone])
				mat.set_shader_parameter("water_zone",zone)
				cache[tag] = mat
				result.append(mat)
			part.set_surface_override_material(i,cache[tag])
	return result
