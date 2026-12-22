extends RefCounted

const Tile = preload("res://addons/simcade_dirt/stream/tile.gd")
const ROOT := "user://dirtlab07/valley_v1"
const MAGIC := 0x444C3037
const VERSION := 1
const MAGIC_V2 := 0x444C3038
const VERSION_V2 := 2
const HEADER := 40
const DIGEST := 32
signal committed(cell: Vector2i, revision: int)
const WORKERS := 3

class Job:
	var id: int
	var path: String
	var data: Tile.Snapshot
	var writing: bool
	var v2 := false
	var preserve_backup := false
	var recovered := false
	var incompatible := false
	var error := ""

var folder: String
var jobs := {}
var writes := 0
var reads := 0
var failed := false
var _blocked := {}
var _suspect := {}
var _legacy := ""
var _v2 := false
var recovered := 0

func _init(path: String = ROOT, current: bool = false, legacy: String = "") -> void:
	_v2 = current
	folder = ProjectSettings.globalize_path(path)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		_error("Kayıt dizini oluşturulamadı: " + folder)
	if _v2 and not legacy.is_empty() and not FileAccess.file_exists(folder.path_join(".reset")):
		_legacy = ProjectSettings.globalize_path(legacy)
	print("DirtLab | archive ", folder, " v", VERSION_V2 if current else VERSION)

func _path(k: Vector2i) -> String:
	return folder.path_join(("%d_%d.dl8" if _v2 else "%d_%d.dl7") % [k.x, k.y])

func _read_path(k: Vector2i) -> String:
	var path := _path(k)
	if not _legacy.is_empty() and not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".bak"):
		return _legacy.path_join("%d_%d.dl7" % [k.x, k.y])
	return path

func blocked(k: Vector2i) -> bool:
	return _blocked.has(k)

func exists(k: Vector2i) -> bool:
	if _blocked.has(k):
		return false
	var path := _read_path(k)
	return jobs.has(k) or FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak")

func _error(message: String) -> void:
	failed = true
	push_warning("DirtLab | " + message)

