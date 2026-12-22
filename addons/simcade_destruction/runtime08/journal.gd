extends RefCounted

# Render-thread only. The payload is plain CPU data, never RID or Object.
# After a long series of hits, fold the prefix into a lossless keyframe.
const CODEC := FileAccess.COMPRESSION_ZSTD
var base := PackedByteArray()
var length := 0
var records := []

func reset() -> void:
	base = PackedByteArray()
	length = 0
	records = []

func fold(rd: RenderingDevice, rid: RID, expected: int) -> void:
	var raw := rd.texture_get_data(rid,0)
	if raw.size()!=expected:
		push_error("08 | unexpected texture layout")
		return
	base = raw.compress(CODEC)
	length = raw.size()
	records = []

func read() -> Dictionary:
	return {"base":base,"size":length,"ops":records.duplicate()}

func load_data(data: Dictionary) -> void:
	base = data.base
	length = data.size
	records = data.ops.duplicate()

func pixels() -> PackedByteArray:
	return base.decompress(length,CODEC) if length>0 else PackedByteArray()
