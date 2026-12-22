extends Node3D

const LIMIT := 448
var pool := GPUParticles3D.new()
var process_mat := ShaderMaterial.new()
var six := ShaderMaterial.new()
var old := ShaderMaterial.new()
var modern := true
var rng := RandomNumberGenerator.new()
var credit := {}
var rate_scale := 1.0
var spawned := 0

func _ready() -> void:
	rng.seed = 47051
	six.shader = preload("res://addons/simcade_dirt/fx/six.gdshader")
	for name_ in ["positive","negative"]:
		var img := Image.load_from_file(ProjectSettings.globalize_path("res://addons/simcade_dirt/fx/" + name_ + ".png"))
		assert(img and img.get_width()==1536)
		img.generate_mipmaps()
		six.set_shader_parameter(name_,ImageTexture.create_from_image(img))
	old.shader = preload("res://addons/simcade_dirt/fx/mech_plume.gdshader")
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 8:
		for p in [Vector2.ZERO,Vector2.RIGHT.rotated(i*PI/4+PI/8)*0.54,Vector2.RIGHT.rotated((i+1)*PI/4+PI/8)*0.54]:
			st.set_uv(Vector2(p.x+0.5,0.5-p.y))
			st.add_vertex(Vector3(p.x,p.y,0))
	st.index()
	pool.draw_pass_1 = st.commit()
	pool.material_override = six
	process_mat.shader = preload("res://addons/simcade_dirt/fx/advect.gdshader")
	pool.process_material = process_mat
	pool.emitting = false
	pool.amount = LIMIT
	pool.lifetime = 10
	pool.fixed_fps = 60
	pool.local_coords = false
	pool.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.visibility_aabb = AABB(Vector3(-90,-10,-90),Vector3(180,48,180))
	pool.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(pool)

func select(version: bool) -> void:
	modern = version
	pool.material_override = six if modern else old

func begin(pos: Vector3, camera: Camera3D, option: Dictionary) -> void:
	pool.global_position = pos
	var range_m := camera.global_position.distance_to(pos)
	var distance := 1.0-smoothstep(25,95,range_m)
	var coverage := clampf(2.8/maxf(0.5,range_m*tan(deg_to_rad(camera.fov*0.5))),0,1)
	rate_scale = option.budget*distance*lerpf(1,0.69,smoothstep(0.72,1,coverage))
	process_mat.set_shader_parameter("wind",Vector2(option.wind,option.cross))
	six.set_shader_parameter("softness",option.fade)
	six.set_shader_parameter("contrast",option.light)
	six.set_shader_parameter("scatter",option.phase)

func puff(key: int, dt: float, rate: float, pos: Vector3, velocity: Vector3, tint: Color, width: float, life: float, growth: float, curl: float, aspect:=0.82) -> void:
	var available: float = credit.get(key,0.0)+dt*rate*rate_scale
	credit[key] = fmod(available,1.0)
	for i in mini(int(available),5):
		var scale_ := width*rng.randf_range(0.72,1.20)
		var xf := Transform3D(Basis.from_scale(Vector3(scale_,scale_*aspect,maxf(0.01,curl))),pos)
		xf.origin += Vector3(rng.randf_range(-0.13,0.13),rng.randf_range(0,0.07),rng.randf_range(-0.14,0.14))*scale_
		var vel := velocity+Vector3(rng.randfn(),rng.randfn()*0.27,rng.randfn())*curl*0.39
		var data := Color(rng.randf(),0,1.0/clampf(life*rng.randf_range(0.85,1.15),0.15,9.8),growth*rng.randf_range(0.85,1.2))
		pool.emit_particle(xf,vel,tint,data,31)
		spawned += 1
