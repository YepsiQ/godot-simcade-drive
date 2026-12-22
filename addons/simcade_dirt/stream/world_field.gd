extends "res://addons/simcade_dirt/heightfield.gd"

const Tile = preload("res://addons/simcade_dirt/stream/tile.gd")
const SoilPage = preload("res://addons/simcade_dirt/stream/soil_page.gd")
const Archive = preload("res://addons/simcade_dirt/stream/archive.gd")
const Gpu = preload("res://addons/simcade_dirt/stream/tile_gpu.gd")
const Region = preload("res://addons/simcade_dirt/runtime/region.gd")
const SHARED_PARAMS := [&"response", &"dry_response", &"dry_exit", &"depth_gain", &"exit_range", &"weather", &"height_range"]
const NO_CELL := Vector2i(100000, 100000)
const REACH := MARGIN + Tile.BORDER
const QUERY_INTERVAL := 0.075

var focus := NO_CELL
var archive: Archive
var _base: ShaderMaterial
var _region: Region
var _shared := {}
var _last_position := Vector2.INF
var _capture_started := 0.0
var _gpu := Gpu.new()
var _live := {}
var _preload_queue: Array[Vector2i] = []
var _pending: Tile.Snapshot
var _next_poll := 0.0
var _position := Vector2.ZERO
var _last_saved := 0.0
var _last_refresh := 0.0
var _first_pair := true
var _requested := {}

func configure(area: Region, folder: String, version_two: bool) -> void:
	_region = area
	_base = area.material
	archive = Archive.new(folder, version_two, area.legacy_folder if version_two else "")
	archive.committed.connect(_committed)

func start(_timed_fields: bool = true, _imprint: bool = true) -> void:
	_timed = true
	# Parent consumes the same Simcade contacts and tyre phase as 06. Only
	# its submission step changes. Neither of the old full-pad images exists.
	treads = TreadField.new(Tile.SIDE)
	treads.streamed = true
	var source := FileAccess.get_file_as_string("res://addons/simcade_dirt/stamp.comp")
	var detail := FileAccess.get_file_as_string("res://addons/simcade_dirt/tread.comp")
	source = source.replace("#version 450", "#version 450\n#define SOIL_02\n#define SOIL_03")
	detail = detail.replace("#version 450", "#version 450\n#define DIRTLAB_07")
	RenderingServer.call_on_render_thread(_gpu.initialize.bind(PackedStringArray([source, detail]), _started))

func _started(error: String) -> void:
	if _closed:
		return
	if not error.is_empty():
		_fail(error)
		return
	ready = true
	print("DirtLab | region ", _region.id, " | ", _region.cells, " | 12 m tiles | max ", Tile.MAX_ACTIVE)

func page_at(p: Vector2) -> SoilPage:
	var tile: Tile = _live.get(Tile.key(p))
	return tile.page if tile else null

func _activate(k: Vector2i, data: Tile.Snapshot = null) -> Tile:
	var tile := Tile.new(k, _base, data)
	_live[k] = tile
	RenderingServer.call_on_render_thread(_gpu.acquire.bind(tile.slot, data, _published.bind(tile)))
	if data and _seed_contacts:
		# Opening a saved drive must not press the stationary spawn twice.
		_seed_contacts = false
	return tile

func _published(ok: bool, tile: Tile) -> void:
	if _closed or tile.retiring:
		return
	if not ok:
		_fail("GPU bölgesi bağlanamadı %s" % tile.cell)
		return
	tile.macro_view.texture_rd_rid = tile.slot.height
	tile.detail_view.texture_rd_rid = tile.slot.tread
	tile.material.set_shader_parameter(&"height_m", tile.macro_view)
	tile.material.set_shader_parameter(&"tread_map", tile.detail_view)
	tile.material.set_shader_parameter(&"use_treads", true)
	_update_material(tile, Time.get_ticks_msec() * 0.001)
	if _region.show_cell.is_valid():
		_region.show_cell.call(tile.cell, tile.material)

