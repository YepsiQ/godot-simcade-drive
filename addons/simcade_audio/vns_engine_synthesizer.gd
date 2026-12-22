class_name VnsEngineSynthesizer
extends Node

## Top-level MotorAudio 1A Dual-Layer VNS Synthesizer (Engine + Exhaust + Isolated Events).
## Preserves 100% of VNS v1.9.3fix-2 sound character while integrating:
##   - EngineAudioProfile contract (9 engine families, local eval vs licensed production banks)
##   - VnsDrivetrainBridge (smooth gearshift RPM/load interpolation + separated Soft/Hard limiter)
##   - AudioModState hooks (Stock/Sport exhaust, muffler, future turbo/SC/BOV/swap/limiter/damage)
##   - Instant <1 ms live A/B toggle: MotorAudio 1A <-> Original VNS (v1.9.3fix-2 Reference)
##   - Clean Raw Clip Audition player

const WavLoaderUtil = preload("res://addons/simcade_audio/wav_loader.gd")
const LayerBankScript = preload("res://addons/simcade_audio/vns_layer_bank.gd")
const BridgeScript = preload("res://addons/simcade_audio/vns_drivetrain_bridge.gd")
const ProfileScript = preload("res://addons/simcade_audio/engine_audio_profile.gd")
const ModStateScript = preload("res://addons/simcade_audio/audio_mod_state.gd")

var engine_layer: LayerBankScript
var exhaust_layer: LayerBankScript
var bridge: BridgeScript
var mod_state: ModStateScript
var active_profile: ProfileScript

# Live A/B switch: false = MotorAudio 1A (VNS Evolution), true = Original VNS Reference
var original_vns_ab_mode: bool = false
var events_bus_gain: float = 0.85
var master_gain: float = 0.72
var bypass_filters: bool = false

# Isolated VnsEvents one-shot pool (completely separated from main Engine & Exhaust buses!)
var _event_pool: Array[AudioStreamPlayer] = []
var _event_rr: int = 0
var _dct_player: AudioStreamPlayer
var _dct_stop_timer: float = 0.0
var _dct_fade_out: bool = false
var _event_clips: Dictionary = {}

# Raw audition player (dedicated RawAudition bus; mutes live synth buses while active)
var _raw_player: AudioStreamPlayer
var raw_audition_active: bool = false
var _rng := RandomNumberGenerator.new()

# Exact 50 Hz accumulator for VNS pair-hold quantization parity
var _vns_accum: float = 0.0

func _ready() -> void:
	_rng.seed = 20261216
	mod_state = ModStateScript.new()
	bridge = BridgeScript.new()

	engine_layer = LayerBankScript.new()
	engine_layer.name = "VnsEngineLayer"
	add_child(engine_layer)

	exhaust_layer = LayerBankScript.new()
	exhaust_layer.name = "VnsExhaustLayer"
	add_child(exhaust_layer)

	for i in range(6):
		var p := AudioStreamPlayer.new()
		p.name = "VnsEventPool_%d" % i
		p.bus = &"VnsEvents"
		add_child(p)
		_event_pool.append(p)

	_dct_player = AudioStreamPlayer.new()
	_dct_player.name = "VnsDctShiftOverlay"
	_dct_player.bus = &"VnsEvents"
	add_child(_dct_player)

	_raw_player = AudioStreamPlayer.new()
	_raw_player.name = "RawAuditionPlayer"
	_raw_player.bus = &"RawAudition"
	add_child(_raw_player)

	# Wire isolated bridge event signals
	bridge.throttle_tip_in.connect(_on_throttle_tip_in)
	bridge.throttle_tip_out.connect(_on_throttle_tip_out)
	bridge.dct_shift_burble_requested.connect(_on_dct_shift_burble)
	bridge.exhaust_redline_pop_requested.connect(_on_exhaust_redline_pop)
	bridge.intake_redline_pop_requested.connect(_on_intake_redline_pop)
	bridge.overrun_pop_requested.connect(_on_overrun_pop)

	apply_mix_levels()

func load_profile(profile: ProfileScript) -> void:
	stop_raw_clip()
	active_profile = profile
	if profile == null:
		return

	bridge.configure_from_profile(profile)
	var eng_cfg: Dictionary = profile.layers.get("engine", {})
	var exh_cfg: Dictionary = profile.layers.get("exhaust", {})
	var max_eff := profile.maximum_theoretical_rpm + mod_state.rev_limiter_bump_rpm

	engine_layer.configure("engine", eng_cfg, profile.audio_root_abs, profile.idle_rpm, max_eff, profile.combustion_events_per_rev)
	exhaust_layer.configure("exhaust", exh_cfg, profile.audio_root_abs, profile.idle_rpm, max_eff, profile.combustion_events_per_rev)

	# Preload isolated event WAVs
	_event_clips.clear()
	for ev_key in profile.events.keys():
		var ev_d: Dictionary = profile.events[ev_key]
		var rel := String(ev_d.get("path", ""))
		if rel.is_empty():
			continue
		var full := profile.audio_root_abs.path_join(rel)
		var st := WavLoaderUtil.load_wav(full, false)
		if st != null:
			_event_clips[ev_key] = {"stream": st, "meta": ev_d}

	apply_mix_levels()

