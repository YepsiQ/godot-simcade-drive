class_name VnsLayerBank
extends Node

## Faithful 1:1 Godot 4 implementation of a single ATG VehicleNoiseSynthesizer v1.9.3fix-2
## (commit 4241caca, MIT) bank instance (Engine OR Exhaust).
## Preserves exact VNS constant-power crossfading, combustion-cycle tick-quantized pair hold,
## hysteresis, maxPitchRatioBeyondPair soft-clamp/escape, cubic Hermite curves, and
## immediate unsmoothed filterLoad LPF/distortion tracking.

const WavLoaderUtil = preload("res://addons/simcade_audio/wav_loader.gd")
const HermiteUtil = preload("res://addons/simcade_audio/hermite_curve.gd")

class ClipLayer:
	var player: AudioStreamPlayer
	var reference_rpm: float = 1000.0
	var lo_pitch: float = 1.0
	var hi_pitch: float = 1.0
	var volume_offset: float = 0.0
	var pitch_offset: float = 0.0
	var cur_vol: float = 0.0
	var cur_pitch: float = 1.0
	var target_vol: float = 0.0
	var target_pitch: float = 1.0
	var clip_label: String = ""

class PairState:
	var initialized: bool = false
	var low_idx: int = 0
	var high_idx: int = 0
	var hold_until_time: float = 0.0

var layer_name: String = "engine"
var bus_name: StringName = &"VnsEngine"
var user_gain: float = 1.0
var bypass_filters: bool = false

# VNS v1.9.3fix-2 parameters (loaded from EngineAudioProfile)
var master_volume: float = 1.0
var idle_rpm: float = 1150.0
var max_rpm: float = 9500.0
var idle_volume: float = 0.50
var max_volume_acc: float = 1.0
var max_volume_dcc: float = 1.0
var load_volume_acc_factor: float = 0.5
var load_volume_dcc_factor: float = 0.5
var load_volume_min: float = 0.1
var load_crossover_point: float = 0.18
var load_blend_width: float = 0.10
var load_effectiveness_on_pitch: float = 0.03
var auto_blip: bool = true
var keep_bank_clips_playing: bool = true
var rpm_response_time: float = 0.035
var load_response_time: float = 0.013
var clip_volume_response_time: float = 0.008
var clip_pitch_response_time: float = 0.006
var pair_hysteresis_rpm: float = 120.0
var pair_hold_cycles: float = 1.0
var max_pitch_ratio_beyond_pair: float = 1.2
var combustion_events_per_rev: float = 4.0
var ac_pitch_trim: float = 0.0
var dc_pitch_trim: float = 0.0

var distortion_intensity: float = 0.2
var distortion_strength: float = 0.0
var muffling_intensity: float = 0.9
var low_pass_intensity: float = 0.2
var low_pass_strength: float = 0.0
var high_pass_strength: float = 0.0
var resonance_strength: float = 0.0
var default_presence_db: float = 0.0
var presence_db: float = 0.0
var legacy_1d_tone_ab: bool = false
var legacy_1d_muffling_intensity: float = -1.0
var legacy_1d_low_pass_min_hz: float = -1.0

var pitch_curve: HermiteUtil
var volume_curve: HermiteUtil
var distortion_curve: HermiteUtil
var low_pass_curve: HermiteUtil

# Runtime bank layers & state
var _acc_layers: Array[ClipLayer] = []
var _dec_layers: Array[ClipLayer] = []
var _acc_state := PairState.new()
var _dec_state := PairState.new()
var _smoothed_rpm: float = 1150.0
var _smoothed_load: float = 0.1
var _prev_smoothed_rpm: float = 1150.0
var _sim_time: float = 0.0
var _is_on: bool = true
var _non_dec_mode: bool = true

# Telemetry snapshot
var last_low_pass_hz: float = 20500.0
var last_distortion: float = 0.0
var last_active_summary: String = "(silent)"