func _update_material(tile: Tile, now: float) -> void:
	tile.material.set_shader_parameter(&"now_s", now + tile.time_shift)
	tile.material.set_shader_parameter(&"focus_xz", _position)
	for name: StringName in SHARED_PARAMS:
		tile.material.set_shader_parameter(name, _base.get_shader_parameter(name))

func refresh() -> void:
	if _closed or not ready:
		return
	var now := Time.get_ticks_msec() * 0.001
	# Bind each static value once per change instead of once per tile per frame.
	for name: StringName in SHARED_PARAMS:
		var value: Variant = _base.get_shader_parameter(name)
		if _shared.has(name) and _shared[name] == value:
			continue
		_shared[name] = value
		for tile: Tile in _live.values():
			tile.material.set_shader_parameter(name, value)
	for tile: Tile in _live.values():
		tile.material.set_shader_parameter(&"now_s", now + tile.time_shift)
		if _last_position != _position:
			tile.material.set_shader_parameter(&"focus_xz", _position)
	_last_position = _position
	_last_refresh = now

func _take(k: Vector2i) -> Tile:
	if _live.has(k):
		return _live[k]
	_preload_queue.erase(k)
	var data: Tile.Snapshot
	if archive.exists(k):
		archive.request(k)
		data = archive.collect(k)
	return _activate(k, data)

func _shift(k: Vector2i) -> void:
	focus = k
	for old: Vector2i in _live.keys():
		if Tile.distance(old, focus) > Tile.RADIUS:
			_evict(_live[old])
	if _region.move_window.is_valid():
		_region.move_window.call(focus)
	_preload_queue.clear()
	for z in range(k.y - Tile.RADIUS, k.y + Tile.RADIUS + 1):
		for x in range(k.x - Tile.RADIUS, k.x + Tile.RADIUS + 1):
			var candidate := Vector2i(x, z)
			if _region.cells.has_point(candidate) and not _live.has(candidate) and archive.exists(candidate):
				_preload_queue.append(candidate)
	_preload_queue.sort_custom(_nearer)

func _distance_sq(k: Vector2i) -> float:
	var center := (Vector2(k) + Vector2.ONE * 0.5) * Tile.SIDE
	return _position.distance_squared_to(center)

func _nearer(a: Vector2i, b: Vector2i) -> bool:
	return _distance_sq(a) < _distance_sq(b)

func move(position: Vector3) -> void:
	if not ready or not position.is_finite():
		return
	_position = Vector2(position.x, position.z)
	# A car can straddle the boundary while its centre is already outside.
	var k := Tile.key(_position).clamp(_region.cells.position, _region.cells.end - Vector2i.ONE)
	var delta := (_position - (Vector2(focus) + Vector2.ONE * 0.5) * Tile.SIDE).abs()
	# Hysteresis keeps the window stable when driving exactly on a seam.
	if k != focus and maxf(delta.x, delta.y) > Tile.SIDE * 0.5 + 0.65:
		_shift(k)
	# Normal approaches have a two-ring head start. After a teleport only
	# the pages immediately under the car may need a blocking disk join.
	for index in range(_preload_queue.size() - 1, -1, -1):
		var key := _preload_queue[index]
		var corner := Vector2(key) * Tile.SIDE
		if Rect2(corner, Vector2.ONE * Tile.SIDE).grow(3.25).has_point(_position):
			_take(key)
	for key: Vector2i in archive.jobs.keys():
		if not archive.complete(key):
			continue
		var data := archive.collect(key)
		if _preload_queue.has(key):
			_preload_queue.erase(key)
			if data and not _live.has(key):
				_activate(key, data)
				break # At most one non-critical upload per tick.
	for key: Vector2i in _preload_queue:
		if archive.jobs.size() >= Archive.WORKERS:
			break
		archive.request(key)
	var now := Time.get_ticks_msec() * 0.001
	if now >= _next_poll:
		_next_poll = now + QUERY_INTERVAL
		_schedule_save(now)

