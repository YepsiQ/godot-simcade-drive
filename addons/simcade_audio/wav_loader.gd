class_name WavLoader
extends RefCounted

## Zero-copy runtime RIFF/WAVE loader for MotorAudio 1A (Godot 4.7+/4.8).
## Supports PCM 16-bit natively, plus transparent 24-bit PCM & 32-bit float conversion
## at arbitrary sample rates (32 kHz, 36 kHz, 44.1 kHz, 48 kHz, 96 kHz).

static func load_wav(abs_path: String, loop: bool = true) -> AudioStreamWAV:
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		push_error("WavLoader: cannot open %s" % abs_path)
		return null
	var bytes := f.get_buffer(f.get_length())
	f.close()
	if bytes.size() < 44:
		push_error("WavLoader: file too small %s" % abs_path)
		return null
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		push_error("WavLoader: invalid RIFF/WAVE header %s" % abs_path)
		return null

	var offset := 12
	var audio_format := 1
	var channels := 1
	var sample_rate := 48000
	var bits_per_sample := 16
	var pcm_data := PackedByteArray()

	while offset + 8 <= bytes.size():
		var chunk_id := bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(offset + 4)
		var data_start := offset + 8
		var data_end := mini(bytes.size(), data_start + chunk_size)
		if chunk_id == "fmt " and chunk_size >= 16:
			audio_format = bytes.decode_u16(data_start)
			channels = bytes.decode_u16(data_start + 2)
			sample_rate = bytes.decode_u32(data_start + 4)
			bits_per_sample = bytes.decode_u16(data_start + 14)
		elif chunk_id == "data":
			pcm_data = bytes.slice(data_start, data_end)
			break
		offset = data_start + chunk_size + (chunk_size & 1)

	if pcm_data.is_empty():
		push_error("WavLoader: missing data chunk in %s" % abs_path)
		return null

	var out_pcm := PackedByteArray()
	var frame_count := 0
	if audio_format == 1 and bits_per_sample == 16:
		out_pcm = pcm_data
		frame_count = pcm_data.size() / (2 * maxi(1, channels))
	elif audio_format == 1 and bits_per_sample == 24:
		var total_samples := pcm_data.size() / 3
		out_pcm.resize(total_samples * 2)
		for i in range(total_samples):
			# Keep upper 16 bits of 24-bit little-endian sample
			out_pcm[i * 2] = pcm_data[i * 3 + 1]
			out_pcm[i * 2 + 1] = pcm_data[i * 3 + 2]
		frame_count = total_samples / maxi(1, channels)
	elif audio_format == 3 and bits_per_sample == 32:
		var total_samples := pcm_data.size() / 4
		out_pcm.resize(total_samples * 2)
		for i in range(total_samples):
			var v := clampf(pcm_data.decode_float(i * 4), -1.0, 1.0)
			out_pcm.encode_s16(i * 2, clampi(roundi(v * 32767.0), -32768, 32767))
		frame_count = total_samples / maxi(1, channels)
	else:
		push_error("WavLoader: unsupported WAV format (%d, %d-bit) in %s" % [audio_format, bits_per_sample, abs_path])
		return null

	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.stereo = (channels >= 2)
	stream.data = out_pcm
	if loop:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = frame_count
	else:
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return stream