func configure(p_name: String, cfg: Dictionary, audio_root: String, p_idle_rpm: float, p_max_rpm: float, p_cevpr: float) -> void:
	clear_players()
	layer_name = p_name
	bus_name = StringName(String(cfg.get("bus_name", "VnsEngine" if p_name == "engine" else "VnsExhaust")))
	idle_rpm = p_idle_rpm
	max_rpm = maxf(p_idle_rpm + 100.0, p_max_rpm)
	combustion_events_per_rev = maxf(0.5, p_cevpr)

	master_volume = float(cfg.get("master_volume", 1.0))
	idle_volume = float(cfg.get("idle_volume", 0.35))
	max_volume_acc = float(cfg.get("max_volume_acc", 1.0))
	max_volume_dcc = float(cfg.get("max_volume_dcc", 1.0))
	load_volume_acc_factor = float(cfg.get("load_volume_acc_factor", 0.5))
	load_volume_dcc_factor = float(cfg.get("load_volume_dcc_factor", 0.5))
	load_volume_min = float(cfg.get("load_volume_min", 0.1))
	load_crossover_point = float(cfg.get("load_crossover_point", 0.18))
	load_blend_width = maxf(0.01, float(cfg.get("load_blend_width", 0.10)))
	load_effectiveness_on_pitch = float(cfg.get("load_effectiveness_on_pitch", 0.03))
	auto_blip = bool(cfg.get("auto_blip", true))
	keep_bank_clips_playing = bool(cfg.get("keep_bank_clips_playing", true))
	rpm_response_time = maxf(0.005, float(cfg.get("rpm_response_time", 0.035)))
	load_response_time = maxf(0.005, float(cfg.get("load_response_time", 0.013)))
	clip_volume_response_time = maxf(0.005, float(cfg.get("clip_volume_response_time", 0.008)))
	clip_pitch_response_time = maxf(0.005, float(cfg.get("clip_pitch_response_time", 0.006)))
	pair_hysteresis_rpm = maxf(0.0, float(cfg.get("pair_hysteresis_rpm", 120.0)))
	pair_hold_cycles = maxf(0.0, float(cfg.get("pair_hold_cycles", 1.0)))
	max_pitch_ratio_beyond_pair = clampf(float(cfg.get("max_pitch_ratio_beyond_pair", 1.2)), 1.0, 2.0)

	distortion_intensity = float(cfg.get("distortion_intensity", 0.2))
	distortion_strength = float(cfg.get("distortion_strength", 0.0))
	muffling_intensity = float(cfg.get("muffling_intensity", 0.9))
	low_pass_intensity = float(cfg.get("low_pass_intensity", 0.2))
	low_pass_strength = float(cfg.get("low_pass_strength", 0.0))
	high_pass_strength = float(cfg.get("high_pass_strength", 0.0))
	resonance_strength = float(cfg.get("resonance_strength", 0.0))
	default_presence_db = float(cfg.get("presence_brightness_db", 0.0))
	presence_db = default_presence_db
	legacy_1d_tone_ab = false
	legacy_1d_muffling_intensity = float(cfg.get("legacy_1d_muffling_intensity", -1.0))
	legacy_1d_low_pass_min_hz = float(cfg.get("legacy_1d_low_pass_min_hz", -1.0))

	pitch_curve = HermiteUtil.from_array(cfg.get("pitch_curve", []), 1.0)
	volume_curve = HermiteUtil.from_array(cfg.get("volume_curve", []), 1.0)
	distortion_curve = HermiteUtil.from_array(cfg.get("distortion_curve", []), 0.0)
	low_pass_curve = HermiteUtil.from_array(cfg.get("low_pass_curve", []), 20500.0)

	_build_bank_players(cfg.get("acc", []), _acc_layers, audio_root, "ACC")
	_build_bank_players(cfg.get("dec", []), _dec_layers, audio_root, "DEC")
	_non_dec_mode = _dec_layers.is_empty()

	_acc_state = PairState.new()
	_dec_state = PairState.new()
	_smoothed_rpm = idle_rpm
	_prev_smoothed_rpm = idle_rpm
	_smoothed_load = 0.12
	_sim_time = 0.0

func _build_bank_players(entries: Array, target_list: Array[ClipLayer], audio_root: String, prefix: String) -> void:
	var sorted: Array = entries.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.get("rpm", 0)) < float(b.get("rpm", 0)))
	for i in range(sorted.size()):
		var d: Dictionary = sorted[i]
		var rel := String(d.get("path", ""))
		if rel.is_empty():
			continue
		var full := audio_root.path_join(rel)
		var stream := WavLoaderUtil.load_wav(full, true)
		if stream == null:
			continue
		var p := AudioStreamPlayer.new()
		p.name = "%s_%s_%02d_%d" % [layer_name, prefix, i, int(d.get("rpm", 1000))]
		p.bus = bus_name
		p.stream = stream
		p.volume_db = -80.0
		p.pitch_scale = 1.0
		add_child(p)
		if keep_bank_clips_playing:
			p.play()

		var cl := ClipLayer.new()
		cl.player = p
		cl.reference_rpm = maxf(1.0, float(d.get("rpm", 1000.0)))
		cl.lo_pitch = clampf(float(d.get("lo_pitch", 1.0)), 0.01, 3.0)
		cl.hi_pitch = clampf(float(d.get("hi_pitch", 1.0)), 0.01, 3.0)
		cl.volume_offset = float(d.get("vol_offset", 0.0))
		cl.pitch_offset = float(d.get("pitch_offset", 0.0))
		cl.clip_label = "%s@%d" % [prefix, int(cl.reference_rpm)]
		target_list.append(cl)