func _schedule_save(now: float) -> void:
	if _region.id == "smoke07":
		return
	if _pending and now - _capture_started > 3.0:
		# An empty/lost asynchronous completion must not starve other tiles.
		var stalled: Tile = _live.get(_pending.cell)
		_pending = null
		if stalled:
			_flush_tile(stalled)
	if _pending or archive.jobs.size() >= Archive.WORKERS:
		return
	for tile: Tile in _live.values():
		if tile.revision == tile.queued or archive.jobs.has(tile.cell) or archive.blocked(tile.cell):
			continue
		# Pre-save settled tracks while still resident. Long continuous runs
		# get a checkpoint even if the current tile never becomes idle.
		if not _requested.has(tile.cell) and now - tile.last_change < 0.11 and now - tile.last_save < 10.0:
			continue
		_pending = tile.snapshot()
		_capture_started = now
		RenderingServer.call_on_render_thread(_gpu.capture.bind(tile.slot, _pending, _captured.bind(tile)))
		return

func _captured(data: Tile.Snapshot, tile: Tile) -> void:
	if _pending != data or _closed or tile.retiring:
		return
	_pending = null
	if data.macro.size() == Tile.HEIGHT_BYTES and data.tread.size() == Tile.TREAD_BYTES:
		_store(tile, data)
	else:
		_flush_tile(tile)

func _store(tile: Tile, data: Tile.Snapshot) -> void:
	if not archive.save(data):
		return
	tile.queued = data.revision

func _committed(cell: Vector2i, revision: int) -> void:
	_last_saved = Time.get_ticks_msec() * 0.001
	if revision >= _requested.get(cell, 0):
		_requested.erase(cell)
	var tile: Tile = _live.get(cell)
	if tile:
		tile.saved = revision
		tile.last_save = _last_saved

func _flush_tile(tile: Tile) -> void:
	if _region.id == "smoke07":
		return
	if _pending and _pending.cell == tile.cell:
		_pending = null # Ignore the older async completion after a forced flush.
	if tile.revision == tile.queued or archive.blocked(tile.cell):
		return
	var data := tile.snapshot()
	var fence := Semaphore.new()
	RenderingServer.call_on_render_thread(_gpu.capture_now.bind(tile.slot, data, fence))
	fence.wait()
	if data.macro.size() != Tile.HEIGHT_BYTES or data.tread.size() != Tile.TREAD_BYTES:
		archive.failed = true
		push_warning("Eksik GPU verisi, kayıt korunuyor %s" % tile.cell)
		return
	_store(tile, data)

func _evict(tile: Tile) -> void:
	_flush_tile(tile)
	if _region.show_cell.is_valid():
		_region.show_cell.call(tile.cell, null)
	tile.unlink()
	RenderingServer.call_on_render_thread(_gpu.retire.bind(tile.slot))
	_live.erase(tile.cell)

func _commit(points: PackedFloat32Array, _low: Vector2, _high: Vector2, _count: int,
		patches: Array[TreadField.Patch]) -> void:
	# The full world-space segment and phase go to every intersected tile.
	# Do not trim the segment at the boundary or restart the wheel angle.
	var recipients := {}
	for cmd in patches:
		var off := 4 * cmd.wheel_index
		var a := Vector2(points[off], points[off + 1])
		var b := Vector2(points[off + 2], points[off + 3])
		var lo := Tile.key(a.min(b) - Vector2.ONE * REACH)
		var hi := Tile.key(a.max(b) + Vector2.ONE * REACH)
		if lo != hi and _first_pair:
			_first_pair = false
			print("DirtLab | shared seam stroke ", lo, " -> ", hi)
		for z in range(lo.y, hi.y + 1):
			for x in range(lo.x, hi.x + 1):
				var k := Vector2i(x, z)
				if not _region.cells.has_point(k) or Tile.distance(k, focus) > Tile.RADIUS:
					continue
				if not recipients.has(k):
					recipients[k] = []
				recipients[k].append(cmd)
	for k: Vector2i in recipients:
		_commit_tile(_take(k), points, recipients[k])

