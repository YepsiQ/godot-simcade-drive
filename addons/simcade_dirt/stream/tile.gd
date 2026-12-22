extends RefCounted

const SoilPage = preload("res://addons/simcade_dirt/stream/soil_page.gd")
const SIDE := 12.0
const WORLD := 480.0
const LIMIT := 20
const RADIUS := 2
const MAX_ACTIVE := 25
# 06 world texel spacing. Both textures cover an extra 9.375 cm on each
# side so warping, bilinear filtering and finite differences cross the seam.
const MACRO := 520
const DETAIL := 2080
const PAD := 0.09375
const SPAN := SIDE + 2.0 * PAD
const CPU := 196
const STEP := 0.0625
const BORDER := 0.125
const CPU_BYTES := CPU * CPU * 12
const HEIGHT_BYTES := MACRO * MACRO * 8
const TREAD_BYTES := DETAIL * DETAIL
const RAW_BYTES := CPU_BYTES + HEIGHT_BYTES + TREAD_BYTES

class Snapshot:
	var cell: Vector2i
	var revision: int
	var clock: float
	var wall: float
	var physics: PackedByteArray
	var macro: PackedByteArray
	var tread: PackedByteArray
	var copies := 0

class Slot:
	var usable := false
	var allocated := false
	var height: RID
	var tread: RID
	var height_set: RID
	var tread_set: RID

var cell: Vector2i
var center: Vector2
var page: SoilPage
var slot := Slot.new()
var material: ShaderMaterial
var macro_view := Texture2DRD.new()
var detail_view := Texture2DRD.new()
var time_shift := 0.0
var revision := 0
var queued := 0
var saved := 0
var last_change := 0.0
var last_save := 0.0
var retiring := false

static func key(p: Vector2) -> Vector2i:
	return Vector2i((p / SIDE).floor())

static func in_world(k: Vector2i) -> bool:
	return k.x >= -LIMIT and k.y >= -LIMIT and k.x < LIMIT and k.y < LIMIT

static func distance(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))

func _init(k: Vector2i, base: ShaderMaterial, data: Snapshot = null) -> void:
	cell = k
	center = (Vector2(k) + Vector2.ONE * 0.5) * SIDE
	var corner := Vector2(k) * SIDE - Vector2.ONE * BORDER
	var now := Time.get_ticks_msec() * 0.001
	last_save = now
	if data:
		var age := clampf(Time.get_unix_time_from_system() - data.wall, 0.0, 300.0)
		time_shift = data.clock + age - now
		page = SoilPage.new(CPU, STEP, corner, data.physics)
	else:
		page = SoilPage.new(CPU, STEP, corner)
	material = base.duplicate(false) as ShaderMaterial
	material.set_shader_parameter(&"now_s", now + time_shift)

func snapshot() -> Snapshot:
	var data := Snapshot.new()
	data.cell = cell
	data.clock = Time.get_ticks_msec() * 0.001 + time_shift
	data.wall = Time.get_unix_time_from_system()
	data.revision = revision
	data.physics = page.snapshot()
	return data

func unlink() -> void:
	retiring = true
	material.set_shader_parameter(&"height_m", null)
	material.set_shader_parameter(&"tread_map", null)
	macro_view.texture_rd_rid = RID()
	detail_view.texture_rd_rid = RID()