func clear_players() -> void:
	for cl in _acc_layers:
		if is_instance_valid(cl.player):
			cl.player.stop()
			cl.player.queue_free()
	for cl in _dec_layers:
		if is_instance_valid(cl.player):
			cl.player.stop()
			cl.player.queue_free()
	_acc_layers.clear()
	_dec_layers.clear()

func has_audio() -> bool:
	return not _acc_layers.is_empty() or not _dec_layers.is_empty()

func _eval_alpha(response_time: float, dt: float) -> float:
	if response_time < 0.0001:
		return 1.0
	return 1.0 - exp(-dt / response_time)

func step_vns(
	dt: float,
	input_rpm: float,
	input_load: float,
	raw_filter_load: float,
	shift_pitch_osc: float,
	lpf_mod_mult: float = 1.0,
	gain_mod_mult: float = 1.0,
	tick_quant_dt: float = 0.02
) -> void:
	if not has_audio():
		last_active_summary = "(empty)"
		return
	_sim_time += dt

	# 1. Exact VNS RPM & Load input smoothing
	var rpm_alpha := _eval_alpha(rpm_response_time, dt)
	var load_alpha := _eval_alpha(load_response_time, dt)
	_prev_smoothed_rpm = _smoothed_rpm
	_smoothed_rpm = lerpf(_smoothed_rpm, clampf(input_rpm, 0.0, max_rpm), rpm_alpha)
	_smoothed_load = lerpf(_smoothed_load, clampf(input_load, 0.0, 1.0), load_alpha)

	var clamped_rpm := clampf(_smoothed_rpm, 0.0, maxf(1.0, max_rpm))
	var norm_rpm := clampf((clamped_rpm - idle_rpm) / maxf(1.0, max_rpm - idle_rpm), 0.0, 1.0)

	# 2. Global pitch contour
	var curve_pitch := pitch_curve.sample_baked(norm_rpm)
	var load_pitch_contrib := _smoothed_load * load_effectiveness_on_pitch
	var final_pitch := maxf(0.01, curve_pitch + load_pitch_contrib + shift_pitch_osc)

	# 3. Smooth-stepped Acc/Dec crossfade + autoBlip
	var half_w := maxf(0.005, load_blend_width * 0.5)
	var start_l := clampf(load_crossover_point - half_w, 0.0, 1.0)
	var end_l := clampf(load_crossover_point + half_w, 0.0, 1.0)
	var t_load := 0.0 if (end_l - start_l) < 1e-5 else clampf((_smoothed_load - start_l) / (end_l - start_l), 0.0, 1.0)
	var acc_blend := t_load * t_load * (3.0 - 2.0 * t_load)

	if auto_blip:
		var rpm_jump_up := (_prev_smoothed_rpm + 75.0) < clamped_rpm
		var snapped_idle := clamped_rpm <= maxf(1.0, idle_rpm) and _prev_smoothed_rpm > (clamped_rpm + 75.0)
		if rpm_jump_up or snapped_idle:
			acc_blend = 1.0

	var dec_blend := 1.0 - acc_blend
	var rpm_vol := volume_curve.sample_baked(norm_rpm)
	var idle_bias := lerpf(idle_volume, 1.0, norm_rpm)
	var final_acc_vol := clampf(acc_blend * rpm_vol * idle_bias, 0.0, 1.0)
	var final_dec_vol := clampf(dec_blend * rpm_vol * idle_bias, 0.0, 1.0)

	if _non_dec_mode:
		final_acc_vol = clampf(maxf(final_acc_vol, final_dec_vol), 0.0, 1.0)
		final_dec_vol = 0.0
	if clamped_rpm <= maxf(1.0, idle_rpm):
		final_acc_vol = maxf(final_acc_vol, idle_volume)

	# 4. Evaluate ACC & DEC active neighbor pairs with exact VNS hysteresis + tick-quantized hold
	_evaluate_bank(_acc_layers, _acc_state, true, clamped_rpm, final_pitch, final_acc_vol, max_volume_acc, ac_pitch_trim, gain_mod_mult, tick_quant_dt)
	_evaluate_bank(_dec_layers, _dec_state, false, clamped_rpm, final_pitch, final_dec_vol, max_volume_dcc, dc_pitch_trim, gain_mod_mult, tick_quant_dt)

	# 5. Apply per-clip exponential volume & pitch slewing to AudioStreamPlayers
	_apply_targets(_acc_layers, dt)
	_apply_targets(_dec_layers, dt)

	# 6. Apply VNS spectral LPF / HPF / Overdrive Distortion on dedicated layer AudioBus
	_apply_bus_filters(norm_rpm, clampf(raw_filter_load, 0.0, 1.0), lpf_mod_mult)

	# Update concise telemetry summary
	var parts: PackedStringArray = []
	for cl in _acc_layers:
		if cl.cur_vol > 0.015:
			parts.append("%s(v=%.2f p=%.2fx)" % [cl.clip_label, cl.cur_vol, cl.cur_pitch])
	for cl in _dec_layers:
		if cl.cur_vol > 0.015:
			parts.append("%s(v=%.2f p=%.2fx)" % [cl.clip_label, cl.cur_vol, cl.cur_pitch])
	last_active_summary = " + ".join(parts) if not parts.is_empty() else "(silent)"