func _commit_tile(tile: Tile, src: PackedFloat32Array, items: Array) -> void:
	var pts := src.duplicate()
	var low := Vector2.INF
	var high := -Vector2.INF
	var stamps: Array[TreadField.Patch] = []
	var half := Vector2.ONE * (Tile.SPAN * 0.5)
	var active := 0
	pts[24] += tile.time_shift
	for item: TreadField.Patch in items:
		var i := item.wheel_index
		active |= 1 << i
		var off := 4 * i
		var a := Vector2(src[off], src[off + 1])
		var b := Vector2(src[off + 2], src[off + 3])
		# The same source patch may also be used by the adjacent cell.
		var args := item.local_params.duplicate()
		tile.page.raster(a, b, pts[16 + i], args[14], pts[28 + i], args[11], pts[24])
		a -= tile.center
		b -= tile.center
		low = low.min(a).min(b)
		high = high.max(a).max(b)
		pts[off] = a.x
		pts[off + 1] = a.y
		pts[off + 2] = b.x
		pts[off + 3] = b.y
		var step := Tile.SPAN / Tile.DETAIL
		var pad := Vector2.ONE * TreadField.MARGIN
		var start_px := Vector2i(((a.min(b) + half - pad) / step).floor()).clampi(0, Tile.DETAIL)
		var end_px := Vector2i(((a.max(b) + half + pad) / step).ceil()).clampi(0, Tile.DETAIL)
		var extent := end_px - start_px
		if extent.x > 0 and extent.y > 0:
			for j in 4:
				args[j] = pts[off + j]
			args[16] = start_px.x
			args[17] = start_px.y
			args[18] = step
			args[19] = half.x
			args.append_array(PackedFloat32Array([tile.cell.x * 2048 - 16, tile.cell.y * 2048 - 16, 0, 0]))
			var patch := TreadField.Patch.new()
			patch.params = args.to_byte_array()
			patch.groups = Vector2i(ceili(extent.x / 8.0), ceili(extent.y / 8.0))
			stamps.append(patch)
	for i in 4:
		if (active & (1 << i)) == 0:
			pts[16 + i] = 0.0
	tile.last_change = src[24]
	tile.revision += 1
	var pitch := Tile.SPAN / Tile.MACRO
	var bottom := Vector2i(((low + half - Vector2.ONE * MARGIN) / pitch).floor()).clampi(0, Tile.MACRO)
	var top := Vector2i(((high + half + Vector2.ONE * MARGIN) / pitch).ceil()).clampi(0, Tile.MACRO)
	var span := top - bottom
	if span.x <= 0 or span.y <= 0:
		return
	pts[20] = bottom.x
	pts[21] = bottom.y
	pts[22] = pitch
	pts[23] = half.x
	RenderingServer.call_on_render_thread(_gpu.dispatch.bind(tile.slot, pts.to_byte_array(), span, stamps))

func hud_info() -> String:
	var state := "Otomatik kayıt"
	if archive.failed:
		state = "Kayıt korumalı · log"
	elif _pending or not _requested.is_empty() or not archive.jobs.is_empty():
		state = "Kaydediliyor"
	elif archive.writes > 0 and _last_refresh - _last_saved < 1.2:
		state = "Kaydedildi"
	elif archive.recovered > 0:
		state = "Yedekten yüklendi"
	return "Bölge  %d,%d    ·    GPU  %d / %d    ·    %s" % [focus.x, focus.y, _live.size(), Tile.MAX_ACTIVE, state]

func request_save() -> void:
	for tile: Tile in _live.values():
		if tile.revision != tile.saved:
			_requested[tile.cell] = tile.revision

func flush() -> void:
	for tile: Tile in _live.values():
		_flush_tile(tile)
	archive.finish()

func clear() -> void:
	if _closed or not archive:
		return
	flush()
	if not archive.new_session():
		return
	for tile: Tile in _live.values():
		_evict(tile)
	_preload_queue.clear()
	_requested.clear()
	break_path()
	_seed_contacts = false
	focus = NO_CELL

func close() -> void:
	if _closed:
		return
	_closed = true
	ready = false
	terrain_stamp = Callable()
	if archive:
		flush()
		for tile: Tile in _live.values():
			_evict(tile)
		archive.committed.disconnect(_committed)
		print("DirtLab | writes ", archive.writes, " reads ", archive.reads, " recovered ", archive.recovered, " | disk error ", archive.failed)
	_region = null
	_base = null
	RenderingServer.call_on_render_thread(_gpu.release)
