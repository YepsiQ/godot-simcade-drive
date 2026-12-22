extends "res://addons/simcade_dirt/runtime/region.gd"

const TileWindow = preload("res://addons/simcade_dirt/stream/window.gd")
const Ground = preload("res://addons/simcade_dirt/ground.gd")
var view: TileWindow
var shape: Ground.ShapeMap
var last_water := -1

func _init(host: Ground, temporary: bool) -> void:
	id = "smoke07" if temporary else "route07"
	cells = Rect2i(-1, -20, 2, 6)
	material = host.material
	shape = host.shape_map
	view = TileWindow.new(host)
	view.cells = cells
	show_cell = view.set_surface
	move_window = view.move
	ground_at = _base
	normal_at = _normal
	mask = Image.create(1, 288, false, Image.FORMAT_RG8)
	moisten(0.)

func _base(p: Vector2) -> Vector2:
	var land := shape.surface(p)
	var edge := smoothstep(0.,4.,minf(-p.y-168.,240.+p.y))
	return Vector2((land.r - 0.5) * shape.height_range * edge, land.g)

func _normal(p: Vector2) -> Vector3:
	var sx := _base(p+Vector2(.18,0)).x - _base(p-Vector2(.18,0)).x
	var sz := _base(p+Vector2(0,.18)).x - _base(p-Vector2(0,.18)).x
	return Vector3(-sx,.36,-sz).normalized()

# R blends the dry and deep-mud presets, G controls standing water.
# Both GPU tiles and tyre contacts read this same 25 cm strip.
func moisten(amount: float) -> void:
	var step := roundi(amount * 100.)
	if last_water == step:
		return
	last_water = step
	for row in 288:
		var s := 240. - (row+.5)*.25
		var damp := smoothstep(184.,193.,s)
		var mud := smoothstep(207.,217.,s)
		var weight := maxf(step*.006, .48*damp + .52*mud)
		mask.set_pixel(0,row,Color(weight,.20+.8*mud,0))
	if _mask_tex:
		_mask_tex.update(mask)