func _quantize_hold_to_ticks(tick_dt: float) -> float:
	var ft := tick_dt if tick_dt > 0.00001 else 0.02
	var raw_hold := 0.0
	if combustion_events_per_rev > 0.0 and _smoothed_rpm > 0.0:
		raw_hold = pair_hold_cycles / ((_smoothed_rpm / 60.0) * combustion_events_per_rev)
	return ceilf(raw_hold / ft) * ft

func _evaluate_bank(
	bank: Array[ClipLayer],
	state: PairState,
	is_acc: bool,
	clamped_rpm: float,
	final_pitch: float,
	bank_final_vol: float,
	bank_vol_limit: float,
	bank_pitch_trim: float,
	gain_mod_mult: float,
	tick_dt: float
) -> void:
	var count := bank.size()
	for cl in bank:
		cl.target_vol = 0.0
		cl.target_pitch = 1.0
	if count == 0:
		return

	var load_gain_raw := lerpf(load_volume_min, 1.0, _smoothed_load) if is_acc else lerpf(load_volume_min, 1.0, 1.0 - _smoothed_load)
	var load_factor := load_volume_acc_factor if is_acc else load_volume_dcc_factor
	var load_gain := lerpf(1.0, load_gain_raw, load_factor)
	var bank_base_gain := master_volume * user_gain * gain_mod_mult * bank_final_vol * maxf(0.0, load_gain)

	# Ideal nearest neighbor pair
	var ideal_lo := 0
	var ideal_hi := 0
	if count > 1:
		var found := false
		for i in range(count - 1):
			if clamped_rpm >= bank[i].reference_rpm and clamped_rpm <= bank[i + 1].reference_rpm:
				ideal_lo = i
				ideal_hi = i + 1
				found = true
				break
		if not found:
			if clamped_rpm < bank[0].reference_rpm:
				ideal_lo = 0; ideal_hi = 0
			else:
				ideal_lo = count - 1; ideal_hi = count - 1

	var lo := ideal_lo
	var hi := ideal_hi
	var stretch := maxf(1.0, max_pitch_ratio_beyond_pair)
	var cur_lo := mini(state.low_idx, count - 1)
	var cur_hi := mini(state.high_idx, count - 1)

	if not state.initialized:
		state.initialized = true
		state.low_idx = ideal_lo
		state.high_idx = ideal_hi
		state.hold_until_time = _sim_time + _quantize_hold_to_ticks(tick_dt)
	else:
		var wants_switch := (ideal_lo != cur_lo or ideal_hi != cur_hi)
		var in_hold := _sim_time < state.hold_until_time
		var step_gap := maxi(absi(ideal_hi - cur_hi), absi(ideal_lo - cur_lo))
		var multi_step_behind := step_gap > 1

		var stretch_escape := false
		if count > 1 and (in_hold or wants_switch):
			var p_min := minf(bank[cur_lo].reference_rpm, bank[cur_hi].reference_rpm)
			var p_max := maxf(bank[cur_lo].reference_rpm, bank[cur_hi].reference_rpm)
			stretch_escape = (clamped_rpm > p_max * stretch) or (clamped_rpm < p_min / stretch)

		var force_ideal := multi_step_behind or stretch_escape
		if in_hold and not force_ideal:
			lo = cur_lo
			hi = cur_hi
		else:
			var passes_hyst := false
			if wants_switch and count > 1:
				if ideal_hi > cur_hi:
					passes_hyst = clamped_rpm > (bank[cur_hi].reference_rpm + pair_hysteresis_rpm)
				elif ideal_hi < cur_hi:
					passes_hyst = clamped_rpm < (bank[cur_lo].reference_rpm - pair_hysteresis_rpm)
				else:
					passes_hyst = true
			if wants_switch and (passes_hyst or force_ideal):
				lo = ideal_lo
				hi = ideal_hi
				state.low_idx = lo
				state.high_idx = hi
				state.hold_until_time = _sim_time + _quantize_hold_to_ticks(tick_dt)
			else:
				lo = cur_lo
				hi = cur_hi

	# Soft-clamp pitch RPM to active pair window (± stretch)
	var p_lo_ref := bank[lo].reference_rpm
	var p_hi_ref := bank[hi].reference_rpm
	var min_ref := maxf(1.0, minf(p_lo_ref, p_hi_ref))
	var max_ref := maxf(min_ref, maxf(p_lo_ref, p_hi_ref))
	var pitch_rpm := clampf(clamped_rpm, min_ref / stretch, max_ref * stretch)

	if lo == hi:
		var single := bank[lo]
		var g := bank_base_gain * maxf(0.0, 1.0 + single.volume_offset)
		if bank_vol_limit > 0.0:
			g = minf(g, bank_vol_limit * user_gain * gain_mod_mult)
		single.target_vol = g
		single.target_pitch = _eval_layer_pitch(single, pitch_rpm, final_pitch, bank_pitch_trim)
		return

	var denom := maxf(1e-5, p_hi_ref - p_lo_ref)
	var t := clampf((clamped_rpm - p_lo_ref) / denom, 0.0, 1.0)
	var angle := t * PI * 0.5
	var low_w := cos(angle)
	var high_w := sin(angle)

	var l_lo := bank[lo]
	var l_hi := bank[hi]
	var g_lo := bank_base_gain * low_w * maxf(0.0, 1.0 + l_lo.volume_offset)
	var g_hi := bank_base_gain * high_w * maxf(0.0, 1.0 + l_hi.volume_offset)
	if bank_vol_limit > 0.0:
		var lim := bank_vol_limit * user_gain * gain_mod_mult
		g_lo = minf(g_lo, lim)
		g_hi = minf(g_hi, lim)

	l_lo.target_vol = g_lo
	l_hi.target_vol = g_hi
	l_lo.target_pitch = _eval_layer_pitch(l_lo, pitch_rpm, final_pitch, bank_pitch_trim)
	l_hi.target_pitch = _eval_layer_pitch(l_hi, pitch_rpm, final_pitch, bank_pitch_trim)