func apply_mix_levels() -> void:
	var m_idx := AudioServer.get_bus_index(&"Master")
	if m_idx >= 0:
		AudioServer.set_bus_volume_db(m_idx, linear_to_db(maxf(0.0001, master_gain)))
	var ev_idx := AudioServer.get_bus_index(&"VnsEvents")
	if ev_idx >= 0:
		AudioServer.set_bus_volume_db(ev_idx, linear_to_db(maxf(0.0001, events_bus_gain)))
		AudioServer.set_bus_mute(ev_idx, raw_audition_active or events_bus_gain <= 0.001)
	var eng_idx := AudioServer.get_bus_index(&"VnsEngine")
	if eng_idx >= 0:
		AudioServer.set_bus_mute(eng_idx, raw_audition_active)
	var exh_idx := AudioServer.get_bus_index(&"VnsExhaust")
	if exh_idx >= 0:
		AudioServer.set_bus_mute(exh_idx, raw_audition_active)

func set_engine_layer_gain(g: float) -> void:
	engine_layer.user_gain = clampf(g, 0.0, 1.5)

func set_exhaust_layer_gain(g: float) -> void:
	exhaust_layer.user_gain = clampf(g, 0.0, 1.5)

func set_events_gain(g: float) -> void:
	events_bus_gain = clampf(g, 0.0, 1.5)
	apply_mix_levels()

func set_master_gain(g: float) -> void:
	master_gain = clampf(g, 0.0, 1.2)
	apply_mix_levels()

func set_bypass_filters(bypass: bool) -> void:
	bypass_filters = bypass
	engine_layer.bypass_filters = bypass
	exhaust_layer.bypass_filters = bypass

func set_presence_brightness_db(db: float) -> void:
	exhaust_layer.presence_db = clampf(db, -3.0, 12.0)

func set_legacy_1d_tone_ab(on: bool) -> void:
	exhaust_layer.legacy_1d_tone_ab = on

func play_raw_clip(rel_path: String, loop: bool = true) -> bool:
	if active_profile == null or rel_path.is_empty():
		return false
	var full := active_profile.audio_root_abs.path_join(rel_path)
	var st := WavLoaderUtil.load_wav(full, loop)
	if st == null:
		return false
	_raw_player.stop()
	_raw_player.stream = st
	_raw_player.volume_db = 0.0
	_raw_player.play()
	raw_audition_active = true
	apply_mix_levels()
	return true

func stop_raw_clip() -> void:
	_raw_player.stop()
	raw_audition_active = false
	apply_mix_levels()

func step_audio(
	dt: float,
	physical_rpm: float,
	throttle: float,
	engine_load: float,
	gear: int,
	manual_dyno_direct: bool = false,
	sync_rpm: float = -1.0
) -> void:
	if active_profile == null:
		return

	# Auto-release raw audition when a non-looping raw clip finishes
	if raw_audition_active and not _raw_player.playing:
		stop_raw_clip()

	# Keep max_rpm updated if rev_limiter_bump_rpm mod hook changed
	var bump := 0.0 if original_vns_ab_mode else mod_state.rev_limiter_bump_rpm
	var max_eff := active_profile.maximum_theoretical_rpm + bump
	engine_layer.max_rpm = max_eff
	exhaust_layer.max_rpm = max_eff

	# Step bridge every physics frame (120 Hz) for ultra-clean RPM/load transitions
	bridge.step(dt, physical_rpm, throttle, engine_load, gear, original_vns_ab_mode, bump, manual_dyno_direct, sync_rpm)

	# Step DCT overlay envelope cleanly
	_update_dct_overlay(dt)

	# Step dual VNS layers cleanly (preserves 50 Hz tick quantization for pair hold)
	var exh_lpf_mul := 1.0 if original_vns_ab_mode else mod_state.effective_exhaust_lpf_multiplier()
	var exh_gain_mul := 1.0 if original_vns_ab_mode else mod_state.effective_exhaust_gain_multiplier()

	engine_layer.step_vns(dt, bridge.audio_rpm, bridge.audio_load, bridge.raw_filter_load, bridge.shift_pitch_osc, 1.0, 1.0, 0.02)
	exhaust_layer.step_vns(dt, bridge.audio_rpm, bridge.audio_load, bridge.raw_filter_load, bridge.shift_pitch_osc, exh_lpf_mul, exh_gain_mul, 0.02)