func _digest(header: PackedByteArray, payload: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(header)
	ctx.update(payload)
	return ctx.finish()

# The worker receives only immutable bytes, never scene or RenderingDevice state.
func _save(job: Job) -> void:
	var data := job.data
	if data.physics.size() != Tile.CPU_BYTES or data.macro.size() != Tile.HEIGHT_BYTES or data.tread.size() != Tile.TREAD_BYTES:
		job.error = "Eksik zemin verisi"
		return
	var raw := data.physics.duplicate()
	raw.append_array(data.macro)
	raw.append_array(data.tread)
	var encoded := raw.compress(FileAccess.COMPRESSION_ZSTD)
	if encoded.is_empty():
		job.error = "Zemin sıkıştırılamadı"
		return
	var tmp := job.path + ".part"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if not file:
		job.error = "Geçici kayıt açılamadı"
		return
	var head := PackedByteArray()
	head.resize(HEADER)
	head.encode_u32(0, MAGIC_V2 if job.v2 else MAGIC)
	head.encode_u32(4, VERSION_V2 if job.v2 else VERSION)
	head.encode_s32(8, data.cell.x)
	head.encode_s32(12, data.cell.y)
	head.encode_double(16, data.clock)
	head.encode_double(24, data.wall)
	head.encode_u32(32, Tile.RAW_BYTES)
	head.encode_u32(36, encoded.size() if job.v2 else hash(raw) & 0xffffffff)
	file.store_buffer(head)
	if job.v2:
		file.store_buffer(_digest(head, encoded))
	file.store_buffer(encoded)
	file.flush()
	var valid := file.get_error() == OK and file.get_length() == HEADER + encoded.size() + (DIGEST if job.v2 else 0)
	file.close()
	if not valid:
		job.error = "Eksik yazma"
		return
	# Keep a recoverable file through the Windows rename, including power loss.
	var backup := job.path + ".bak"
	if FileAccess.file_exists(job.path):
		var previous := backup
		if job.preserve_backup:
			previous = job.path + ".bad_" + str(Time.get_ticks_usec())
		elif FileAccess.file_exists(backup) and DirAccess.remove_absolute(backup) != OK:
			job.error = "Eski yedek değiştirilemedi"
			return
		if DirAccess.rename_absolute(job.path, previous) != OK:
			job.error = "Önceki kayıt taşınamadı"
			return
	if DirAccess.rename_absolute(tmp, job.path) != OK:
		if FileAccess.file_exists(backup):
			DirAccess.rename_absolute(backup, job.path)
		job.error = "Yeni kayıt etkinleştirilemedi"

func _decode(path: String, job: Job) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	var prefix := HEADER + (DIGEST if job.v2 else 0)
	if not file or file.get_length() <= prefix or file.get_length() > Tile.RAW_BYTES + 65536:
		return "Geçersiz kayıt uzunluğu"
	var head := file.get_buffer(HEADER)
	if head.size() != HEADER:
		return "Eksik başlık"
	var data := job.data
	var magic := MAGIC_V2 if job.v2 else MAGIC
	if head.decode_u32(0) != magic:
		return "Bilinmeyen dosya biçimi"
	if head.decode_u32(4) != (VERSION_V2 if job.v2 else VERSION):
		job.incompatible = true
		return "Desteklenmeyen sürüm"
	if head.decode_s32(8) != data.cell.x or head.decode_s32(12) != data.cell.y:
		return "Bölge kimliği uyuşmuyor"
	data.clock = head.decode_double(16)
	data.wall = head.decode_double(24)
	if head.decode_u32(32) != Tile.RAW_BYTES or not is_finite(data.clock) or not is_finite(data.wall) or data.clock < 0.0 or data.wall < 0.0:
		return "Geçersiz boyut veya zaman damgası"
	var checksum := head.decode_u32(36)
	var digest := file.get_buffer(DIGEST) if job.v2 else PackedByteArray()
	var encoded := file.get_buffer(file.get_length() - prefix)
	file.close()
	if job.v2 and (encoded.size() != checksum or _digest(head, encoded) != digest):
		return "SHA-256 doğrulanamadı"
	var raw := encoded.decompress(Tile.RAW_BYTES, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != Tile.RAW_BYTES or (not job.v2 and (hash(raw) & 0xffffffff) != checksum):
		return "Kayıt sağlama toplamı uyuşmuyor"
	data.physics = raw.slice(0, Tile.CPU_BYTES)
	data.macro = raw.slice(Tile.CPU_BYTES, Tile.CPU_BYTES + Tile.HEIGHT_BYTES)
	data.tread = raw.slice(Tile.CPU_BYTES + Tile.HEIGHT_BYTES)
	return ""

func _read(job: Job) -> void:
	job.error = _decode(job.path, job)
	if job.error.is_empty() or job.incompatible or not FileAccess.file_exists(job.path + ".bak"):
		return
	job.error = _decode(job.path + ".bak", job)
	job.recovered = job.error.is_empty()

func _reserve() -> void:
	if jobs.size() < WORKERS:
		return
	# Bounded even when a teleport interrupts a full prefetch queue.
	for k: Vector2i in jobs.keys():
		if writing(k) or complete(k):
			collect(k)
			return
	collect(jobs.keys()[0])

func request(k: Vector2i) -> void:
	if jobs.has(k) or _blocked.has(k):
		return
	_reserve()
	var job := Job.new()
	job.path = _read_path(k)
	job.v2 = job.path.ends_with(".dl8")
	job.data = Tile.Snapshot.new()
	job.data.cell = k
	job.id = WorkerThreadPool.add_task(_read.bind(job))
	jobs[k] = job

func save(data: Tile.Snapshot) -> bool:
	var k := data.cell
	if jobs.has(k):
		collect(k)
	if _blocked.has(k):
		return false
	_reserve()
	var job := Job.new()
	job.writing = true
	job.v2 = _v2
	job.preserve_backup = _suspect.has(k)
	job.path = _path(k)
	job.data = data
	job.id = WorkerThreadPool.add_task(_save.bind(job))
	jobs[k] = job
	return true

func writing(k: Vector2i) -> bool:
	return jobs.has(k) and jobs[k].writing

func complete(k: Vector2i) -> bool:
	return jobs.has(k) and WorkerThreadPool.is_task_completed(jobs[k].id)

func collect(k: Vector2i) -> Tile.Snapshot:
	var job: Job = jobs.get(k)
	if not job:
		return null
	WorkerThreadPool.wait_for_task_completion(job.id)
	jobs.erase(k)
	if not job.error.is_empty():
		_error("%s · %s" % [k, job.error])
		_blocked[k] = true
		return null
	if job.writing:
		writes += 1
		_suspect.erase(k)
		committed.emit(k, job.data.revision)
	else:
		reads += 1
		if job.recovered:
			recovered += 1
			_suspect[k] = true
			print("DirtLab | recovered backup ", k)
	return job.data

func finish() -> void:
	for k: Vector2i in jobs.keys():
		collect(k)

func new_session() -> bool:
	finish()
	var backup := folder + "_before_clear_%d" % int(Time.get_unix_time_from_system() * 1000.0)
	if not DirAccess.get_files_at(folder).is_empty() and DirAccess.rename_absolute(folder, backup) != OK:
		_error("Önceki izler yedeklenemedi")
		return false
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		_error("Yeni kayıt klasörü oluşturulamadı")
		return false
	if _v2:
		var marker := FileAccess.open(folder.path_join(".reset"), FileAccess.WRITE)
		if not marker:
			_error("Sıfırlama bilgisi yazılamadı")
			return false
		marker.store_32(VERSION_V2)
		marker.close()
		_legacy = ""
	_suspect.clear()
	recovered = 0
	writes = 0
	reads = 0
	failed = false
	_blocked.clear()
	return true