func _eval_layer_pitch(cl: ClipLayer, pitch_rpm: float, final_pitch: float, bank_pitch_trim: float) -> float:
	var ratio_pitch := (pitch_rpm / maxf(1.0, cl.reference_rpm)) * final_pitch
	var progress := clampf((pitch_rpm - idle_rpm) / maxf(1.0, max_rpm - idle_rpm), 0.0, 1.0)
	var hi_lo_mul := lerpf(cl.lo_pitch, cl.hi_pitch, progress)
	return clampf(ratio_pitch * hi_lo_mul + bank_pitch_trim + cl.pitch_offset, 0.01, 3.0)

func _apply_targets(bank: Array[ClipLayer], dt: float) -> void:
	var v_alpha := _eval_alpha(clip_volume_response_time, dt)
	var p_alpha := _eval_alpha(clip_pitch_response_time, dt)
	for cl in bank:
		cl.cur_vol = lerpf(cl.cur_vol, cl.target_vol, v_alpha)
		cl.cur_pitch = lerpf(cl.cur_pitch, cl.target_pitch, p_alpha)
		if cl.cur_vol > 0.0008:
			if not cl.player.playing:
				cl.player.play()
			cl.player.volume_db = linear_to_db(cl.cur_vol)
			cl.player.pitch_scale = clampf(cl.cur_pitch, 0.01, 3.0)
		else:
			cl.player.volume_db = -80.0
			if not keep_bank_clips_playing and cl.player.playing:
				cl.player.stop()