func _play_event_oneshot(ev_key: String, vol_linear: float, pitch_center: float = 1.0) -> void:
	if raw_audition_active or not _event_clips.has(ev_key):
		return
	var entry: Dictionary = _event_clips[ev_key]
	var st: AudioStreamWAV = entry["stream"]
	var meta: Dictionary = entry["meta"]
	var p_var := float(meta.get("pitch_var", 0.06))
	var p := _event_pool[_event_rr % _event_pool.size()]
	_event_rr += 1
	p.stop()
	p.stream = st
	p.pitch_scale = clampf(pitch_center + _rng.randf_range(-p_var, p_var), 0.5, 2.0)
	p.volume_db = linear_to_db(clampf(vol_linear, 0.001, 1.2))
	p.play()

func _on_throttle_tip_in(throttle: float, rpm: float, load: float) -> void:
	if not _event_clips.has("intake_throttle_open"):
		return
	var meta: Dictionary = _event_clips["intake_throttle_open"]["meta"]
	var norm_rpm := clampf((rpm - bridge.idle_rpm) / maxf(1.0, bridge.redline_rpm - bridge.idle_rpm), 0.0, 1.0)
	var vol := float(meta.get("volume", 0.85)) * throttle * maxf(0.5, load)
	_play_event_oneshot("intake_throttle_open", vol, 1.0 + norm_rpm * 0.20)

func _on_throttle_tip_out(rpm: float, _load: float) -> void:
	if not _event_clips.has("intake_redline"):
		return
	var meta: Dictionary = _event_clips["intake_redline"]["meta"]
	var norm_rpm := clampf((rpm - bridge.idle_rpm) / maxf(1.0, bridge.redline_rpm - bridge.idle_rpm), 0.0, 1.0)
	var vol := float(meta.get("volume", 0.60)) * (1.0 if original_vns_ab_mode else bridge.limiter_pop_volume)
	_play_event_oneshot("intake_redline", vol, 1.0 + norm_rpm * 0.25)

func _on_dct_shift_burble(rpm: float, intensity: float) -> void:
	if raw_audition_active or not _event_clips.has("dct_shift_burble"):
		return
	var entry: Dictionary = _event_clips["dct_shift_burble"]
	var meta: Dictionary = entry["meta"]
	var min_rpm := float(meta.get("min_rpm", 5200.0))
	if rpm < min_rpm:
		return
	var norm := clampf((rpm - min_rpm) / maxf(1.0, bridge.redline_rpm - min_rpm), 0.0, 1.0)
	var vol := float(meta.get("volume", 0.55)) * lerpf(0.45, 1.0, norm) * clampf(intensity, 0.0, 1.0)
	var p_var := float(meta.get("pitch_var", 0.05))
	_dct_player.stop()
	_dct_player.stream = entry["stream"]
	_dct_player.pitch_scale = clampf(1.0 + _rng.randf_range(-p_var, p_var), 0.7, 1.4)
	_dct_player.volume_db = linear_to_db(maxf(0.001, vol))
	_dct_player.play()
	_dct_stop_timer = float(meta.get("max_duration", 0.22))
	_dct_fade_out = false

func _update_dct_overlay(dt: float) -> void:
	if not _dct_player.playing:
		return
	_dct_stop_timer -= dt
	if _dct_stop_timer <= 0.0:
		_dct_fade_out = true
	if _dct_fade_out:
		_dct_player.volume_db -= 180.0 * dt
		if _dct_player.volume_db <= -60.0:
			_dct_player.stop()
			_dct_fade_out = false

func _on_exhaust_redline_pop(vol: float) -> void:
	_play_event_oneshot("exhaust_redline", vol, 1.0)

func _on_intake_redline_pop(vol: float) -> void:
	_play_event_oneshot("intake_redline", vol, 1.08)

func _on_overrun_pop(vol: float) -> void:
	_play_event_oneshot("overrun_pop", vol, 0.92)

func trigger_manual_tip_in() -> void:
	_on_throttle_tip_in(1.0, bridge.audio_rpm, 0.85)

func trigger_manual_dct_shift() -> void:
	_on_dct_shift_burble(maxf(bridge.audio_rpm, 6800.0), maxf(0.6, bridge.shift_fx_intensity))

func get_telemetry_dict() -> Dictionary:
	return {
		"physical_rpm": bridge.physical_rpm,
		"audio_rpm": bridge.audio_rpm,
		"rpm_delta": bridge.audio_rpm - bridge.physical_rpm,
		"audio_load": bridge.audio_load,
		"is_shifting": bridge.is_shifting,
		"is_in_limiter": bridge.is_in_limiter,
		"eng_active": engine_layer.last_active_summary,
		"exh_active": exhaust_layer.last_active_summary,
		"eng_lpf_hz": engine_layer.last_low_pass_hz,
		"exh_lpf_hz": exhaust_layer.last_low_pass_hz,
		"eng_dist": engine_layer.last_distortion,
		"exh_dist": exhaust_layer.last_distortion,
	}