func _apply_bus_filters(norm_rpm: float, filter_load: float, lpf_mod_mult: float) -> void:
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx < 0:
		return
	var lpf := AudioServer.get_bus_effect(bus_idx, 0) as AudioEffectLowPassFilter
	var hpf := AudioServer.get_bus_effect(bus_idx, 1) as AudioEffectHighPassFilter
	var dist := AudioServer.get_bus_effect(bus_idx, 2) as AudioEffectDistortion
	var eq6: AudioEffectEQ6 = null
	if AudioServer.get_bus_effect_count(bus_idx) > 3:
		eq6 = AudioServer.get_bus_effect(bus_idx, 3) as AudioEffectEQ6

	if bypass_filters:
		if lpf != null:
			lpf.cutoff_hz = 20500.0
			lpf.resonance = 0.5
		if hpf != null:
			AudioServer.set_bus_effect_enabled(bus_idx, 1, false)
		if dist != null:
			dist.drive = 0.0
		if eq6 != null:
			AudioServer.set_bus_effect_enabled(bus_idx, 3, false)
		last_low_pass_hz = 20500.0
		last_distortion = 0.0
		return

	# Immediate unsmoothed filterLoad LPF (exact VNS formula; optional 1D A/B fallback)
	var use_1d_legacy := legacy_1d_tone_ab and legacy_1d_muffling_intensity >= 0.0
	var lp_curve_val := clampf(low_pass_curve.sample_baked(filter_load), 500.0, 20500.0)
	if use_1d_legacy and legacy_1d_low_pass_min_hz > 0.0:
		lp_curve_val = clampf(lerpf(legacy_1d_low_pass_min_hz, 19000.0, filter_load), 500.0, 20500.0)
	var eff_muffling := legacy_1d_muffling_intensity if use_1d_legacy else muffling_intensity
	var lp_mix := clampf(maxf(low_pass_intensity, low_pass_strength + eff_muffling), 0.0, 1.0)
	var lp_target := clampf(lerpf(20500.0, lp_curve_val, lp_mix) * lpf_mod_mult, 450.0, 20500.0)
	var res_shape := sin(norm_rpm * PI)
	var lpf_res := lerpf(0.5, 1.0, clampf(res_shape * resonance_strength, 0.0, 1.0))

	if lpf != null:
		lpf.cutoff_hz = lp_target
		lpf.resonance = lpf_res
	last_low_pass_hz = lp_target

	# Clean single-layer Presence / Brightness EQ6 (zero second layer, zero flanging; 0 dB = bypassed)
	if eq6 != null:
		var eff_bright := 0.0 if legacy_1d_tone_ab else presence_db
		if absf(eff_bright) < 0.05:
			AudioServer.set_bus_effect_enabled(bus_idx, 3, false)
		else:
			AudioServer.set_bus_effect_enabled(bus_idx, 3, true)
			var s := eff_bright / 6.0
			eq6.set_band_gain_db(0, 0.0)
			eq6.set_band_gain_db(1, clampf(-2.5 * s, -6.0, 3.0))
			eq6.set_band_gain_db(2, 0.0)
			eq6.set_band_gain_db(3, clampf(5.5 * s, -6.0, 11.0))
			eq6.set_band_gain_db(4, clampf(7.5 * s, -8.0, 14.0))
			eq6.set_band_gain_db(5, clampf(3.5 * s, -5.0, 8.0))

	# Optional HPF rasp (disabled when high_pass_strength <= 0.001)
	if hpf != null:
		if high_pass_strength > 0.001:
			AudioServer.set_bus_effect_enabled(bus_idx, 1, true)
			var hp_amt := clampf(norm_rpm * norm_rpm * lerpf(0.35, 1.0, filter_load) * high_pass_strength, 0.0, 1.0)
			hpf.cutoff_hz = lerpf(20.0, 1800.0, hp_amt)
		else:
			AudioServer.set_bus_effect_enabled(bus_idx, 1, false)

	# Gentle load-responsive distortion (exact VNS drive scaling mapped to Godot Overdrive [0..1])
	var dist_drive := distortion_curve.sample_baked(norm_rpm) * (filter_load + 0.5)
	var dist_target := clampf(dist_drive * distortion_intensity * (1.0 + distortion_strength), 0.0, 0.85)
	if dist != null:
		dist.drive = dist_target
	last_distortion = dist_target
